import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../api/conversations_api.dart';
import '../core/exceptions.dart';
import '../core/log.dart';
import '../models/conversation.dart';
import '../models/messenger.dart' show StarterAnswer;

/// Where a message the user sent stands until agent44 has it.
enum OutgoingStatus {
  /// On its way (or waiting its turn behind an earlier message).
  sending,

  /// Not sent: see [OutgoingMessage.error]. It stays until it's tried again or deleted.
  failed,
}

/// A file already uploaded for an [OutgoingMessage].
class OutgoingAttachment {
  const OutgoingAttachment({required this.id, required this.name, required this.type, required this.size, this.bytes});

  /// The upload's id ([UploadedAttachment.id]).
  final String id;
  final String name;

  /// The content type, e.g. `image/png`.
  final String type;
  final int size;

  /// The picture itself, to show in the bubble before the server's copy is fetched.
  /// Kept in memory only: a message restored after a restart has none.
  final Uint8List? bytes;

  bool get isImage => type.startsWith('image/');
}

/// A message the user sent that agent44 doesn't have yet ([MessageOutbox]).
class OutgoingMessage {
  const OutgoingMessage({
    required this.clientId,
    required this.body,
    this.attachments = const [],
    required this.createdAt,
    this.status = OutgoingStatus.sending,
    this.error,
    this.hasError = false,
    this.starter,
  });

  /// Its id here, and the message's [Message.clientId] once it's sent.
  final String clientId;
  final String body;
  final List<OutgoingAttachment> attachments;

  /// When the user pressed Send, on this device's clock.
  final DateTime createdAt;
  final OutgoingStatus status;

  /// Why it [OutgoingStatus.failed], usually an [Agent44Exception]. Null while sending, and
  /// for a message restored after a restart (it never got an answer).
  final Object? error;

  /// Whether it failed with an [error] this run (false for one restored after a restart).
  final bool hasError;

  /// The messenger's starter the user answered with this message, when it's the first
  /// message of a new chat that showed one ([MessengerSettings.starter]). Sent with it
  /// when it opens the conversation; ignored for any other message.
  final StarterAnswer? starter;

  bool get isFailed => status == OutgoingStatus.failed;

  /// Whether sending it again unchanged can work: no answer came (offline, a timeout),
  /// or the server broke (5xx). False when agent44 refused it.
  bool get retryable => MessageOutbox.isRetryable(error);

  OutgoingMessage _with({required OutgoingStatus status, Object? error}) => OutgoingMessage(
    clientId: clientId,
    body: body,
    attachments: attachments,
    createdAt: createdAt,
    status: status,
    error: error,
    hasError: error != null,
    starter: starter,
  );
}

/// A message went in ([MessageOutbox.sent]).
class OutboxSent {
  const OutboxSent({
    required this.thread,
    required this.from,
    required this.started,
    required this.item,
    required this.message,
    this.opened,
  });

  /// The conversation's id.
  final String thread;

  /// The thread's name when the message was written: [thread], or a made-up one
  /// ([MessageOutbox.newThread]) when this send opened the conversation ([started]).
  final String from;
  final bool started;
  final OutgoingMessage item;

  /// The stored message, under [OutgoingMessage.clientId]. Null only when the
  /// conversation was opened and the server's answer left its messages out.
  final Message? message;

  /// The conversation as it was opened, when [started].
  final ConversationThread? opened;
}

/// The messages the user has sent that aren't in yet.
///
/// The chat puts a message here the moment Send is pressed and shows it at once; the
/// outbox posts it in the background. So that it feels like a chat app without ever
/// lying about it:
///
/// * **One at a time per thread, in the order written.** The second message waits for the
///   first. In a new chat the first message opens the conversation and the rest go into it.
/// * **Every message has a client id**, made before the first attempt and kept for every
///   retry. agent44 stores a message once per id, which is what makes trying again safe:
///   after a lost answer the outbox posts the same thing again ([retryDelays]), and so does
///   "Try again". It only retries unasked once agent44 has said it stores client ids
///   ([serverDedupes]): against a server that doesn't, a repeat could send twice, so a
///   failed message waits for the user's own "Try again", as it always did.
/// * **A failure is kept, never dropped.** A message that couldn't be sent stays in its
///   thread as [OutgoingStatus.failed] until it's retried or deleted, and unsent messages
///   are saved on the device, so they survive the chat closing and the app restarting.
/// * **The server's copy wins.** When the message comes back by any road (the send's own
///   answer, a poll), [settle] drops the local one.
///
/// A thread is named by its conversation's id. A chat with no conversation yet goes by
/// [newThread]; when its first message opens the conversation the thread takes its id,
/// and the old name keeps leading to it ([resolve]).
class MessageOutbox {
  MessageOutbox({
    required ConversationsApi api,
    Future<String?> Function(String key)? read,
    Future<void> Function(String key, String? value)? write,
    this.retryDelays = const [Duration(seconds: 1), Duration(seconds: 3)],
    void Function(OutboxSent sent)? onSent,
  }) : _api = api,
       _read = read,
       _write = write,
       _onSent = onSent;

