import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/semantics.dart' show SemanticsService;

import '../../api/conversations_api.dart' show ConversationsApi;
import '../../client.dart';
import '../../core/exceptions.dart' show Agent44Exception;
import '../../messenger/outbox.dart';
import '../../models/conversation.dart';
import '../../models/events.dart';
import '../../models/message_content.dart';
import '../../models/messenger.dart';
import '../common.dart';
import '../glyphs.dart';
import '../help/search_screen.dart';
import '../material.dart';
import '../material_fallback.dart';
import '../scope.dart';
import 'chatbox/bubbles.dart';
import 'chatbox/composer.dart';
import 'chatbox/header.dart';
import 'chatbox/quick_replies.dart';
import 'messenger_screen.dart' show ConversationListScreen;
import 'messenger_style.dart';

export 'chatbox/bubbles.dart' show MessageBubble, ChatEntry;
export 'chatbox/composer.dart' show Composer;

/// One conversation, as a chatbox: the team's header, the thread, the composer, and
/// the rating once it's closed.
///
/// With no [conversationId], it's a new conversation, created by the first message,
/// unless [resumeLatest] is on. New and open conversations also show the app's local
/// messages ([Agent44.showMessage]); new ones start with the welcome messages.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    this.conversationId,
    this.initialMessage,
    this.pollInterval = const Duration(seconds: 4),
    this.resumeLatest = false,
  });

  final String? conversationId;

  /// With no [conversationId]: open the user's newest open conversation, or a new one
  /// when there's none (or it can't be looked up within 10 seconds). The screen shows straight
  /// away and loads while it looks; a message written meanwhile goes to the
  /// conversation it finds. This is how [Agent44.openChat] opens the chat.
  final bool resumeLatest;

  /// Prefills the composer.
  final String? initialMessage;

  /// How often to check for replies while the screen is visible, when agent44 doesn't say.
  ///
  /// agent44 says how soon to check again with every answer
  /// ([ConversationThread.pollAfter]: a couple of seconds while a reply is likely, up to
  /// half a minute while it's quiet or closed), and the screen follows it, kept between
  /// [minPollInterval] and [maxPollInterval]. After a failed check it waits twice as long
  /// each time, up to [maxPollInterval]. A push for the conversation, the app coming back
  /// to the foreground and the chat being uncovered check at once.
  final Duration pollInterval;

  /// The shortest wait between checks that agent44's suggestion can ask for.
  static const minPollInterval = Duration(seconds: 2);

  /// The longest wait between checks: agent44's suggestion, and the back-off after failures.
  static const maxPollInterval = Duration(seconds: 60);

  static final _open = <String, int>{};

  /// Whether the conversation is visible right now: its screen is on top of its
  /// navigator, in a tab that's showing (not offstage, as in an `IndexedStack`), while
  /// the app is in the foreground. A push for it then needn't show, since its replies
  /// appear in the thread. False while a help search, the history or a sheet covers it.
  static bool isOpen(String conversationId) => (_open[conversationId] ?? 0) > 0;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late String? _id = widget.conversationId;

  /// Looking up the newest open conversation ([ConversationScreen.resumeLatest]).
  Future<void>? _resolving;
  late bool _startedNew = widget.conversationId == null && !widget.resumeLatest;

  /// When the screen opened: the time the messenger's starter is drawn at.
  final DateTime _openedAt = DateTime.now();
  bool _openedReported = false;
  Conversation? _conversation;
  final List<Message> _messages = [];
  final Map<String, MessageContent> _answered = {};
  MessengerSettings? _settings;
  Object? _loadError;
  String? _answerError;
  String? _busyEntry;

  /// The quick-reply chip whose answer is on its way (the others fade out).
  String? _chosenChip;
  bool _loading = false;
  bool _loadedOnce = false;

  /// Older messages than [_messages]' first exist on the server (its `has_more`).
  /// Always false from a server without conversation paging.
  bool _hasOlder = false;
  bool _loadingOlder = false;
  Object? _olderError;
  Timer? _poll;
  AppLifecycleListener? _lifecycle;
  StreamSubscription<String>? _activity;
  StreamSubscription<void>? _local;
  StreamSubscription<void>? _outboxChanges;
  StreamSubscription<OutboxSent>? _outboxSent;
  Agent44Client? _client;
  bool _foreground = true;

  /// This chat's name in the client's [MessageOutbox]: its conversation's id, or the
  /// outbox's name for a chat that has none yet (which then leads to the one it opens).
  String? _thread;

  /// The newest `created_at` a check returned: what the next one asks for news since.
  /// Only checks move it, never a message just sent: a reply stored between the last
  /// check and the send is older than the sent message, and would be skipped.
  String? _cursor;

  /// Pictures sent from this screen, by attachment id, as they are on the device: drawn
  /// in the bubble while the message is on its way and after it's stored, so the photo
  /// doesn't blink while the server's copy would load.
  final Map<String, Uint8List> _localImages = {};

  /// The ids of messages sent from this screen. A full reload that was already on its way
  /// when one was stored doesn't have it yet, and mustn't take it off the screen.
  final Set<String> _sentHere = {};

  /// Whether this screen's route is the top one (true outside a route). While another
  /// screen covers the chat (help search, history, a sheet), polling pauses; it catches
  /// up as soon as the chat is on top again.
  bool _routeCurrent = true;

  /// Whether this screen is in a part of the tree that's showing: false while it's
  /// offstage (a hidden `IndexedStack` tab, an `Offstage`, tickers turned off).
  bool _onstage = true;

  /// The conversation this screen counts as open in [ConversationScreen.isOpen].
  String? _registered;
  final _scroll = ScrollController();

  /// A check under way (see [_refresh]): checks never overlap. One asked for meanwhile
  /// runs once it's done ([_checkAgain], as a full reload with [_checkAgainFull]).
  Future<void>? _checking;
  bool _checkAgain = false;
  bool _checkAgainFull = false;

  /// Failed checks in a row, for the back-off.
  int _failures = 0;

  /// Whether the user can see the chat: the only time it checks for replies by itself.
  bool get _visible => _foreground && _routeCurrent && _onstage;

  /// Counts the conversation as open ([ConversationScreen.isOpen]) only while it's visible.
  void _syncOpen() => _track(_visible ? _id : null);

  void _track(String? id) {
    if (_registered == id) return;
    final open = ConversationScreen._open;
    if (_registered != null) {
      final n = (open[_registered!] ?? 1) - 1;
      n <= 0 ? open.remove(_registered) : open[_registered!] = n;
    }
    if (id != null) open[id] = (open[id] ?? 0) + 1;
    _registered = id;
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _foreground = true;
        _syncOpen();
        if (_visible) _refresh();
        // Back in the app: what couldn't be sent goes out again.
        final thread = _thread;
        if (thread != null) _client?.outbox.retryFailed(thread);
      },
      onHide: () {
        _foreground = false;
        _syncOpen();
      },
    );
    if (_id != null) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(full: true));
    } else if (widget.resumeLatest) {
      _loading = true;
    }
    _scroll.addListener(_maybeLoadOlder);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depends on the route's isCurrent and on TickerMode, so this runs again when a
    // screen is pushed over the chat or popped off it, and when its tab is shown or
    // hidden; no RouteObserver needed in the app.
    final wasVisible = _visible;
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    // A hidden IndexedStack tab reports itself through Visibility.of; Offstage and
    // TickerMode(enabled: false) through TickerMode. Both make this run again on change.
    // TickerMode.valuesOf, its replacement, is newer than the oldest Flutter the SDK supports.
    // ignore: deprecated_member_use
    _onstage = Visibility.of(context) && TickerMode.of(context);
    _syncOpen();
    // Visible again: check once now rather than waiting for the next poll.
    if (_visible && !wasVisible && _id != null && _loadedOnce) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
    if (_client != null) return;
    final scope = Agent44Scope.of(context);
    final client = _client = scope.client;
    _settings = scope.settings;
    _activity = client.conversationActivity.listen((id) {
      if (id == _id) _refresh();
    });
    _local = client.localMessagesChanged.listen((_) {
      if (mounted) setState(() {});
    });
    client.conversations.settings().then((s) {
      if (mounted) setState(() => _settings = s);
    }, onError: (Object _) {});
    final outbox = client.outbox;
    final thread = _thread = _id ?? outbox.newThread;
    _outboxChanges = outbox.changes.listen((_) {
      if (mounted) setState(() {});
    });
    _outboxSent = outbox.sent.listen(_onSent);
    if (_id == null && widget.resumeLatest) {
      // Written while the conversation is looked up: shown at once, sent to the one found.
      outbox.hold(thread);
      _resolving = _resolveLatest(client, thread);
    } else {
      _reportOpened();
      // What an earlier visit left unsent here is tried again.
      outbox.retryFailed(thread);
    }
  }

  /// [ChatOpened] once the screen knows which conversation it shows.
  void _reportOpened() {
    if (_openedReported) return;
    _openedReported = true;
    _client?.emit(ChatOpened(conversationId: _id));
  }

  Future<void> _resolveLatest(Agent44Client client, String thread) async {
    String? id;
    try {
      // Capped well below the client's own timeout and retries: past that, the user is
      // better off writing in a new conversation than watching a spinner.
      final conversations = await client.conversations.list().timeout(const Duration(seconds: 10));
      id = conversations.where((c) => !c.isClosed).firstOrNull?.id;
    } catch (_) {
      // Offline or too slow: start a new one; sending tells the user what's wrong.
    }
    // Whether or not the screen is still there: what was written meanwhile goes to the
    // conversation found, or opens a new one.
    client.outbox.release(thread, into: id);
    client.outbox.retryFailed(thread);
    _resolving = null;
    if (!mounted) return;
    setState(() {
      _id = id;
      _startedNew = id == null;
      _loading = id != null;
    });
    _syncOpen();
    _reportOpened();
    if (id != null) unawaited(_refresh(full: true));
  }

  @override
  void dispose() {
    _reportOpened();
    _client?.emit(ChatClosed(conversationId: _id));
    _track(null);
    _activity?.cancel();
    _local?.cancel();
    _outboxChanges?.cancel();
    _outboxSent?.cancel();
    _poll?.cancel();
    _lifecycle?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Agent44Scope get _scope => Agent44Scope.of(context);

  /// Checks for new messages ([full]: reloads the latest page), then schedules the next
  /// check. Checks never overlap: one asked for while another is under way (a push, a
  /// resume, the poll) runs once that one is done, so a slow network can't pile them up.
  Future<void> _refresh({bool full = false}) {
    final running = _checking;
    if (running != null) {
      _checkAgain = true;
      _checkAgainFull |= full;
      return running;
    }
    if (_id == null || !mounted) return Future.value();
    _poll?.cancel();
    return _checking = () async {
      var nextFull = full;
      do {
        _checkAgain = _checkAgainFull = false;
        final next = await _check(full: nextFull);
        nextFull = _checkAgainFull;
        if (!_checkAgain) _schedulePoll(next);
      } while (_checkAgain && mounted);
      _checking = null;
    }();
  }

  /// Polls again after [delay], while the chat is visible. Not visible, it doesn't: the
  /// chat checks at once when it is again (see [didChangeDependencies] and the lifecycle).
  void _schedulePoll(Duration delay) {
    _poll?.cancel();
    if (!mounted || _id == null) return;
    _poll = Timer(delay, () {
      if (!mounted) return;
      // Checked on each poll too, in case the route change wasn't reported.
      _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
      _syncOpen();
      if (_visible) {
        _refresh();
      } else {
        // Covered, hidden or offstage: wait, without polling, until it's visible again.
        _schedulePoll(ConversationScreen.maxPollInterval);
      }
    });
  }

  /// How long to wait after a check: agent44's [ConversationThread.pollAfter] (within
  /// the screen's bounds), else [ConversationScreen.pollInterval]; after failures, twice
  /// as long for each one in a row, up to [ConversationScreen.maxPollInterval].
  Duration _nextPoll(Duration? suggested) {
    if (_failures > 0) {
      final backoff = widget.pollInterval * (1 << _failures.clamp(0, 6));
      return backoff > ConversationScreen.maxPollInterval ? ConversationScreen.maxPollInterval : backoff;
    }
    if (suggested == null) return widget.pollInterval;
    if (suggested < ConversationScreen.minPollInterval) return ConversationScreen.minPollInterval;
    if (suggested > ConversationScreen.maxPollInterval) return ConversationScreen.maxPollInterval;
    return suggested;
  }

  /// One check for new messages. Returns how long to wait before the next one.
  Future<Duration> _check({bool full = false}) async {
    final id = _id;
    if (id == null || !mounted) return widget.pollInterval;
    try {
      final since = full ? null : _cursor;
      final thread = await _scope.client.conversations.get(id, since: since);
      if (!mounted) return widget.pollInterval;
      // The first answer after failed checks: agent44 is reachable again.
      final recovered = _failures > 0;
      _failures = 0;
      if (thread.messages.isNotEmpty) _cursor = thread.messages.last.createdAtRaw;
      final known = _messages.map((m) => m.id).toSet();
      final fresh = thread.messages.where((m) => !known.contains(m.id)).toList();
      final announce = _loadedOnce;
      // The latest page (not a poll): older pages already loaded stay above it.
      final kept = since == null ? _olderThan(thread.messages) : const <Message>[];
      setState(() {
        _loadError = null;
        _loading = false;
        _loadedOnce = true;
        if (full) {
          // Just sent from here, and newer than this page: the page was read before it was stored.
          final page = {for (final m in thread.messages) m.id};
          final newest = thread.messages.lastOrNull?.createdAt;
          final justSent = [
            for (final m in _messages)
              if (_sentHere.contains(m.id) && !page.contains(m.id) && (newest == null || m.createdAt.isAfter(newest))) m,
          ];
          _messages
            ..clear()
            ..addAll(kept)
            ..addAll(thread.messages)
            ..addAll(justSent);
        } else {
          _messages.addAll(fresh);
          // A reply can be older than a message sent (and shown) before this check saw it.
          _messages.sort(_byTime);
        }
        // With nothing kept above it, the latest page's first message is the oldest.
        if (since == null && kept.isEmpty) _hasOlder = thread.hasMore;
        _conversation = thread.conversation;
      });
      // agent44 has these: their "sending" bubbles go (also when only the answer was lost).
      final outbox = _scope.client.outbox;
      final chat = _thread;
      if (chat != null) {
        outbox.settle(chat, [for (final m in thread.messages) ?m.clientId]);
        if (recovered) outbox.retryFailed(chat);
      }
      if (since == null) _checkOlderAfterLayout();
      // A confirm card's action finished when the AI agent writes again: a poll only
      // brings new messages, so reload the page for the card's own new status.
      if (since != null && fresh.any((m) => !m.isFromUser) && _messages.any(_confirmRunning)) {
        _checkAgain = _checkAgainFull = true;
      }
      if (announce) {
        for (final m in fresh.where((m) => !m.isFromUser)) {
          _client?.emit(MessageReceived(conversationId: id, message: m));
        }
        _announceIncoming(fresh);
      }
      if (thread.conversation.unread || fresh.any((m) => !m.isFromUser)) {
        unawaited(_scope.client.conversations.markRead(id).then((_) {}, onError: (Object _) {}));
      }
      // A full page means more came than fit: fetch the rest straight away.
      if (since != null && thread.hasMore && fresh.isNotEmpty) return Duration.zero;
      return _nextPoll(thread.pollAfter);
    } catch (e) {
      if (!mounted) return widget.pollInterval;
      _failures++;
      if (_loading) setState(() => _loadError = e);
      return _nextPoll(null);
    }
  }

  /// Reads out the newest reply that came in while the chat is open, for screen readers
  /// (the first load and the user's own messages are never read out).
  void _announceIncoming(List<Message> fresh) {
    final m = fresh.where((m) => !m.isFromUser).lastOrNull;
    if (m == null || !mounted) return;
    final strings = _scope.strings;
    final name = m.authorName ?? strings.support;
    final who = m.isFromAiAgent ? '$name (${strings.aiLabel})' : name;
    final text = m.body.trim().isNotEmpty ? m.body.trim() : (m.attachments.isNotEmpty ? strings.sentAFile : '');
    if (text.isEmpty) return;
    unawaited(SemanticsService.sendAnnouncement(View.of(context), strings.incomingMessageLabel(who, text), Directionality.of(context)));
  }

  /// The messages above [page] (the latest page) that are already loaded: everything
  /// before the first one it shares with [_messages]. None when it shares none, as
  /// there could be a gap between them.
  List<Message> _olderThan(List<Message> page) {
    final ids = {for (final m in page) m.id};
    final first = _messages.indexWhere((m) => ids.contains(m.id));
    return first <= 0 ? const [] : _messages.sublist(0, first);
  }

  /// Loads the page before the oldest message when the thread is scrolled (or fits)
  /// to its top.
  void _maybeLoadOlder() {
    if (!_hasOlder || _loadingOlder || _olderError != null || !_scroll.hasClients) return;
    // The thread is reversed: what's after the viewport is above it, the older end.
    if (_scroll.position.extentAfter >= 300) return;
    // The position can change during layout, too late in the frame to set state.
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeLoadOlder();
      });
    } else {
      unawaited(_loadOlder());
    }
  }

  /// A thread too short to scroll can't be scrolled to its top, so check once it's laid out.
  void _checkOlderAfterLayout() {
    if (!_hasOlder) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeLoadOlder();
    });
  }

  Future<void> _loadOlder() async {
    final id = _id;
    if (id == null || !_hasOlder || _loadingOlder || _messages.isEmpty || !mounted) return;
    final oldest = _messages.first;
    setState(() {
      _loadingOlder = true;
      _olderError = null;
    });
    var loaded = false;
    try {
      // Exactly as the server sent it: a DateTime would lose the microseconds.
      final page = await _scope.client.conversations.get(id, before: oldest.createdAtRaw, beforeId: oldest.id);
      // A full reload that couldn't keep the loaded pages moved the top: this one no longer fits.
      if (!mounted || _id != id || _messages.firstOrNull?.id != oldest.id) return;
      final known = {for (final m in _messages) m.id};
      final older = page.messages.where((m) => !known.contains(m.id)).toList();
      loaded = true;
      setState(() {
        _messages.insertAll(0, older);
        // A page with nothing new can't move the cursor, so asking again would loop.
        _hasOlder = page.hasMore && older.isNotEmpty;
      });
    } catch (e) {
      if (mounted) setState(() => _olderError = e);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
    if (loaded && mounted) _checkOlderAfterLayout();
  }

  /// Thread order: when it was stored, then its id (as agent44 orders a page).
  static int _byTime(Message a, Message b) {
    final byTime = a.createdAt.compareTo(b.createdAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  /// Send: the message is in the thread at once and goes out in the background
  /// ([MessageOutbox]), so the composer is free for the next one. The first message of
  /// a new chat opens the conversation ([_onSent]).
  void _queue(String body, List<OutgoingAttachment> attachments) {
    final thread = _thread;
    if (thread == null) return;
    for (final a in attachments) {
      if (a.bytes != null) _localImages[a.id] = a.bytes!;
    }
    // A new chat that shows the messenger's starter opens its conversation from it
    // (agent44 matches typed text to a choice's label).
    _scope.client.outbox.add(thread, body: body, attachments: attachments, starter: _opening?.answer());
    // Scrolled up in the history: back to the end, where the message is.
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  /// One of this chat's messages went in: the stored message takes the place of the
  /// "sending" one, in the same frame. Opening a new chat's conversation happens here.
  void _onSent(OutboxSent sent) {
    final client = _client;
    final thread = _thread;
    if (!mounted || client == null || thread == null || sent.thread != client.outbox.resolve(thread)) return;
    final message = sent.message;
    final opened = sent.opened;
    if (message != null) _sentHere.add(message.id);
    if (sent.started && opened != null) {
      setState(() {
        _id = opened.conversation.id;
        _conversation = opened.conversation;
        _loadedOnce = true;
        final known = {for (final m in _messages) m.id};
        _messages
          ..addAll([
            for (final m in opened.messages)
              if (known.add(m.id)) m.id == message?.id ? message! : m,
          ])
          ..sort(_byTime);
        _hasOlder = opened.hasMore;
        _olderError = null;
      });
      _syncOpen();
      _schedulePoll(_soonAfterSend);
      // The conversation exists, so the message was sent even if the answer left it out.
      if (message == null) unawaited(_refresh(full: true));
      return;
    }
    if (message == null) return;
    setState(() {
      if (!_messages.any((m) => m.id == message.id)) {
        _messages
          ..add(message)
          ..sort(_byTime);
      }
    });
    // Sending reopens a closed conversation: pick up its new status.
    if (_conversation?.isClosed ?? false) {
      unawaited(_refresh(full: true));
    } else if (_checking == null) {
      _schedulePoll(_soonAfterSend);
    }
  }

  /// How long after a message went in to check again: a second. A reply is likely now, and
  /// agent44 says whether the AI agent is already writing one ([Conversation.typing]), so
  /// the typing indicator shows right after the message instead of a poll later. An app
  /// that set [ConversationScreen.pollInterval] above the longest wait keeps its own pace.
  Duration get _soonAfterSend =>
      widget.pollInterval > ConversationScreen.maxPollInterval ? widget.pollInterval : const Duration(seconds: 1);

  /// Sends an answer to a picker or field and waits for agent44: the question is only
  /// marked answered once it's in. Typed messages go through [_queue] instead.
  Future<void> _send(String body, List<String> attachmentIds, {ContentAnswer? answer}) async {
    // Written while the conversation was being looked up: it goes to the one found.
    final resolving = _resolving;
    if (resolving != null) await resolving;
    if (!mounted) return;
    final client = _scope.client;
    final conversations = client.conversations;
    if (_id == null) {
      final thread = await conversations.create(body: body, attachmentIds: attachmentIds, answer: answer);
      if (!mounted) return;
      setState(() {
        _id = thread.conversation.id;
        _conversation = thread.conversation;
        _loadedOnce = true;
        _messages
          ..clear()
          ..addAll(thread.messages);
        _hasOlder = thread.hasMore;
        _olderError = null;
      });
      _syncOpen();
      // A reply is likely now: poll at the usual rate from here.
      _schedulePoll(widget.pollInterval);
      // The conversation exists now, so the message was sent even if the response left
      // the messages out: report it when there is one, else load the thread to show it.
      final sent = thread.messages.where((m) => m.isFromUser).lastOrNull ?? thread.messages.lastOrNull;
      if (sent != null) {
        client.emit(MessageSent(conversationId: thread.conversation.id, message: sent));
      } else {
        unawaited(_refresh(full: true));
      }
    } else {
      final message = await conversations.send(_id!, body: body, attachmentIds: attachmentIds, answer: answer);
      if (!mounted) return;
      setState(() {
        if (!_messages.any((m) => m.id == message.id)) _messages.add(message);
      });
      client.emit(MessageSent(conversationId: _id!, message: message));
      // Sending reopens a closed conversation: pick up its new status.
      if (_conversation?.isClosed ?? false) {
        unawaited(_refresh(full: true));
      } else if (_checking == null) {
        // A reply is likely now, so don't wait out a quiet conversation's slower poll.
        _schedulePoll(widget.pollInterval);
      }
    }
  }

  Future<void> _answer(
    ChatEntry entry, {
    required String label,
    required ContentAnswer answer,
    required MessageContent updated,
    required Agent44Event event,
  }) async {
    final client = _scope.client;
    setState(() {
      _busyEntry = entry.id;
      _answerError = null;
    });
    try {
      await _send(label, const [], answer: answer);
      if (entry.isLocal) {
        client.updateLocalMessage(entry.id, updated);
      } else if (mounted) {
        setState(() => _answered[entry.id] = updated);
      }
      client.emit(event);
    } catch (e) {
      if (mounted) setState(() => _answerError = _scope.describe(e));
    } finally {
      if (mounted) {
        setState(() {
          _busyEntry = null;
          _chosenChip = null;
        });
      }
    }
  }

  void _choose(ChatEntry entry, PickerContent picker, PickerChoice choice) {
    // The starter's question: the choice opens the conversation, sent like a typed message.
    final opening = _opening;
    if (entry.isStarter) {
      final thread = _thread;
      if (opening == null || thread == null) return;
      _scope.client.outbox.add(
        thread,
        body: choice.label,
        starter: opening.answer(choice: choice.value),
      );
      _scope.client.emit(PickerAnswered(pickerId: picker.id, value: choice.value, label: choice.label));
      if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
      return;
    }
    _chosenChip = choice.value;
    _answer(
      entry,
      label: choice.label,
      answer: ContentAnswer(id: picker.id, value: choice.value, messageId: entry.isLocal ? null : entry.id),
      updated: picker.answered(choice.value),
      event: PickerAnswered(pickerId: picker.id, value: choice.value, label: choice.label),
    );
  }

  /// The messenger's starter ([MessengerSettings.starter]), while this is a new chat that
  /// hasn't opened its conversation yet: drawn as its sender's messages, its question's
  /// choices as quick replies. Once the first message opens the conversation, agent44
  /// has written the same messages, and the thread shows them instead.
  WorkflowStarter? get _opening => _startedNew && _id == null && _messages.isEmpty ? _settings?.starter : null;

  /// The newest line's question, when its choices are quick replies still waiting for an answer.
  PickerContent? _quickReplies(List<ChatEntry> entries) {
    final last = entries.lastOrNull;
    final content = last?.content;
    if (last == null || last.mine || content is! PickerContent || !content.isQuickReplies || content.selected != null) return null;
    return content;
  }

  void _submitField(ChatEntry entry, FieldContent field, String value) => _answer(
    entry,
    label: value,
    answer: ContentAnswer(id: field.id, value: value, messageId: entry.isLocal ? null : entry.id),
    updated: field.answered(value),
    event: FieldSubmitted(fieldId: field.id, value: value),
  );

  static bool _confirmRunning(Message m) {
    final content = m.content;
    return content is ConfirmContent && content.status == ConfirmStatus.confirmed;
  }

  /// Confirm or Cancel on the AI agent's confirm card. The tap is never repeated by
  /// itself: a refusal (answered, expired, taken over) shows the card as it now stands.
  Future<void> _confirm(ChatEntry entry, ConfirmContent card, bool confirm) async {
    final id = _id;
    if (id == null || entry.isLocal) return;
    setState(() {
      _busyEntry = entry.id;
      _answerError = null;
    });
    Message? updated;
    try {
      updated = await _scope.client.conversations.confirm(id, entry.id, confirm: confirm);
    } catch (e) {
      updated = ConversationsApi.confirmRefusal(e);
      if (mounted) setState(() => _answerError = _scope.describe(e));
    }
    if (!mounted) return;
    setState(() {
      _busyEntry = null;
      final i = _messages.indexWhere((m) => m.id == entry.id);
      if (updated != null && i >= 0) _messages[i] = updated;
    });
    // The AI agent writes how it went next.
    if (_id == id && _checking == null) _schedulePoll(_soonAfterSend);
  }

  /// "Try again" or "Delete" on a message that couldn't be sent.
  void _retryOrDiscard(ChatEntry entry, {required bool retry}) {
    final thread = _thread;
    final clientId = entry.clientId;
    if (thread == null || clientId == null) return;
    final outbox = _scope.client.outbox;
    retry ? outbox.retry(thread, clientId) : outbox.discard(thread, clientId);
  }

  List<ChatEntry> _entries() {
    final client = _scope.client;
    final settings = _settings;
    final name = settings?.aiAgentName ?? (settings == null || settings.name.isEmpty ? null : settings.name);
    final avatar = settings?.team.firstOrNull?.avatarUrl ?? settings?.logoUrl;
    final closed = _conversation?.isClosed ?? false;
    final entries = <ChatEntry>[
      for (final m in _messages) ChatEntry.fromMessage(m, content: _answered[m.id], localImages: _localImages),
      if (_startedNew)
        for (final m in client.welcomeMessages) ChatEntry.fromLocal(m, name: name, avatarUrl: avatar),
      if (_opening case final starter?) ...ChatEntry.starter(starter, _openedAt),
      if (!closed)
        for (final m in client.localMessages) ChatEntry.fromLocal(m, name: name, avatarUrl: avatar),
    ];
    entries.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    // Then the user's messages that aren't in yet, in the order written: always last,
    // whatever this device's clock says. One that's stored already is shown once, as stored.
    final thread = _thread;
    if (thread != null) {
      final stored = {for (final m in _messages) ?m.clientId};
      entries.addAll([
        for (final o in client.outbox.items(thread))
          if (!stored.contains(o.clientId)) ChatEntry.fromOutgoing(o),
      ]);
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    final strings = scope.strings;
    final conversation = _conversation;
    final settings = _settings;
    final entries = _entries();
    final closed = conversation?.isClosed ?? false;
    final quickReplies = closed ? null : _quickReplies(entries);
    final quickRepliesEntry = quickReplies == null ? null : entries.last;
    // Someone is writing a reply (the AI agent, between the user's message and its answer).
    final typing = closed ? null : conversation?.typing;
    final waitingForTeam = _id != null && _messages.isNotEmpty && _messages.every((m) => m.isFromUser) && !closed && typing == null;
    final help = settings?.helpCenter;

    final header = <Widget>[
      if (_loadingOlder)
        const Padding(
          key: ValueKey('older-loading'),
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
        )
      else if (_olderError != null)
        _OlderError(
          key: const ValueKey('older-error'),
          error: _olderError!,
          onRetry: () {
            setState(() => _olderError = null);
            unawaited(_loadOlder());
          },
        ),
    ];

    final footer = <Widget>[
      if (typing != null)
        TypingBubble(
          key: const ValueKey('typing'),
          name: typing.name,
          isAgent: typing.isAgent,
          // The AI agent has the workspace's face, as on its local messages.
          avatarUrl: typing.isAgent ? (settings?.team.firstOrNull?.avatarUrl ?? settings?.logoUrl) : null,
        ),
      if (waitingForTeam)
        SystemNote(
          key: const ValueKey('first-reply'),
          glyph: Glyphs.clock,
          text: settings != null && settings.expectedReply.isNotEmpty ? settings.expectedReply : strings.firstReplyNote,
        ),
      if (_answerError != null) SystemNote(key: const ValueKey('answer-error'), glyph: Glyphs.alert, text: _answerError!),
      if (closed) SystemNote(key: const ValueKey('closed'), glyph: Glyphs.checkCircle, text: strings.closedConversation),
      if (conversation != null && !closed && (conversation.askEmail || _EmailCard.saved.containsKey(conversation.id)))
        _EmailCard(key: ValueKey('email-${conversation.id}'), conversationId: conversation.id),
      if (conversation != null && conversation.ratingRequested)
        _RatingCard(key: const ValueKey('rating'), conversationId: conversation.id, onRated: () => _refresh(full: true)),
    ];

    final card = TeamCard(settings: settings);
    // A phone sideways with the keyboard up has room for the messages and the message box only:
    // the top bar and, in an empty chat, the team card step aside until the keyboard closes.
    final crowded = keyboardCrowded(context);
    final gone = _loadError is Agent44Exception && (_loadError as Agent44Exception).isNotFound && _messages.isEmpty;
    final Widget body;
    if (_loadError == null && !(_loading && _messages.isEmpty) && (entries.isNotEmpty || footer.isNotEmpty)) {
      body = ChatThread(
        entries: entries,
        top: card,
        header: header,
        footer: footer,
        controller: _scroll,
        busyEntryId: _busyEntry,
        onChoose: _busyEntry == null ? _choose : null,
        onSubmitField: _busyEntry == null ? _submitField : null,
        onConfirm: _busyEntry == null ? _confirm : null,
        onRetry: (entry) => _retryOrDiscard(entry, retry: true),
        onDiscard: (entry) => _retryOrDiscard(entry, retry: false),
      );
    } else {
      final Widget state;
      if (gone) {
        // A push or link for a conversation that was deleted: say so, and offer the user's
        // conversations, not a retry and a message box that would write into nothing.
        state = EmptyView(
          glyph: Glyphs.chats,
          message: scope.describe(_loadError!),
          action: FilledButton.tonal(
            onPressed: () => scope.push(context, const ConversationListScreen(back: true)),
            child: Text(strings.history),
          ),
        );
      } else if (_loadError != null && _messages.isEmpty) {
        state = ErrorView(
          error: _loadError!,
          onRetry: () {
            setState(() => _loadError = null);
            _refresh(full: true);
          },
        );
      } else if (_loading && _messages.isEmpty) {
        state = const LoadingView();
      } else {
        state = _EmptyChat(settings: settings);
      }
      body = crowded
          ? const SizedBox.shrink()
          : Column(
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: card),
                Expanded(child: state),
              ],
            );
    }

    final palette = MessengerPalette.of(context);
    return Scaffold(
      backgroundColor: pageBackground(context),
      body: AnnotatedRegion(
        value: palette.overlay,
        child: Stack(
          children: [
            // Taller than the gradient's reach, so it fades out before its bottom edge.
            const Positioned(left: 0, top: 0, right: 0, height: 440, child: BrandGradient()),
            const Positioned(left: 0, top: 0, right: 0, height: 440, child: BrandDots()),
            Column(
              children: [
                if (!crowded)
                  ChatTopBar(
                    actions: [
                      if (settings != null && settings.showHelp && help != null)
                        MessengerRoundButton(
                          glyph: Glyphs.search,
                          tooltip: strings.searchHelpTooltip,
                          // "Send us a message" in the search comes back here.
                          onPressed: () => scope.push(context, HelpSearchScreen(onContactTeam: (search) => Navigator.of(search).pop())),
                        ),
                      MessengerRoundButton(
                        glyph: Glyphs.chats,
                        tooltip: strings.history,
                        onPressed: () => scope.push(context, const ConversationListScreen(back: true)),
                      ),
                    ],
                  ),
                Expanded(
                  child: MediaQuery.removePadding(context: context, removeTop: true, removeBottom: true, child: body),
                ),
                if (quickReplies != null && quickRepliesEntry != null)
                  QuickReplies(
                    key: ValueKey('quick-replies-${quickRepliesEntry.id}'),
                    picker: quickReplies,
                    onChoose: _busyEntry == null ? (choice) => _choose(quickRepliesEntry, quickReplies, choice) : null,
                    chosen: _busyEntry == quickRepliesEntry.id ? _chosenChip : null,
                  ),
                if (!gone) Composer(onSend: _queue, initialText: widget.initialMessage),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Older messages didn't load: why, and a retry, above the oldest message.
class _OlderError extends StatelessWidget {
  const _OlderError({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
      child: Column(
        children: [
          Text(
            scope.describe(error),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          TextButton(onPressed: onRetry, child: Text(scope.strings.retry)),
        ],
      ),
    );
  }
}

/// A new conversation with nothing in it yet: the team's faces, the greeting and the
/// intro, under the team's card.
class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.settings});
  final MessengerSettings? settings;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    // The card says when the team replies, unless it says the AI agent answers instead.
    final replyNote = s != null && s.expectedReply.isNotEmpty && s.aiAgentName != null && !s.teamOnline && !s.introMentionsReplyTime;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The card already shows the logo: faces only when there are people to show.
            if (scope.theme.chatStyle.showTeamAvatars && s != null && s.team.isNotEmpty) ...[
              TeamAvatars(settings: s, size: 48, border: palette.page),
              const SizedBox(height: 16),
            ],
            if (s != null && s.greeting.isNotEmpty)
              GreetingText(
                s.greeting,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: palette.text,
                  fontSize: 22,
                  height: 28 / 22,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.3,
                ),
              ),
            if (s != null && s.intro.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                s.intro,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 14, height: 20 / 14),
              ),
            ],
            if (replyNote) ...[const SizedBox(height: 8), SystemNote(glyph: Glyphs.clock, text: s.expectedReply)],
          ],
        ),
      ),
    );
  }
}

