import 'dart:async';

import '../client.dart';
import '../core/log.dart';
import '../models/engagement.dart';
import '../ui/engagement/in_app_message_views.dart';
import '../ui/material.dart';
import '../ui/scope.dart';
import 'store_link.dart';

/// Decides whether to handle an in-app message yourself. Return true to take it over:
/// the SDK then won't draw it, and you report events with
/// `Agent44.client.engagement.track`.
typedef InAppMessageHandler = bool Function(InAppMessage message);

/// Fetches the in-app messages for this launch, shows the most important one, and
/// reports what the viewer did.
///
/// * Runs once per launch (the server compares `previous_version` with `app_version`
///   for What's New, so a second check in the same launch adds nothing). A check that
///   didn't finish (offline, no navigator yet) runs again at the next [check] or
///   [retryIfIncomplete] (when the app comes back to the foreground).
/// * A force update is shown only with a store page to send the user to (see
///   `resolveStoreLink`); without one it's skipped, and the next message shows instead.
/// * Shows only the first message: the server orders them force update, recommended
///   update, What's New, modal, chat, banner.
/// * Keeps its own record of what was seen and clicked, as a fallback for the
///   server's per-viewer history.
/// * A message with a `triggerEvent` isn't for launch: it's held, and [onEvent] shows it
///   when the app tracks that event (once per launch each). An event tracked before the
///   launch check has its messages, or while another message is on screen, waits (the
///   last [maxPendingEvents], for up to [pendingEventAge]) and is matched once the check
///   lands or the message on screen closes, so an event early in a session isn't lost.
class InAppMessageCoordinator {
  InAppMessageCoordinator({required this.client, required this.scope, required this.navigator, this.handler, this.prepare});

  final Agent44Client client;
  final Agent44Scope Function() scope;
  final NavigatorState? Function() navigator;
  InAppMessageHandler? handler;

  /// Runs before a message is drawn, for up to [prepareTimeout]: loads the workspace's
  /// settings, so the message has its brand colour and name.
  final Future<void> Function()? prepare;
  static const prepareTimeout = Duration(seconds: 3);

  /// How long a tracked event waits for its message (the launch check, or the message on screen).
  static const pendingEventAge = Duration(minutes: 1);
  static const maxPendingEvents = 10;

  /// The clock events are timed with; tests replace it.
  DateTime Function() now = DateTime.now;

  static const _seenKey = 'in_app.seen';
  static const _clickedKey = 'in_app.clicked';

  bool _attempted = false; // a check has started this launch
  bool _checked = false; // and one finished
  bool _running = false;
  bool _showing = false;

  /// Messages waiting for their event, as the last check returned them.
  List<InAppMessage> _held = const [];

  /// Whether a check has returned the messages ([_held] is real, not just empty).
  bool _loaded = false;

  /// Events tracked before the check landed or while a message was on screen, oldest first.
  List<({String event, DateTime at})> _pending = const [];
  final _triggered = <String>{};

  /// Fetches and shows the message for this launch. Returns the message shown (or
  /// handed to [handler]), or null. Pass [force] to check again in the same launch.
  Future<InAppMessage?> check({bool force = false}) async {
    if (_showing || _running || (_checked && !force)) return null;
    _attempted = _running = true;
    try {
      return await _check();
    } finally {
      _running = false;
    }
  }

  /// Runs the launch check again if one started but didn't finish: call it when the
  /// app comes back to the foreground. A finished check isn't repeated, so "once" and
  /// "every launch" messages don't come back at every resume.
  Future<InAppMessage?> retryIfIncomplete() => _attempted && !_checked ? check() : Future.value(null);