  final ConversationsApi _api;
  final Future<String?> Function(String key)? _read;
  final Future<void> Function(String key, String? value)? _write;
  final void Function(OutboxSent sent)? _onSent;

  /// How long to wait before each automatic retry of a message that got no answer.
  final List<Duration> retryDelays;

  /// Where unsent messages are kept on the device.
  static const storageKey = 'outbox';
  static const _newPrefix = 'new:';

  final _lists = <String, List<OutgoingMessage>>{};
  final _aliases = <String, String>{};
  final _running = <String>{};
  final _held = <String>{};
  final _changes = StreamController<void>.broadcast();
  final _sent = StreamController<OutboxSent>.broadcast(sync: true);
  int _newSeq = 1;
  Future<void> _saving = Future.value();
  bool _closed = false;
  bool _dedupes = false;

  /// Whether agent44 stores a message once per client id
  /// ([MessengerSettings.idempotentSends]; the client sets this whenever the settings
  /// load). While false, nothing is sent again without the user asking. Turning true
  /// sends what was waiting for it ([retryFailed]).
  bool get serverDedupes => _dedupes;
  set serverDedupes(bool value) {
    if (_dedupes == value) return;
    _dedupes = value;
    if (value) retryFailed();
  }

  /// Fires after every change to any thread's messages.
  Stream<void> get changes => _changes.stream;

  /// Fires when a message went in, just before it leaves its thread's list.
  Stream<OutboxSent> get sent => _sent.stream;

  /// The name of a chat that has no conversation yet. It changes once that chat's first
  /// message has opened a conversation, so the next new chat starts empty.
  String get newThread => '$_newPrefix$_newSeq';

  /// Whether [thread] names a chat with no conversation yet.
  static bool isNewThread(String thread) => thread.startsWith(_newPrefix);

  /// Whether a send that failed with [error] can work if tried again as it is.
  static bool isRetryable(Object? error) => error is! Agent44Exception || error.isNetworkError || (error.statusCode ?? 0) >= 500;

  /// A thread's current name: the conversation's id once a made-up name's chat has one.
  String resolve(String thread) => _aliases[thread] ?? thread;

  /// The thread's unsent messages, oldest first.
  List<OutgoingMessage> items(String thread) => List.unmodifiable(_lists[resolve(thread)] ?? const <OutgoingMessage>[]);

  /// Whether anything is unsent, in any thread.
  bool get isEmpty => _lists.isEmpty;

  /// Queues a message and starts sending it. Returns it, as it shows in [items].
  /// [starter] goes with it when it opens [thread]'s conversation (a new chat that
  /// showed the messenger's starter).
  OutgoingMessage add(String thread, {required String body, List<OutgoingAttachment> attachments = const [], StarterAnswer? starter}) {
    final key = resolve(thread);
    final item = OutgoingMessage(
      clientId: ConversationsApi.newClientId(),
      body: body,
      attachments: List.unmodifiable(attachments),
      createdAt: DateTime.now(),
      starter: starter,
    );
    _set(key, [...?_lists[key], item]);
    unawaited(_run(key));
    return item;
  }

  /// "Try again" on a failed message: the same message, under the same id.
  void retry(String thread, String clientId) {
    final key = resolve(thread);
    final list = _lists[key];
    if (list == null || !list.any((i) => i.clientId == clientId && i.isFailed)) return;
    _set(key, [for (final i in list) i.clientId == clientId ? i._with(status: OutgoingStatus.sending) : i]);
    unawaited(_run(key));
  }

