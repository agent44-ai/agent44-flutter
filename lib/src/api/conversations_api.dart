import 'dart:math';
import 'dart:typed_data';

import '../core/exceptions.dart';
import '../core/http.dart';
import '../core/json.dart' as j;
import '../models/conversation.dart';
import '../models/message_content.dart';
import '../models/messenger.dart';

/// The messenger: settings, conversations, messages and attachments.
class ConversationsApi {
  ConversationsApi(this._http, {void Function(MessengerSettings settings)? onSettings}) : _onSettings = onSettings;

  final Agent44Http _http;

  /// Told each time [settings] loads (the client's outbox learns whether retries are safe).
  final void Function(MessengerSettings settings)? _onSettings;

  /// What the app's chat can draw, sent with every message the user writes so agent44
  /// knows what it may send back: `confirm_card` ([ConfirmContent]) lets the AI agent ask
  /// the user to confirm an action. Empty by default; `Agent44.configure` declares what
  /// the SDK's own screens draw. A custom chat that draws confirm cards adds it.
  Set<String> capabilities = {};

  /// Attachment types the server accepts (10 MB each, up to 10 per message).
  static const allowedTypes = {'image/png', 'image/jpeg', 'image/webp', 'image/gif', 'application/pdf', 'text/plain'};
  static const maxAttachmentBytes = 10 * 1024 * 1024;

  /// The workspace's name, look and availability. Throws [Agent44Exception] when
  /// agent44 can't be reached or returns an error.
  Future<MessengerSettings> settings() async {
    final settings = MessengerSettings.fromJson(await _http.getJson('/v1/messenger'));
    _onSettings?.call(settings);
    return settings;
  }