/// "Get the reply by email" ([Conversation.askEmail]): while the conversation waits on the
/// team and the user left no address, a card asks for one. Saved, it says where replies go
/// and that a confirmation email is on its way; closed, it stays away in this conversation
/// until the app restarts.
class _EmailCard extends StatefulWidget {
  const _EmailCard({super.key, required this.conversationId});
  final String conversationId;

  /// Conversations whose card the user closed, for as long as the app runs.
  static final Set<String> dismissed = {};

  /// Addresses saved from the card, by conversation, so the line stays after the next read
  /// stops asking.
  static final Map<String, SavedEmail> saved = {};

  @override
  State<_EmailCard> createState() => _EmailCardState();
}

class _EmailCardState extends State<_EmailCard> {
  final _email = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final scope = Agent44Scope.of(context);
    final address = _email.text.trim();
    if (!_looksLikeEmail(address)) {
      setState(() => _error = scope.strings.emailCaptureInvalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await scope.client.conversations.saveEmail(widget.conversationId, address);
      if (mounted) setState(() => _EmailCard.saved[widget.conversationId] = saved);
    } catch (e) {
      if (mounted) setState(() => _error = scope.describe(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static bool _looksLikeEmail(String value) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value) && value.length <= 254;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final scheme = Theme.of(context).colorScheme;
    final palette = MessengerPalette.of(context);
    final saved = _EmailCard.saved[widget.conversationId];
    if (saved != null) {
      return SystemNote(
        glyph: Glyphs.mail,
        text: strings.emailCaptureSavedLabel(saved.email, confirmed: saved.confirmed),
      );
    }
    if (_EmailCard.dismissed.contains(widget.conversationId)) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.emailCaptureTitle,
                      style: Theme.of(
                        context,
                      ).textTheme.titleSmall?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.emailCaptureDismiss,
                onPressed: () => setState(() => _EmailCard.dismissed.add(widget.conversationId)),
                icon: GlyphIcon(Glyphs.close, size: 18, color: palette.muted),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Text(strings.emailCaptureBody, style: TextStyle(color: palette.muted, fontSize: 14, height: 1.4)),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: strings.emailCaptureLabel,
                    textField: true,
                    child: TextField(
                      contextMenuBuilder: sdkTextFieldContextMenu,
                      controller: _email,
                      enabled: !_saving,
                      maxLength: 254,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      autocorrect: false,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: strings.emailCaptureHint,
                        hintStyle: TextStyle(color: palette.muted),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: palette.page,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.strong,
                    foregroundColor: palette.onStrong,
                    minimumSize: const Size(64, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _saving
                      ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: palette.onStrong))
                      : Text(strings.emailCaptureSave),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: scheme.error, fontSize: 13)),
              ),
            ),
        ],
      ),
    );
  }
}

