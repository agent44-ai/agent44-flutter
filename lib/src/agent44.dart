import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, kDebugMode, visibleForTesting;
import 'package:http/http.dart' as http_pkg;
import 'package:url_launcher/url_launcher.dart';

import 'client.dart';
import 'core/device_context.dart';
import 'core/exceptions.dart';
import 'core/links.dart';
import 'core/log.dart';
import 'core/platform.dart';
import 'core/storage.dart';
import 'engagement/in_app_message_coordinator.dart';
import 'models/conversation.dart';
import 'models/engagement.dart';
import 'models/events.dart';
import 'models/message_content.dart';
import 'models/messenger.dart';
import 'models/user.dart';
import 'theme/agent44_theme.dart';
import 'ui/engagement/changelog_screen.dart';
import 'ui/engagement/post_screen.dart';
import 'ui/help/article_screen.dart';
import 'ui/help/ask_ai_screen.dart';
import 'ui/help/help_center_screen.dart';
import 'ui/help/search_screen.dart';
import 'ui/common.dart' show KeySetupView, WebPageWidth;
import 'ui/material.dart';
import 'ui/material_fallback.dart' show MaterialFallback;
import 'ui/messenger/conversation_screen.dart';
import 'ui/messenger/messenger_screen.dart';
import 'ui/motion.dart';
import 'ui/scope.dart';
import 'ui/strings.dart';

/// Tests only: overrides whether the SDK fails loudly (debug builds) or turns itself
/// off and logs (release and profile builds) when [Agent44.configure] fails or the SDK
/// is used before it. Null follows the build mode.
@visibleForTesting
bool? debugAgent44FailLoudly;

bool get _failLoudly => debugAgent44FailLoudly ?? kDebugMode;

/// Whether [Agent44.configure] failed in a release build, leaving the SDK off. The
/// launcher hides while it is.
ValueListenable<bool> get agent44Disabled => Agent44._disabled;

/// agent44 for Flutter.
///
/// ```dart
/// final navigatorKey = GlobalKey<NavigatorState>();
///
/// await Agent44.configure(
///   publicKeyIos: 'a44_pub_…',
///   publicKeyAndroid: 'a44_pub_…',
///   navigatorKey: navigatorKey, // also pass it to MaterialApp
/// );
/// await Agent44.identify(Agent44User(userId: user.id, email: user.email));
///
/// Agent44.openChat(context);
/// Agent44.showMessenger(context);
/// Agent44.showHelpCenter(context);
/// ```
///
/// ## When configure fails
///
/// [configure] never stops an app from starting over its key: a missing or malformed key
/// (and one agent44 refuses) is reported, and the SDK's screens show "agent44 isn't set
/// up" with, in debug builds, how to get a key. In debug builds any other failure throws,
/// so you notice. In release and profile builds it's
/// logged instead (see Logs) and the SDK stays off for the launch: [isConfigured] is
/// false, and every call is safe:
///
/// * Screens ([openChat], [showMessenger], [showHelpCenter]…) don't open; [embed]
///   draws nothing; [Agent44Launcher] hides.
/// * [identify], [logout], [setAttributes], [setSegments], [trackEvent],
///   [setPushToken] and [showMessage] do nothing; [checkInAppMessages] returns null;
///   [handlePushTap] returns false for replies; [sessionId] is empty.
/// * [runWorkflow] completes with an [Agent44Exception], like when offline.
/// * [client] still throws [Agent44NotConfiguredError]: check [isConfigured] first.
///
/// The same applies to calls made before [configure] (an error in debug builds, a
/// logged no-op in release ones), except [handlePushTap], whose reply waits for it.
///
/// ## Errors
///
/// Only [identify], [setAttributes], [setSegments] and [runWorkflow] throw
/// [Agent44Exception] (agent44 can't be reached, or refused the call), so catch it
/// around them. [logout], [trackEvent], [setPushToken], [checkInAppMessages],
/// [refreshUnreadCount], the push handlers and the screens never throw for network
/// errors: failures are logged, and screens show their own error state.
///
/// Bad arguments throw [ArgumentError]: a malformed profile or an attribute that
/// can't be encoded as JSON, such as a `DateTime` ([identify], [setAttributes]), a
/// bad segment ([setSegments]), event name ([trackEvent]) or blank workflow id
/// ([runWorkflow]). A reply that isn't agent44's JSON (a captive portal's page)
/// is an [Agent44Exception] with its status, not a network error.
/// The `Future`-returning calls report every error through their future, never
/// synchronously, so an un-awaited call with a bad argument is an uncaught error.
///
/// ## Logs
///
/// What the SDK logs (failures it recovers from, skipped calls, ignored links) is
/// printed with `debugPrint` in debug and profile builds. Release builds print
/// nothing, so none of it reaches the device's log.
///
/// To see the failures in every build, pass [configure] an `onError`: it gets each
/// failure the SDK recovers from, with where it happened ([Agent44ErrorContext]), to
/// forward to Crashlytics or Sentry.
///
/// ## Links
///
/// The SDK's screens open a link from a message (the team's, the AI agent's or a
/// bot's), an attachment, a help article or an update only when it's `https://`,
/// `http://`, `mailto:` or `tel:`, or a deep link with one of the `deepLinkSchemes`
/// given to [configure]. Any other link (`intent:`, `javascript:`, `file:`, `data:`,
/// a scheme you didn't list) does nothing and is logged. Push campaign links are
/// stricter: see [handlePushTap].
abstract final class Agent44 {
  static Agent44Client? _client;
  static GlobalKey<NavigatorState>? _navigatorKey;
  static Agent44Theme _theme = const Agent44Theme();
  static Agent44Strings _strings = const Agent44Strings();
  static InAppMessageCoordinator? _inAppMessages;
  static AppLifecycleListener? _lifecycle;
  static StreamSubscription<void>? _identitySubscription;
  static String? _pushToken;
  static bool _pushEnabled = true;
  static String? _pushEnvironment;
  static Set<String> _deepLinkSchemes = const {};
  static Future<bool> Function()? _requestPushPermission;
  static final ValueNotifier<bool> _disabled = ValueNotifier<bool>(false);