  /// Tries again every message that failed for a reason that may have passed (the
  /// connection is back, the app restarted): in [thread], or everywhere. Does nothing
  /// until [serverDedupes]: these are repeats nobody asked for.
  void retryFailed([String? thread]) {
    if (!_dedupes) return;
    final only = thread == null ? null : resolve(thread);
    for (final key in _lists.keys.toList()) {
      if (only != null && key != only) continue;
      final list = _lists[key]!;
      if (!list.any((i) => i.isFailed && i.retryable)) continue;
      _set(key, [for (final i in list) i.isFailed && i.retryable ? i._with(status: OutgoingStatus.sending) : i]);
      unawaited(_run(key));
    }
  }

  /// Deletes an unsent message. One whose request is already on its way may still arrive.
  void discard(String thread, String clientId) => _remove(resolve(thread), {clientId});

  /// agent44 has these messages (they came back in a poll): drops the local copies.
  void settle(String thread, Iterable<String> clientIds) => _remove(resolve(thread), clientIds.toSet());

  /// Keeps [thread]'s messages waiting (still shown as sending) until [release]: for a
  /// chat that doesn't know yet which conversation it is.
  void hold(String thread) => _held.add(resolve(thread));

  /// Lets [thread]'s messages go. With [into], the chat turned out to be that
  /// conversation: the thread takes its id first, and the messages are sent there.
  void release(String thread, {String? into}) {
    var key = resolve(thread);
    if (!_held.remove(key)) return;
    if (into != null && into != key) key = _rename(key, into);
    unawaited(_run(key));
  }

  /// Forgets every unsent message, on the device too: the user signed out.
  Future<void> clear() {
    _lists.clear();
    _aliases.clear();
    _held.clear();
    _newSeq++;
    _notify();
    return _save();
  }

  /// Loads the messages a previous run left unsent. They come back as failed (no answer
  /// ever came for them) and are tried again by [retryFailed]. Never throws.
  Future<void> restore() async {
    final read = _read;
    if (read == null) return;
    try {
      final raw = await read(storageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      final threads = decoded is Map<String, Object?> && decoded['v'] == 1 ? decoded['threads'] : null;
      if (threads is! Map<String, Object?>) return;
      for (final MapEntry(key: thread, value: list) in threads.entries) {
        if (list is! List<Object?>) continue;
        // A chat that never got its conversation is the next new chat's.
        final key = isNewThread(thread) ? newThread : thread;
        final items = [for (final entry in list) ?_fromJson(entry)];
        if (items.isNotEmpty) _lists[key] = [...?_lists[key], ...items];
      }
      if (_lists.isNotEmpty) _notify();
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.storage, e, stack, 'agent44: reading unsent messages failed: $e');
    }
  }

  /// Stops sending and closes the streams. For [Agent44Client.close].
  void close() {
    _closed = true;
    unawaited(_changes.close());
    unawaited(_sent.close());
  }

  // ---- Sending -------------------------------------------------------------------

  /// Sends the thread's waiting messages one after another. One runner per thread.
  Future<void> _run(String thread) async {
    var key = resolve(thread);
    if (_running.contains(key) || _held.contains(key) || _closed) return;
    _running.add(key);
    try {
      while (!_closed && !_held.contains(key)) {
        final item = _lists[key]?.where((i) => i.status == OutgoingStatus.sending).firstOrNull;
        if (item == null) return;
        final ({Message? message, ConversationThread? opened})? outcome;
        try {
          outcome = await _deliver(key, item);
        } catch (e) {
          final failed = [
            for (final i in _lists[key] ?? const <OutgoingMessage>[])
              i.clientId == item.clientId ? i._with(status: OutgoingStatus.failed, error: e) : i,
          ];
          if (failed.isNotEmpty) _set(key, failed);
          continue;
        }
        // Dropped while it waited to be retried (deleted, or the server already had it).
        if (outcome == null) continue;
        final from = key;
        final opened = outcome.opened;
        final started = opened != null && opened.conversation.id != key;
        if (started) {
          _running.remove(key);
          key = _rename(key, opened.conversation.id);
          _running.add(key);
        }
        // Listeners first, so whoever shows the thread has the stored message before the local one goes.
        final event = OutboxSent(thread: key, from: from, started: started, item: item, message: outcome.message, opened: opened);
        _onSent?.call(event);
        if (!_sent.isClosed) _sent.add(event);
        _set(key, [...?_lists[key]?.where((i) => i.clientId != item.clientId)]);
      }
    } finally {
      _running.remove(key);
    }
  }