class _RatingCard extends StatefulWidget {
  const _RatingCard({super.key, required this.conversationId, required this.onRated});
  final String conversationId;
  final VoidCallback onRated;

  @override
  State<_RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends State<_RatingCard> {
  int _rating = 0;
  final _comment = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final scope = Agent44Scope.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await scope.client.conversations.rate(widget.conversationId, _rating, comment: _comment.text);
      widget.onRated();
    } catch (e) {
      if (mounted) setState(() => _error = scope.describe(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final scheme = Theme.of(context).colorScheme;
    final palette = MessengerPalette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          Text(
            strings.rateTitle,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: strings.ratingStarLabel(i),
                  onPressed: _saving ? null : () => setState(() => _rating = i),
                  icon: GlyphIcon(
                    i <= _rating ? Glyphs.starFilled : Glyphs.star,
                    color: i <= _rating ? const Color(0xFFF5B82E) : palette.muted,
                    size: 30,
                    strokeWidth: 1.6,
                  ),
                ),
            ],
          ),
          if (_rating > 0) ...[
            TextField(
              contextMenuBuilder: sdkTextFieldContextMenu,
              controller: _comment,
              maxLength: 1000,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                hintText: strings.rateCommentHint,
                counterText: '',
                filled: true,
                fillColor: palette.page,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _saving ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: palette.strong,
                foregroundColor: palette.onStrong,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(strings.rateSubmit),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: scheme.error)),
            ),
        ],
      ),
    );
  }
}