  /// The user's 50 most recent conversations, newest first. Throws
  /// [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<List<Conversation>> list() async {
    final json = await _http.getJson('/v1/conversations', cache: false);
    return j.list(json['conversations'], Conversation.fromJson);
  }

  /// A new id for a message about to be sent: a random UUID, for [send]'s and
  /// [create]'s `clientId`. Make one per message, and keep it for every retry of it.
  static String newClientId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Opens a conversation with the user's first message. [answer] marks it as the
  /// answer to a picker or field. [starter] says the chat showed the messenger's
  /// [WorkflowStarter] ([MessengerSettings.starter]) and how the user answered it: the
  /// response then also has the starter's greeting and question, and what the
  /// workflow said next. A starter that's no longer the published one is ignored.
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  ///
  /// With a [clientId] ([newClientId]) the call is safe to make again when no answer
  /// came: agent44 opens one conversation per id, and answers a repeat with the one the
  /// first attempt opened. Without one, a repeat may open a second conversation.
  Future<ConversationThread> create({
    required String body,
    String? subject,
    List<String> attachmentIds = const [],
    ContentAnswer? answer,
    String? clientId,
    StarterAnswer? starter,
  }) async {
    final json = await _http.postJson(
      '/v1/conversations',
      body: {
        'body': body,
        'subject': ?subject,
        if (attachmentIds.isNotEmpty) 'attachments': attachmentIds,
        ..._answer(answer),
        'client_id': ?clientId,
        if (starter != null) 'starter': starter.toJson(),
        ..._caps(),
      },
    );
    return _thread(json);
  }

  /// A conversation and its latest [limit] messages (200 by default, at most 200),
  /// oldest first, with [ConversationThread.hasMore] when older ones exist.
  ///
  /// With [since] (a message's [Message.createdAtRaw]), only newer messages: that's
  /// how the messenger polls. With [before] and [beforeId] (the oldest message you
  /// have's [Message.createdAtRaw] and [Message.id]), the latest [limit] messages
  /// before it: that's how the chat pages back. Keep messages by id when merging
  /// pages, as a poll can overlap one. Paging needs an agent44 server with
  /// conversation paging; an older one ignores [before] and [limit], answers with the
  /// latest messages and never sets [ConversationThread.hasMore].
  ///
  /// Throws [ArgumentError] synchronously, before any future is returned, for [since]
  /// with [before], [beforeId] without [before], or a [limit] outside 1–200. Throws
  /// [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<ConversationThread> get(String id, {String? since, String? before, String? beforeId, int? limit}) {
    if (since != null && before != null) throw ArgumentError('Pass since or before, not both');
    if (beforeId != null && before == null) throw ArgumentError.value(beforeId, 'beforeId', 'needs before');
    if (limit != null && (limit < 1 || limit > 200)) throw ArgumentError.value(limit, 'limit', 'must be 1 to 200');
    return _get(id, {'since': since, 'before': before, 'before_id': beforeId, 'limit': limit?.toString()});
  }

  Future<ConversationThread> _get(String id, Map<String, String?> query) async {
    final response = await _http.getJsonWithHeaders('/v1/conversations/${Uri.encodeComponent(id)}', query: query);
    return _thread(response.body, pollAfter: pollAfterHeader(response.headers[pollAfterHeaderName]));
  }

  /// The header agent44 sends with a conversation: how many seconds to wait before
  /// polling it again ([ConversationThread.pollAfter]).
  static const pollAfterHeaderName = 'x-a44-poll-after';

  /// [pollAfterHeaderName]'s value as a duration: whole seconds from 1 to 3600, else null.
  static Duration? pollAfterHeader(String? value) {
    final seconds = int.tryParse(value?.trim() ?? '');
    return seconds == null || seconds < 1 || seconds > 3600 ? null : Duration(seconds: seconds);
  }

  /// Sends a message. [answer] marks it as the answer to a picker or field.
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  /// The call itself is never retried.
  ///
  /// With a [clientId] ([newClientId]) it is safe to call again when no answer came:
  /// agent44 stores one message per id, and answers a repeat with the stored message
  /// ([Message.clientId] is then that id). Without one, a repeat sends the message twice.
  Future<Message> send(
    String conversationId, {
    required String body,
    List<String> attachmentIds = const [],
    ContentAnswer? answer,
    String? clientId,
  }) async {
    final json = await _http.postJson(
      '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages',
      body: {
        'body': body,
        if (attachmentIds.isNotEmpty) 'attachments': attachmentIds,
        ..._answer(answer),
        'client_id': ?clientId,
        ..._caps(),
      },
    );
    return _message(json);
  }

  /// Answers a [ConfirmContent] card: [confirm] true runs the action it names, false
  /// cancels it. Returns the card's message as it now stands. Never retried, and never
  /// call it again by itself: it's the user's tap that counts.
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses: status 409 when
  /// the card was already answered, expired, or a teammate took over, with the card as
  /// it now stands in [Agent44Exception.body] (read it with [confirmRefusal]); 404 when
  /// there is no such card in this user's conversations.
  Future<Message> confirm(String conversationId, String messageId, {required bool confirm}) async {
    final json = await _http.postJson(
      '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages/${Uri.encodeComponent(messageId)}/confirm',
      body: {'decision': confirm ? 'confirm' : 'cancel'},
    );
    return _message(json);
  }

  /// The card as it now stands, from a 409 that [confirm] threw; null for any other error.
  static Message? confirmRefusal(Object error) {
    if (error is! Agent44Exception || error.statusCode != 409) return null;
    final message = j.obj(error.body?['message']);
    return message == null ? null : Message.fromJson(message);
  }

  static Message _message(j.Json? json) {
    final message = j.obj(json?['message']);
    final parsed = message == null ? null : Message.fromJson(message);
    if (parsed == null) throw const Agent44Exception('Unexpected response');
    return parsed;
  }

  Map<String, Object?> _caps() => capabilities.isEmpty ? const {} : {'capabilities': capabilities.toList()..sort()};

  /// Marks everything in the conversation read (clears its unread state).
  /// Throws [Agent44Exception] when agent44 can't be reached or returns an error.
  Future<void> markRead(String conversationId) => _http.postJson('/v1/conversations/${Uri.encodeComponent(conversationId)}/read');

  /// Rates a closed conversation 1–5. A later rating replaces the earlier one.
  ///
  /// Throws [ArgumentError] synchronously for a [rating] outside 1–5, before any
  /// future is returned. Throws [Agent44Exception] when agent44 can't be reached or
  /// returns an error.
  Future<void> rate(String conversationId, int rating, {String? comment}) {
    if (rating < 1 || rating > 5) throw ArgumentError.value(rating, 'rating', 'must be 1 to 5');
    return _http.postJson(
      '/v1/conversations/${Uri.encodeComponent(conversationId)}/rating',
      body: {'rating': rating, if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim()},
    );
  }

  /// Saves the user's email address on this conversation's contact, so the team's replies
  /// reach them by email ([Conversation.askEmail]). agent44 emails the address a link to
  /// confirm it. Returns the address kept: a contact that already has a confirmed one keeps it.
  ///
  /// Throws [Agent44Exception] with status 422 for an address that isn't one, 409 before
  /// anyone has written in the conversation, and when agent44 can't be reached or returns
  /// an error.
  Future<SavedEmail> saveEmail(String conversationId, String email) async {
    final json = await _http.postJson('/v1/conversations/${Uri.encodeComponent(conversationId)}/email', body: {'email': email.trim()});
    return SavedEmail(email: j.str(json?['email']) ?? email.trim(), confirmed: j.boolean(json?['confirmed']));
  }

  /// Uploads a file to attach to the next message.
  ///
  /// Throws [Agent44Exception] for a [contentType] outside [allowedTypes] (status 415)
  /// or a file over [maxAttachmentBytes] (413), checked before uploading, and when
  /// agent44 can't be reached or returns an error.
  Future<UploadedAttachment> upload({required Uint8List bytes, required String filename, required String contentType}) async {
    if (!allowedTypes.contains(contentType)) {
      throw const Agent44Exception('Attach an image, a PDF or a text file', statusCode: 415);
    }
    if (bytes.length > maxAttachmentBytes) throw const Agent44Exception('Files can be up to 10 MB', statusCode: 413);
    final json = await _http.upload('/v1/attachments', field: 'file', bytes: bytes, filename: filename, contentType: contentType);
    return UploadedAttachment.fromJson(json);
  }

  /// The content type for a file name, or null when it can't be attached.
  static String? contentTypeFor(String filename) => switch (filename.split('.').last.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'pdf' => 'application/pdf',
    'txt' || 'log' => 'text/plain',
    _ => null,
  };

  static Map<String, Object?> _answer(ContentAnswer? answer) => answer == null
      ? const {}
      : {
          if (answer.messageId != null) 'reply_to': answer.messageId,
          'choice': {'id': answer.id, 'value': answer.value},
        };

  static ConversationThread _thread(j.Json? json, {Duration? pollAfter}) {
    final thread = json == null ? null : ConversationThread.fromJson(json, pollAfter: pollAfter);
    if (thread == null) throw const Agent44Exception('Unexpected response');
    return thread;
  }
}