  /// The last screen opened, and what it was opened for: asking for the same screen
  /// again while it's still on top (a double tap) does nothing.
  static Route<void>? _lastRoute;
  static String? _lastRequest;

  /// A reply notification tapped before the SDK could open it (no navigator yet, or
  /// [configure] still running): its conversation opens once both are ready. A later
  /// tap replaces it; [logout], signing in as someone else and a failed [configure]
  /// drop it, and so does waiting longer than [_pushTapPatience].
  static ({String conversationId, DateTime tappedAt})? _pendingPushTap;
  static bool _pushTapCheckScheduled = false;
  static const _pushTapPatience = Duration(seconds: 30);

  static const _pushTokenKey = 'push.token';
  static const _pushEnabledKey = 'push.enabled';
  static const _pushEnvironmentKey = 'push.environment';
  static const _pushRegisteredKey = 'push.registered';
  static final _hexToken = RegExp(r'^[0-9a-fA-F]+$');

  /// The number of conversations with replies the user hasn't read. Updated when the
  /// app comes to the foreground, after a push, when the messenger closes, and whenever
  /// the messenger's home loads (also when it's embedded with [embed]).
  static final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);

  /// The messenger's settings from the dashboard (name, team, brand colour, launcher
  /// position), once loaded after [configure].
  static final ValueNotifier<MessengerSettings?> settings = ValueNotifier<MessengerSettings?>(null);

  static MessengerSettings? get _settings => settings.value;

  /// What happens in the SDK: chats opening and closing, messages sent and received,
  /// pushes, answers to pickers and fields, sessions loading. A broadcast stream: listen
  /// any time, even before [configure].
  static Stream<Agent44Event> get events => _events.stream;
  static final _events = StreamController<Agent44Event>.broadcast();
  static StreamSubscription<Agent44Event>? _eventsSubscription;

  /// This device's session id (its anonymous id). It changes on [logout]. Empty when
  /// the SDK is off (see [Agent44]).
  static String get sessionId => _ready('sessionId') ? _client!.identity.anonymousId : '';

  /// The brand colour the SDK's screens use: [Agent44Theme.brandColor], else the
  /// dashboard's (once [settings] have loaded).
  static Color? get brandColor => _theme.brandColor ?? (_theme.useWorkspaceBrandColor ? parseHexColor(_settings?.brandColor) : null);

  /// The theme given to [configure].
  static Agent44Theme get theme => _theme;

  /// The strings given to [configure], or to [setStrings] since.
  static Agent44Strings get strings => _strings;

  /// Replaces the text the SDK's screens show, without configuring again: when the
  /// user changes your app's language, for example. Screens opened from now on use
  /// [strings]; one already open keeps its text until it's opened again. See the
  /// README's "Translate the screens".
  static void setStrings(Agent44Strings strings) => _strings = strings;

  /// Whether [configure] finished and the SDK is on. False before it, and after a
  /// [configure] that failed in a release build (see [Agent44]).
  static bool get isConfigured => _client != null;

  /// The headless client, for building your own screens. Throws
  /// [Agent44NotConfiguredError] when the SDK isn't on: check [isConfigured] first.
  static Agent44Client get client => _client ?? (throw Agent44NotConfiguredError());

  /// Sets the SDK up. Call once, early (before `runApp` or in your first screen).
  ///
  /// * The public SDK key comes from Settings › Apps in agent44. An app on both stores
  ///   has one key per platform: pass [publicKeyIos] and [publicKeyAndroid] (or
  ///   [publicKey] for one platform). A Flutter web build uses a Web app's key: pass it
  ///   as [publicKeyWeb]. On each platform the SDK takes that platform's key, else
  ///   [publicKey].
  /// * [navigatorKey] (the same one given to your `MaterialApp`) lets the SDK show in-app
  ///   messages at launch and open conversations from push notifications.
  /// * [showInAppMessages]: fetch and show this launch's in-app message (force update,
  ///   What's New…) right away. Turn off to call [checkInAppMessages] yourself.
  /// * [onInAppMessage]: return true to draw a message yourself instead.
  /// * [welcomeMessages]: messages from the team that open every new conversation, on
  ///   this device only (a greeting, a picker asking what it's about…).
  /// * [deepLinkSchemes]: your app's own URL schemes (`myapp` for `myapp://…`), which
  ///   a push campaign's link and links in messages and help content may use. Without
  ///   them, campaign links open only when they're `https://` (see [handlePushTap]),
  ///   and other links only when they're `https://`, `http://`, `mailto:` or `tel:`
  ///   (see Links in [Agent44]).
  /// * [requestPushPermission]: asks the system for notification permission and returns
  ///   whether it was granted (with `firebase_messaging`, call `requestPermission()`,
  ///   then pass the token to [setPushToken]). With it, an in-app message from the
  ///   dashboard can carry a "Turn on notifications" button; without it, agent44 never
  ///   sends this app such a message.
  /// * [onError]: called for each failure the SDK recovers from and otherwise only
  ///   logs (see "Reporting SDK errors" in the README): the error, its stack trace when
  ///   there is one, and an [Agent44ErrorContext] naming where it happened. It's called
  ///   in release builds too, never for expected states (a workspace without a help
  ///   center, a cancelled picker, a link the SDK refuses), and never with message
  ///   contents, push tokens or signatures. Network errors are reported too: skip them
  ///   with `error is Agent44Exception && error.isNetworkError`. Whatever it throws is
  ///   logged and dropped.
  /// * [onTokenExpired]: for a workspace that proves users with a sign-in provider
  ///   ([Agent44User.token]), returns a fresh token when agent44 says the stored one has
  ///   expired (Firebase: `FirebaseAuth.instance.currentUser?.getIdToken(true)`), or null
  ///   when there's none. The refused request is then sent again, once. Concurrent
  ///   refusals share one call.
  /// * [device]: overrides what the SDK reads about the device and app (tests, or a
  ///   custom app version).
  ///
  /// The key is checked loosely (it must start with `a44_pub_`; agent44 decides
  /// whether it's valid). A missing, empty, secret or malformed key, a malformed
  /// scheme in [deepLinkSchemes], or a failure reading the device's storage, throws in
  /// debug builds ([ArgumentError] for the key and schemes). In release builds it's
  /// logged and the SDK stays off for this launch instead, so the app always starts
  /// (see [Agent44]). Never waits on the network.
  static Future<void> configure({
    String? publicKey,
    String? publicKeyIos,
    String? publicKeyAndroid,
    String? publicKeyWeb,
    GlobalKey<NavigatorState>? navigatorKey,
    Agent44Theme theme = const Agent44Theme(),
    Agent44Strings strings = const Agent44Strings(),
    bool showInAppMessages = true,
    InAppMessageHandler? onInAppMessage,
    List<MessageContent> welcomeMessages = const [],
    List<String> deepLinkSchemes = const [],
    Future<bool> Function()? requestPushPermission,
    Agent44ErrorHandler? onError,
    Future<String?> Function()? onTokenExpired,
    Uri? apiBaseUrl,
    Agent44Storage? storage,
    http_pkg.Client? httpClient,
    DeviceContext? device,
  }) async {
    // First, so a configure that fails is reported too.
    setSdkErrorHandler(onError);
    try {
      // Set before anything is awaited: a campaign tapped while configure runs uses them.
      _deepLinkSchemes = parseDeepLinkSchemes(deepLinkSchemes);
      _requestPushPermission = requestPushPermission;
      // So a key problem is shown in the app's own words (KeySetupView).
      _strings = strings;
      final platform = runtimePlatform();
      final key =
          _pick(switch (platform) {
            'ios' => publicKeyIos,
            'android' => publicKeyAndroid,
            'web' => publicKeyWeb,
            _ => null,
          }) ??
          _pick(publicKey);
      final problem = key == null ? noKeyProblem(platform) : publicKeyProblem(key);
      if (problem != null) {
        // Not thrown even in debug builds: the app starts, and the SDK's screens show
        // the problem and how to get a key (KeySetupView).
        _keyProblem.value = problem;
        throw _KeyProblem(problem);
      }
      _keyProblem.value = null;
      await _configure(
        key: key!,
        navigatorKey: navigatorKey,
        theme: theme,
        strings: strings,
        showInAppMessages: showInAppMessages,
        onInAppMessage: onInAppMessage,
        welcomeMessages: welcomeMessages,
        onTokenExpired: onTokenExpired,
        apiBaseUrl: apiBaseUrl,
        storage: storage,
        httpClient: httpClient,
        device: device,
      );
    } catch (e, stack) {
      if (_failLoudly && e is! _KeyProblem) rethrow;
      sdkError(Agent44ErrorContext.configure, e, stack, 'agent44: configure failed, so the SDK is off for this launch: $e');
      try {
        await _teardown();
      } catch (_) {}
      _navigatorKey = null;
      _pushToken = null;
      _pendingPushTap = null;
      _disabled.value = true;
    }
  }

  /// A key, or null when it's missing or blank (a `--dart-define` that wasn't set).
  static String? _pick(String? key) {
    final trimmed = key?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static Future<void> _configure({
    required String key,
    required GlobalKey<NavigatorState>? navigatorKey,
    required Agent44Theme theme,
    required Agent44Strings strings,
    required bool showInAppMessages,
    required InAppMessageHandler? onInAppMessage,
    required List<MessageContent> welcomeMessages,
    required Future<String?> Function()? onTokenExpired,
    required Uri? apiBaseUrl,
    required Agent44Storage? storage,
    required http_pkg.Client? httpClient,
    required DeviceContext? device,
  }) async {
    await _teardown();
    _disabled.value = false;
    _theme = theme;
    _strings = strings;
    _navigatorKey = navigatorKey;
    final client = await Agent44Client.create(
      publicKey: key,
      apiBaseUrl: apiBaseUrl,
      storage: storage,
      httpClient: httpClient,
      device: device,
    );
    client.onTokenExpired = onTokenExpired;
    _client = client;
    _eventsSubscription = client.events.listen(_events.add);
    // What the SDK's own screens can show: agent44 sends nothing that needs more.
    client.engagement.capabilities = {
      'survey',
      'triggers',
      'open_chat',
      if (_deepLinkSchemes.isNotEmpty) 'deep_link',
      if (_requestPushPermission != null && !client.device.isWeb) 'push_prompt',
    };
    // The chat draws the AI agent's confirm cards.
    client.conversations.capabilities = {'confirm_card'};
    client.engagement.pushGranted = () => _pushToken != null && _pushEnabled;
    if (welcomeMessages.isNotEmpty) client.setWelcomeMessages(welcomeMessages);
    _inAppMessages = InAppMessageCoordinator(
      client: client,
      scope: () => _scope(const SizedBox.shrink()),
      navigator: () => _navigatorKey?.currentState,
      handler: onInAppMessage,
      // The message takes the dashboard's brand colour and the workspace's name.
      prepare: () => _settings != null ? Future.value() : _loadSettings(),
    );
    _identitySubscription = client.identityChanges.listen((_) => refreshUnreadCount());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(refreshUnreadCount());
        // A launch check that didn't finish (offline) runs again; a finished one doesn't.
        unawaited(_inAppMessages?.retryIfIncomplete());
        // Messages that couldn't be sent for want of a connection go out again.
        client.outbox.retryFailed();
      },
    );
    _pushToken = await client.identity.read(_pushTokenKey);
    _pushEnabled = await client.identity.read(_pushEnabledKey) != 'false';
    _pushEnvironment = await client.identity.read(_pushEnvironmentKey);

    // Launch work runs in the background: configure() never waits on the network.
    // The push token is registered again at every launch, as the push API asks.
    unawaited(
      client
          .ping()
          .catchError((Object e, StackTrace stack) {
            _checkKeyRefused(e);
            sdkError(Agent44ErrorContext.ping, e, stack, 'agent44: launch ping failed: $e');
          })
          .then((_) => _syncPushToken(force: true)),
    );
    // Messages the last run left unsent (the app was closed or offline) are sent now, if
    // agent44 says a repeat is safe: loading its settings tells the outbox, which then sends.
    if (!client.outbox.isEmpty) unawaited(client.conversations.settings().then((_) {}, onError: (Object _) {}));
    unawaited(_loadSettings());
    unawaited(refreshUnreadCount());
    if (showInAppMessages) {
      WidgetsBinding.instance.addPostFrameCallback((_) => checkInAppMessages());
    }
    // A reply tapped while configure ran opens now that the SDK is on (after the next
    // frame, when the navigator may be up).
    if (_pendingPushTap != null) {
      _schedulePushTapCheck();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  /// Signs the user in with your app's own user id and their profile: email, name,
  /// phone, avatar, company, and custom attributes (merged into what's stored).
  ///
  /// Anything they did anonymously on this device moves to them. Pass
  /// [Agent44User.signature] (new workspaces enforce identity verification): while the
  /// workspace's Enforce is off, the id is trusted as sent, so anyone with your public key
  /// and a user's id could read that user's conversations. Throws
  /// [ArgumentError] for a malformed profile, or an attribute that can't be encoded as
  /// JSON (a `DateTime`: send `toIso8601String()`), and nothing is sent.
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses the sign-in
  /// (offline, for example, or a 401 when the workspace enforces identity verification
  /// and the signature is missing or wrong, or it has no secret yet). The previous identity then stays in place, on
  /// the device too, so catch it and call [identify] again later (at the next launch, say).
  ///
  /// Does nothing when the SDK is off (see [Agent44]).
  static Future<void> identify(Agent44User user) async {
    if (!_ready('identify')) return;
    final previousUser = client.identity.userId;
    await client.identify(user);
    // A reply tapped for the previous user doesn't open for the next one.
    final currentUser = client.identity.userId;
    if (previousUser != null && currentUser != previousUser) _pendingPushTap = null;
    await _syncPushToken(force: true);
  }

  /// Replaces the signed-in user's sign-in token ([Agent44User.token]). Call it whenever
  /// your sign-in provider refreshes the token (Firebase `idTokenChanges()`, Supabase
  /// `onAuthStateChange`), so requests rarely meet an expired one. Does nothing while
  /// nobody is signed in, or when the SDK is off.
  static Future<void> updateUserToken(String? token) async {
    if (!_ready('updateUserToken')) return;
    await client.updateUserToken(token);
  }

  /// Sets custom attributes on the current user. A null value removes the attribute.
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses them (offline,
  /// for example); nothing is retried, so call it again later. A value that can't be
  /// encoded as JSON (a `DateTime`: send `toIso8601String()`) throws [ArgumentError]
  /// instead, and nothing is sent: retrying won't help. Does nothing when the SDK is
  /// off.
  static Future<void> setAttributes(Map<String, Object?> attributes) async {
    if (_ready('setAttributes')) await client.setAttributes(attributes);
  }

  /// Tags the user with segments (`vip`, `beta`…), shown in agent44 as SDK segments:
  /// your team can filter users by them, and a saved filter that uses them can be a
  /// push campaign's audience. Added to the user's segments, or with [overwrite]
  /// replacing them. A user can have at most 50.
  ///
  /// Throws [ArgumentError] for a segment that isn't 1–64 lowercase letters, digits,
  /// `-` or `_` starting with a letter or digit (after trimming and lowercasing), and
  /// [Agent44Exception] when agent44 can't be reached or refuses them (a 422 past 50
  /// segments). Does nothing when the SDK is off.
  static Future<void> setSegments(List<String> segments, {bool overwrite = false}) async {
    if (_ready('setSegments')) await client.users.setSegments(segments, overwrite: overwrite);
  }

  /// Adds an event to the user's timeline ("Checkout failed", "Upgraded to Pro"), with
  /// optional [data] and a [color]. Your team sees it in the inbox's contact panel and
  /// on the user's profile. agent44 keeps each user's newest 500 events and takes up to
  /// 60 a minute per user.
  ///
  /// Best effort: never throws for network or server errors, which are logged, and
  /// neither does [data] that can't be encoded as JSON (logged as an [ArgumentError],
  /// and the event isn't sent). An invalid [name] does throw: the
  /// returned future fails with an [ArgumentError], so calling it without `await`
  /// leaves an uncaught error. After trimming, a name must be 1–100 characters, all
  /// ASCII letters, digits, spaces, `_`, `.`, `:` or `-`, starting with a letter or
  /// digit (so not empty, and no accents, emoji or `!`). Does nothing when the SDK is
  /// off.
  static Future<void> trackEvent(
    String name, {
    Map<String, Object?> data = const {},
    Agent44EventColor color = Agent44EventColor.blue,
  }) async {
    if (!_ready('trackEvent')) return;
    final sending = client.users.trackEvent(name, data: data, color: color);
    // An in-app message waiting for this event shows now, without waiting on the network.
    unawaited(_inAppMessages?.onEvent(name).then((_) {}, onError: (Object _) {}));
    await sending;
  }

  /// Shows [content] in the chat as a message from the team, on this device only: it's
  /// never sent to agent44. A picker's choice or a field's answer is sent as the user's
  /// reply, and reported on [events]. It appears in new and open conversations, live if
  /// one is on screen. Does nothing when the SDK is off.
  static void showMessage(MessageContent content) {
    if (_ready('showMessage')) client.showMessage(content);
  }

  /// Starts a workflow built in agent44 (AI agent › Workflows) whose trigger is
  /// "started by your app", by its id ([slug], set there), in the user's open
  /// conversation or a new one, and opens the chat on it (with the `navigatorKey` from
  /// [configure], or [context]). Returns the conversation.
  ///
  /// Throws [ArgumentError] for a blank [slug]. Throws [Agent44Exception] when agent44
  /// can't be reached or refuses (404 for an unknown or turned-off workflow, or one
  /// the workspace's plan doesn't run; 409 when the conversation is already in a
  /// workflow), and in release builds when the SDK is off (see [Agent44]).
  static Future<ConversationThread> runWorkflow(String slug, {BuildContext? context, bool open = true}) async {
    if (!_ready('runWorkflow')) throw const Agent44Exception('agent44 isn\'t configured');
    final thread = await client.runWorkflow(slug);
    if (open && !ConversationScreen.isOpen(thread.conversation.id)) {
      final target = context ?? _navigatorKey?.currentContext;
      if (target != null && target.mounted) unawaited(showConversation(target, thread.conversation.id));
    }
    return thread;
  }

  /// Signs the user out of agent44 (call it when they sign out of your app). Push
  /// notifications for them stop on this device.
  ///
  /// Never throws for network errors, so it's safe to await in a sign-out flow while
  /// offline: the user is signed out on the device and [unreadCount] goes to 0 either
  /// way. What needs agent44 (removing the push token, moving it to the new anonymous
  /// user) is best effort, and the token is registered again at the next launch.
  /// When the SDK is off, it only clears [unreadCount].
  static Future<void> logout() async {
    // A reply tapped for this user doesn't open once they've signed out.
    _pendingPushTap = null;
    if (!_ready('logout')) {
      unreadCount.value = 0;
      return;
    }
    final token = _pushToken;
    if (token != null) {
      try {
        await client.devices.unregister(token);
      } catch (e, stack) {
        sdkError(Agent44ErrorContext.pushToken, _withoutCause(e), stack, 'agent44: unregistering the push token failed: $e');
      }
    }
    await client.identity.write(_pushRegisteredKey, null);
    await client.logout();
    unreadCount.value = 0;
    await _syncPushToken(force: true);
  }

  // ---- Screens ------------------------------------------------------------------------

  // Every screen opens at once, without waiting on the network (the screen shows its
  // own loading state), and the call returns when it's closed. Asking for the same
  // screen again while it's on top (a double tap) does nothing, and when the SDK is
  // off nothing opens. They never throw for network errors: the screen shows them.

  /// The chat: straight into the user's latest open conversation, or a new one, with
  /// the team in the header. [message] prefills the message box.
  ///
  /// The chat opens right away and finds the conversation itself
  /// ([ConversationScreen.resumeLatest]); offline, it starts a new one.
  static Future<void> openChat(BuildContext context, {String? message}) =>
      _push(context, 'chat', ConversationScreen(resumeLatest: true, initialMessage: message));

  /// The messenger: home, conversations, help and news.
  static Future<void> showMessenger(BuildContext context) => _push(context, 'messenger', const MessengerScreen());

  /// A new conversation, optionally with a prefilled message.
  static Future<void> showNewConversation(BuildContext context, {String? message}) =>
      _push(context, 'new-conversation', ConversationScreen(initialMessage: message));

  static Future<void> showConversation(BuildContext context, String conversationId) =>
      _push(context, 'conversation:$conversationId', ConversationScreen(conversationId: conversationId));

  static Future<void> showConversations(BuildContext context) => _push(context, 'conversations', const ConversationListScreen());

  /// The help center. [tabId] opens one of its tabs.
  static Future<void> showHelpCenter(BuildContext context, {String? tabId}) =>
      _push(context, 'help:$tabId', HelpCenterScreen(tabId: tabId));

  /// One help article by its public id (the id in its URL).
  static Future<void> showArticle(BuildContext context, String articleId) =>
      _push(context, 'article:$articleId', ArticleScreen(articleId: articleId));

  static Future<void> showHelpSearch(BuildContext context, {String query = ''}) =>
      _push(context, 'help-search', HelpSearchScreen(initialQuery: query));

  static Future<void> showAskAi(BuildContext context, {String? question}) =>
      _push(context, 'ask-ai', AskAiScreen(initialQuestion: question));

  /// The changelog: every update for this app version and platform.
  static Future<void> showChangelog(BuildContext context) => _push(context, 'changelog', const ChangelogScreen());

  static Future<void> showPost(BuildContext context, String postId) => _push(context, 'post:$postId', PostScreen(postId: postId));

  /// An SDK screen inside the app's own layout (a tab, for example): wrap it with this.
  /// It gets the SDK's own theme, like the screens the SDK opens.
  ///
  /// ```dart
  /// Agent44.embed(const HelpCenterScreen())
  /// ```
  ///
  /// Draws nothing when the SDK is off (see [Agent44]).
  static Widget embed(Widget screen) {
    final keyProblem = _keyProblem.value;
    if (keyProblem != null) return KeySetupView(problem: keyProblem, strings: _strings);
    return _ready('embed') ? _scope(const SizedBox.shrink()).wrap(screen) : const SizedBox.shrink();
  }

  // ---- In-app messages ----------------------------------------------------------------

  /// Fetches this launch's in-app message and shows it. Runs once per launch unless
  /// [force]; a check that didn't finish (offline) runs again here and when the app
  /// comes back to the foreground. Returns the message shown, or null (always when
  /// the SDK is off).
  ///
  /// Never throws for network errors: a failed check is logged and returns null.
  /// Errors thrown by your `onInAppMessage` handler aren't caught.
  static Future<InAppMessage?> checkInAppMessages({bool force = false}) => _inAppMessages?.check(force: force) ?? Future.value(null);

  // ---- Unread -------------------------------------------------------------------------

  /// Reloads [unreadCount]. Never throws: offline, the last count stays (and the
  /// failure goes to `onError`).
  static Future<void> refreshUnreadCount() async {
    final client = _client;
    if (client == null) return;
    try {
      final conversations = await client.conversations.list();
      unreadCount.value = conversations.where((c) => c.unread).length;
    } catch (e, stack) {
      // Keep the last count when offline.
      sdkError(Agent44ErrorContext.unreadCount, e, stack, 'agent44: refreshing the unread count failed: $e');
    }
  }

  // ---- Push notifications -------------------------------------------------------------

  /// Hands the SDK this device's push token, so replies from the team and AI agent
  /// (and push campaigns) reach the user. Call it at start-up and whenever the token
  /// changes.
  ///
  /// * **iOS:** the raw APNs device token, as hex (with `firebase_messaging`:
  ///   `FirebaseMessaging.instance.getAPNSToken()`). Not the FCM token: agent44 sends to
  ///   iOS through APNs with the key in Settings › Apps.
  /// * **Android:** the FCM registration token (`FirebaseMessaging.instance.getToken()`).
  ///
  /// [sandbox] is iOS only: true for builds signed for development (run from Xcode),
  /// where Apple only accepts sandbox pushes. It defaults to debug builds. Pass
  /// [enabled] false when the user has turned notifications off for the app.
  ///
  /// Never throws for network errors: registering the token is best effort (failures
  /// are logged) and runs again at the next call, [identify] and launch. Does nothing
  /// when the SDK is off (see [Agent44]), and on the web, where agent44 sends no push.
  static Future<void> setPushToken(String token, {bool? sandbox, bool enabled = true}) async {
    if (!_ready('setPushToken')) return;
    if (client.device.isWeb) {
      // agent44 sends no web push: a web app's key can't register devices.
      sdkLog('agent44: setPushToken does nothing on the web, where agent44 sends no push notifications');
      return;
    }
    final ios = client.device.isIOS;
    final cleaned = ios && _hexToken.hasMatch(token.trim()) ? token.trim().toLowerCase() : token.trim();
    final environment = ios ? ((sandbox ?? kDebugMode) ? 'sandbox' : 'production') : null;
    if (cleaned != _pushToken) {
      _pushToken = cleaned;
      await client.identity.write(_pushTokenKey, cleaned);
    }
    _pushEnabled = enabled;
    _pushEnvironment = environment;
    await client.identity.write(_pushEnabledKey, enabled ? 'true' : 'false');
    await client.identity.write(_pushEnvironmentKey, environment);
    await _syncPushToken();
  }

  /// Whether a notification came from agent44 (its data has `a44_type`). Pass the
  /// notification's data: `RemoteMessage.data` with `firebase_messaging`.
  static bool isAgent44Push(Map<String, dynamic> data) => _pushType(data) != null;

  /// A campaign's image (`a44_image`), when it has one: an `https://` address with a
  /// host, else null. For your own notifications or an iOS notification service
  /// extension; Android shows the image by itself when Firebase shows the notification.
  static Uri? pushImageUrl(Map<String, dynamic> data) {
    final text = data['a44_image'];
    if (text is! String) return null;
    final url = Uri.tryParse(text.trim());
    if (url == null || url.scheme.toLowerCase() != 'https' || url.host.isEmpty) return null;
    return url;
  }

  static String? _pushType(Map<String, dynamic> data) => switch (data['a44_type']) {
    'reply' => 'reply',
    'campaign' => 'campaign',
    _ => null,
  };

  /// Call when the user taps a notification.
  ///
  /// * A **reply** opens its conversation (needs the `navigatorKey` from [configure]).
  ///   Safe to call at launch, before `runApp` or before [configure] has finished (the
  ///   app was opened by the tap): the conversation then opens as soon as the navigator
  ///   is up and the SDK is on, within 30 seconds. A later tap replaces one still
  ///   waiting, and [logout] or signing in as another user drops it.
  /// * A **campaign** counts as opened and opens its link, if it has one: an `https://`
  ///   link, or a deep link with one of the `deepLinkSchemes` given to [configure].
  ///   Any other link (`http:`, `tel:`, `intent:`, a scheme you didn't list) is
  ///   ignored and logged (see [Agent44]). Pass [onOpenUrl] to handle the link
  ///   yourself (for example with your router); otherwise it's opened with the system.
  ///   [onOpenUrl] only gets the links the SDK would open, never ignored ones.
  ///
  /// Returns true when the SDK handles [data]: a reply opened or waiting to open, or a
  /// campaign. Returns false when [data] isn't from agent44, and for a reply without a
  /// conversation id, while the SDK is off (see [Agent44]) or when [configure] was
  /// given no `navigatorKey`.
  ///
  /// Never throws: a link that can't be opened is logged, and counting the campaign as
  /// opened is best effort. Errors thrown by [onOpenUrl] aren't caught.
  static bool handlePushTap(Map<String, dynamic> data, {void Function(Uri url)? onOpenUrl}) {
    switch (_pushType(data)) {
      case 'reply':
        final id = data['a44_conversation_id'];
        // Off, or on without a navigatorKey: there's nothing to open it with.
        if (id is! String || id.isEmpty || _disabled.value || (_client != null && _navigatorKey == null)) return false;
        _pendingPushTap = (conversationId: id, tappedAt: DateTime.now());
        _openPendingPushTap();
        return true;
      case 'campaign':
        final messageId = data['a44_message_id'];
        if (messageId is String && messageId.isNotEmpty && _client != null) {
          unawaited(_client!.engagement.track(messageId, InAppMessageEvent.clicked));
        }
        final link = data['a44_url'];
        final url = link is String ? Uri.tryParse(link) : null;
        if (url != null && url.hasScheme && !isAllowedCampaignLink(url, _deepLinkSchemes)) {
          sdkLog(
            'agent44: ignored the campaign link $url: only https:// links and the deepLinkSchemes given to configure '
            '(${_deepLinkSchemes.isEmpty ? 'none' : _deepLinkSchemes.join(', ')}) are opened.',
          );
        } else if (url != null && url.hasScheme) {
          if (onOpenUrl != null) {
            onOpenUrl(url);
          } else {
            unawaited(
              launchUrl(
                url,
                mode: url.isScheme('https') ? LaunchMode.externalApplication : LaunchMode.platformDefault,
              ).then((_) {}, onError: (Object e) => sdkLog('agent44: opening $url failed: $e')),
            );
          }
        }
        return true;
      default:
        return false;
    }
  }

  /// Call when a notification arrives while the app is open. Refreshes the unread count
  /// and, for a reply, its conversation. Returns whether to show the notification:
  /// false for anything not from agent44, and for a reply whose conversation is
  /// already on screen (the message appears in the thread). Never throws.
  static bool handleForegroundPush(Map<String, dynamic> data) {
    final type = _pushType(data);
    if (type == null) return false;
    _client?.emit(PushReceived(data));
    if (type == 'campaign') return true;
    unawaited(refreshUnreadCount());
    final id = data['a44_conversation_id'];
    if (id is String && id.isNotEmpty) {
      _client?.notifyConversationActivity(id);
      return !ConversationScreen.isOpen(id);
    }
    return true;
  }

  // ---- Internals ----------------------------------------------------------------------

  /// What's wrong with the public SDK key given to the last [configure], or null.
  static final _keyProblem = ValueNotifier<String?>(null);

  /// Marks the key refused when agent44 says so: the screens then show [KeySetupView].
  static void _checkKeyRefused(Object error) {
    if (error is Agent44Exception && error.isInvalidKey) {
      _keyProblem.value = 'agent44 refused the public SDK key: ${error.message}. Check it was copied whole, and is for this workspace.';
    }
  }

  /// Whether the SDK is on. When it isn't, [what] throws in debug builds (using the
  /// SDK before [configure] is a bug) and is logged and skipped in release ones.
  static bool _ready(String what) {
    if (_client != null) return true;
    if (_failLoudly) throw Agent44NotConfiguredError();
    sdkLog(
      'agent44: $what skipped: the SDK is off '
      '(${_disabled.value ? 'configure failed at launch' : 'configure has not been called'}).',
    );
    return false;
  }

  /// Opens the conversation of a reply tapped earlier ([_pendingPushTap]) when the SDK
  /// is on and the navigator is up; until then, checks again after each frame.
  static void _openPendingPushTap() {
    final pending = _pendingPushTap;
    if (pending == null) return;
    if (_disabled.value || (_client != null && _navigatorKey == null)) {
      _pendingPushTap = null;
      return;
    }
    if (DateTime.now().difference(pending.tappedAt) > _pushTapPatience) {
      sdkLog('agent44: a tapped reply wasn\'t opened: configure or the navigatorKey\'s navigator wasn\'t ready within 30 seconds.');
      _pendingPushTap = null;
      return;
    }
    final context = _navigatorKey?.currentContext;
    if (_client == null || context == null || !context.mounted) {
      _schedulePushTapCheck();
      return;
    }
    _pendingPushTap = null;
    unawaited(showConversation(context, pending.conversationId));
  }

  /// Checks [_pendingPushTap] after the next frame (runApp's first frame, before the
  /// app has started). Doesn't ask for frames itself: the navigator appearing draws one.
  static void _schedulePushTapCheck() {
    if (_pushTapCheckScheduled) return;
    _pushTapCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pushTapCheckScheduled = false;
      _openPendingPushTap();
    });
  }

  static Future<void> _syncPushToken({bool force = false}) async {
    final client = _client;
    final token = _pushToken;
    if (client == null || token == null) return;
    final registeredFor = '${client.identity.userId ?? client.identity.anonymousId}:$token:$_pushEnabled:$_pushEnvironment';
    if (!force && await client.identity.read(_pushRegisteredKey) == registeredFor) return;
    try {
      await client.devices.register(token, environment: _pushEnvironment, enabled: _pushEnabled);
      await client.identity.write(_pushRegisteredKey, registeredFor);
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.pushToken, _withoutCause(e), stack, 'agent44: registering the push token failed: $e');
    }
  }

  /// [error] without its cause, for push token failures: a network error's cause can
  /// name the request's URL, which holds the token when removing it.
  static Object _withoutCause(Object error) =>
      error is Agent44Exception && error.cause != null ? Agent44Exception(error.message, statusCode: error.statusCode) : error;

  static Future<void>? _loadingSettings;

  /// Loads [settings]. Calls while a load is under way share it.
  static Future<void> _loadSettings() => _loadingSettings ??= () async {
    try {
      settings.value = await client.conversations.settings();
    } catch (e, stack) {
      _checkKeyRefused(e);
      // The screens load them again when they open.
      sdkError(Agent44ErrorContext.settings, e, stack, 'agent44: loading the messenger\'s settings failed: $e');
    } finally {
      _loadingSettings = null;
    }
  }();

  static Agent44Scope _scope(Widget child, {Agent44Client? client}) => Agent44Scope(
    client: client ?? Agent44.client,
    theme: _theme,
    strings: _strings,
    workspaceBrandColor: _settings?.brandColor,
    settings: _settings,
    // "Talk to the team" under an article, an article's "Contact us" link, Ask AI's
    // contact button and a force update's "Contact support" go straight to the chat.
    onContactTeam: (context) => openChat(context),
    onOpenConversation: (context, id) => showConversation(context, id),
    deepLinkSchemes: _deepLinkSchemes,
    requestPushPermission: _requestPushPermission,
    child: child,
  );

  /// Opens [screen] at once, under the SDK's scope, and returns when it's closed.
  /// [request] names what was asked for: the same request while its screen is still
  /// on top (a double tap, or a second call before the first screen is up) does nothing.
  static Future<void> _push(BuildContext context, String request, Widget screen) async {
    final keyProblem = _keyProblem.value;
    if (keyProblem != null) {
      sdkLog('agent44: showing the key problem in place of a screen: $keyProblem');
      if (context.mounted) await Navigator.of(context).push(_SlideUpRoute(_KeySetupScreen(problem: keyProblem)));
      return;
    }
    if (!_ready('Opening a screen') || !context.mounted) return;
    if (_lastRequest == request && (_lastRoute?.isCurrent ?? false)) return;
    final client = _client!;
    if (_settings == null) unawaited(_loadSettings());
    // The screen's scope follows the settings: they may still be loading.
    final route = _SlideUpRoute(
      ValueListenableBuilder<String?>(
        valueListenable: _keyProblem,
        // agent44 refusing the key while the screen is up turns it into the key screen.
        builder: (_, problem, _) => problem != null
            ? _KeySetupScreen(problem: problem)
            : ValueListenableBuilder<MessengerSettings?>(
                valueListenable: settings,
                builder: (_, _, _) => _scope(const SizedBox.shrink(), client: client).wrap(WebPageWidth(child: screen)),
              ),
      ),
    );
    final closed = Navigator.of(context).push(route);
    _lastRoute = route;
    _lastRequest = request;
    await closed;
    if (_lastRoute == route) _lastRoute = _lastRequest = null;
    unawaited(refreshUnreadCount());
  }

  static Future<void> _teardown() async {
    _lastRoute = _lastRequest = null;
    await _identitySubscription?.cancel();
    _identitySubscription = null;
    await _eventsSubscription?.cancel();
    _eventsSubscription = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _client?.close();
    _client = null;
    settings.value = null;
    _loadingSettings = null;
    _inAppMessages = null;
  }
}