  /// One message, tried again after each failure that got no answer. Null when it left the list meanwhile.
  Future<({Message? message, ConversationThread? opened})?> _deliver(String key, OutgoingMessage item) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final ids = [for (final a in item.attachments) a.id];
        if (isNewThread(key)) {
          final opened = await _api.create(body: item.body, attachmentIds: ids, clientId: item.clientId, starter: item.starter);
          final mine = opened.messages.where((m) => m.isFromUser).lastOrNull ?? opened.messages.lastOrNull;
          return (message: mine?.withClientId(item.clientId), opened: opened);
        }
        final message = await _api.send(key, body: item.body, attachmentIds: ids, clientId: item.clientId);
        return (message: message.withClientId(item.clientId), opened: null);
      } catch (e) {
        if (!_dedupes || attempt >= retryDelays.length || !isRetryable(e) || _closed) rethrow;
        await Future<void>.delayed(retryDelays[attempt]);
        final still = _lists[key]?.any((i) => i.clientId == item.clientId && i.status == OutgoingStatus.sending) ?? false;
        if (!still) return null;
      }
    }
  }

  /// The thread [from] becomes [to] (a conversation's id), and [from] leads there from now on.
  String _rename(String from, String to) {
    final list = _lists.remove(from);
    for (final alias in _aliases.keys.toList()) {
      if (_aliases[alias] == from) _aliases[alias] = to;
    }
    _aliases[from] = to;
    if (_held.remove(from)) _held.add(to);
    if (from == newThread) _newSeq++;
    if (list != null && list.isNotEmpty) _lists[to] = [...?_lists[to], ...list];
    _notify();
    unawaited(_save());
    return to;
  }

  void _remove(String key, Set<String> clientIds) {
    final list = _lists[key];
    if (list == null || clientIds.isEmpty || !list.any((i) => clientIds.contains(i.clientId))) return;
    _set(key, [...list.where((i) => !clientIds.contains(i.clientId))]);
  }

  void _set(String key, List<OutgoingMessage> list) {
    if (list.isEmpty) {
      _lists.remove(key);
    } else {
      _lists[key] = list;
    }
    _notify();
    unawaited(_save());
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  // ---- On the device -------------------------------------------------------------

  /// Writes what's unsent, one write after another so an older one never lands last.
  Future<void> _save() {
    final write = _write;
    if (write == null) return Future.value();
    return _saving = _saving.then((_) async {
      try {
        await write(
          storageKey,
          _lists.isEmpty
              ? null
              : jsonEncode({
                  'v': 1,
                  'threads': _lists.map((k, v) => MapEntry(k, [for (final i in v) _toJson(i)])),
                }),
        );
      } catch (e, stack) {
        sdkError(Agent44ErrorContext.storage, e, stack, 'agent44: saving unsent messages failed: $e');
      }
    });
  }

  /// For tests: completes once everything so far is written.
  Future<void> get saved => _saving;

  static Map<String, Object?> _toJson(OutgoingMessage i) => {
    'client_id': i.clientId,
    'body': i.body,
    'created_at': i.createdAt.toUtc().toIso8601String(),
    if (i.starter != null) 'starter': i.starter!.toJson(),
    if (i.attachments.isNotEmpty)
      'attachments': [
        for (final a in i.attachments) {'id': a.id, 'name': a.name, 'type': a.type, 'size': a.size},
      ],
  };

  static OutgoingMessage? _fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final clientId = value['client_id'];
    final body = value['body'];
    final created = value['created_at'];
    final attachments = value['attachments'];
    if (clientId is! String || clientId.isEmpty || body is! String) return null;
    return OutgoingMessage(
      clientId: clientId,
      body: body,
      createdAt: (created is String ? DateTime.tryParse(created) : null) ?? DateTime.now(),
      status: OutgoingStatus.failed,
      starter: StarterAnswer.fromJson(value['starter']),
      attachments: [
        if (attachments is List<Object?>)
          for (final a in attachments)
            if (a is Map<String, Object?> && a['id'] is String)
              OutgoingAttachment(
                id: a['id']! as String,
                name: a['name'] is String ? a['name']! as String : 'file',
                type: a['type'] is String ? a['type']! as String : 'application/octet-stream',
                size: a['size'] is int ? a['size']! as int : 0,
              ),
      ],
    );
  }
}