  Future<InAppMessage?> _check() async {
    final List<InAppMessage> messages;
    try {
      messages = await client.engagement.inAppMessages();
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.inAppMessages, e, stack, 'agent44: checking in-app messages failed, retrying when the app resumes: $e');
      return null;
    }
    _held = [
      for (final m in messages)
        if (m.triggerEvent != null) m,
    ];
    _loaded = true;
    final shown = await _showFirst([
      for (final m in messages)
        if (m.triggerEvent == null) m,
    ]);
    if (shown.finished) _checked = true;
    // Events tracked while the check ran: shown now, or once the launch message closes.
    return shown.message ?? await _showPending();
  }

  /// The app tracked [name]: shows the first held message waiting for it, if nothing
  /// else is showing. Returns it (or the one handed to [handler]), or null.
  Future<InAppMessage?> onEvent(String name) async {
    final event = name.trim().toLowerCase();
    if (event.isEmpty) return null;
    if (!_loaded || _showing) {
      // No messages to match yet, or one is on screen: try again when that changes.
      final kept = [
        for (final p in _pending)
          if (p.event != event) p,
        (event: event, at: now()),
      ];
      _pending = kept.length > maxPendingEvents ? kept.sublist(kept.length - maxPendingEvents) : kept;
      return null;
    }
    return _showForEvent(event);
  }

  Future<InAppMessage?> _showForEvent(String event) async {
    final waiting = [
      for (final m in _held)
        if (m.triggerEvent!.trim().toLowerCase() == event && !_triggered.contains(m.id)) m,
    ];
    if (waiting.isEmpty) return null;
    final shown = await _showFirst(waiting);
    final message = shown.message;
    if (message != null) _triggered.add(message.id);
    return message;
  }

  /// Matches the events that waited, oldest first, and shows the first message one of them is for.
  Future<InAppMessage?> _showPending() async {
    if (!_loaded || _showing || _pending.isEmpty) return null;
    final at = now();
    final events = [
      for (final p in _pending)
        if (at.difference(p.at) <= pendingEventAge) p,
    ];
    _pending = const [];
    for (var i = 0; i < events.length; i++) {
      final message = await _showForEvent(events[i].event);
      if (message != null) {
        // The rest wait for this one to close.
        _pending = [...events.sublist(i + 1), ..._pending];
        return message;
      }
    }
    return null;
  }

  /// Shows the first of [messages] this device may show. `finished` is false when it
  /// should be tried again (no navigator yet, a store page that couldn't be looked up).
  Future<({InAppMessage? message, bool finished})> _showFirst(List<InAppMessage> messages) async {
    for (final message in await _eligible(messages)) {
      if (handler?.call(message) ?? false) {
        return (message: message, finished: true);
      }
      if (!(navigator()?.mounted ?? false)) return (message: null, finished: false); // shown at the next try
      Uri? storeLink;
      if (message.kind == InAppMessageKind.forceUpdate) {
        try {
          storeLink = await resolveStoreLink(client, message.storeUrl);
        } catch (e, stack) {
          sdkError(
            Agent44ErrorContext.inAppMessages,
            e,
            stack,
            'agent44: finding the store page for force update ${message.id} failed, retrying when the app resumes: $e',
          );
          return (message: null, finished: false);
        }
        if (storeLink == null) {
          sdkLog(
            'agent44: skipped force update ${message.id}: there is no store page to send users to. '
            'Give it a store link in agent44, or connect the app\'s store account.',
          );
          continue;
        }
      }
      final ready = prepare;
      if (ready != null) {
        try {
          await ready().timeout(prepareTimeout);
        } catch (e) {
          sdkLog('agent44: loading the settings before in-app message ${message.id} failed, showing it anyway: $e');
        }
      }
      final nav = navigator();
      if (nav == null || !nav.mounted) return (message: null, finished: false);
      if (_showing) return (message: null, finished: true); // another one got there while this prepared
      _showing = true;
      if (message.triggerEvent == null) _checked = true;
      unawaited(
        presentInAppMessage(nav, scope(), message, (event) => _record(message, event), storeLink: storeLink).whenComplete(() {
          _showing = false;
          // A force update only ends when its navigator goes away: show it again next time.
          if (message.kind == InAppMessageKind.forceUpdate) {
            _checked = false;
          } else {
            unawaited(_showPending().then((_) {}, onError: (Object _) {}));
          }
        }),
      );
      return (message: message, finished: true);
    }
    return (message: null, finished: true);
  }

  /// The messages this device may show, most important first.
  Future<List<InAppMessage>> _eligible(List<InAppMessage> messages) async {
    final seen = await client.identity.readSet(_seenKey);
    final clicked = await client.identity.readSet(_clickedKey);
    return [
      for (final m in messages)
        if (m.kind == InAppMessageKind.forceUpdate ||
            !switch (m.frequency) {
              InAppMessageFrequency.once => seen.contains(m.id),
              InAppMessageFrequency.untilClicked => clicked.contains(m.id),
              InAppMessageFrequency.everyLaunch => false,
            })
          m,
    ];
  }

  void _record(InAppMessage message, InAppMessageEvent event) {
    // agent44 counts a survey's answer as its click itself.
    if (!(message.kind == InAppMessageKind.survey && event == InAppMessageEvent.clicked)) {
      unawaited(client.engagement.track(message.id, event));
    }
    unawaited(client.identity.addToSet(_seenKey, message.id));
    if (event == InAppMessageEvent.clicked) unawaited(client.identity.addToSet(_clickedKey, message.id));
  }
}