/// How the SDK's screens come up over the app: the screen slides up from the bottom
/// edge as it opens and back down as it closes, so it's already moving while its
/// content loads instead of appearing half drawn. Like the web messenger's panel
/// (agent44-nextjs, `slide()` in the messenger.js loader). In place, without a slide,
/// when the platform asks for reduced motion (`MediaQuery.disableAnimations`).
class _SlideUpRoute extends PageRouteBuilder<void> {
  _SlideUpRoute(Widget page)
    : super(
        transitionDuration: Agent44Motion.long,
        reverseTransitionDuration: Agent44Motion.exit,
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (context, animation, _, child) {
          // Under reduced motion it fades instead (docs/sdk/motion.md, M1).
          if (Agent44Motion.reduced(context)) return FadeTransition(opacity: animation, child: child);
          final curved = CurvedAnimation(parent: animation, curve: Agent44Motion.enter, reverseCurve: Agent44Motion.leave);
          return SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(curved),
            child: child,
          );
        },
      );
}

/// [Agent44.configure]'s key was missing or malformed: logged, and shown on the SDK's
/// screens, but never thrown to the app.
class _KeyProblem extends ArgumentError {
  _KeyProblem(String super.message);
}

/// [KeySetupView] as a screen of its own, with a close button.
class _KeySetupScreen extends StatelessWidget {
  const _KeySetupScreen({required this.problem});
  final String problem;

  @override
  Widget build(BuildContext context) => MaterialFallback(
    child: Scaffold(
      appBar: AppBar(leading: const CloseButton()),
      body: KeySetupView(problem: problem, strings: Agent44._strings),
    ),
  );
}
