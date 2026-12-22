import 'dart:async';

import 'package:http/http.dart' as http_pkg;

import 'api/conversations_api.dart';
import 'api/devices_api.dart';
import 'api/engagement_api.dart';
import 'api/help_api.dart';
import 'api/users_api.dart';
import 'core/device_context.dart';
import 'core/exceptions.dart';
import 'core/http.dart';
import 'core/identity.dart';
import 'core/log.dart';
import 'core/storage.dart';
import 'messenger/outbox.dart';
import 'models/conversation.dart';
import 'models/events.dart';
import 'models/message_content.dart';
import 'models/user.dart';

/// The headless agent44 client: every API, no UI.
///
/// [Agent44.configure] makes one for you (`Agent44.client`). Create your own only to
/// build every screen yourself, or in tests.
class Agent44Client {
  Agent44Client._(this.http, this.identity, this._device, {bool plainIdentityStorage = false})
    : _plainIdentityStorage = plainIdentityStorage {
    // What agent44 says about itself decides whether unsent messages may be retried unasked.
    conversations = ConversationsApi(http, onSettings: (settings) => outbox.serverDedupes = settings.idempotentSends);
    outbox = MessageOutbox(
      api: conversations,
      read: identity.read,
      write: identity.write,
      onSent: (sent) {
        final message = sent.message;
        if (message != null) emit(MessageSent(conversationId: sent.thread, message: message));
      },
    );
    help = HelpApi(http, () => device, identity);
    engagement = EngagementApi(http, () => device, identity);
    devices = DevicesApi(http, () => device);
    users = UsersApi(http);
    http.onTokenExpired = _refreshToken;
  }

  /// Production API host.
  static final defaultApiBaseUrl = Uri.parse('https://api.agent44.ai');

  // Loose on purpose: the server decides which keys are valid, so a change to the key
  // format must never lock out apps already in the stores. This only catches mistakes.
  static final _keyFormat = RegExp(r'^a44_pub_[A-Za-z0-9_-]{16,256}$');

  /// Loads the identity and device, then returns a ready client.
  ///
  /// [publicKey] is the app's public SDK key from Settings › Apps (`a44_pub_…`).
  /// Throws [ArgumentError] when it can't be one (empty, a secret key, a stray
  /// character). Never uses the network; errors reading or writing [storage] are
  /// thrown as they are.
  static Future<Agent44Client> create({
    required String publicKey,
    Uri? apiBaseUrl,
    Agent44Storage? storage,
    http_pkg.Client? httpClient,
    DeviceContext? device,
  }) async {
    final problem = publicKeyProblem(publicKey);
    if (problem != null) throw ArgumentError(problem);
    final store = storage ?? SharedPreferencesStorage();
    final identity = IdentityStore(store);
    await identity.load();
    final resolvedDevice = device ?? await DeviceContext.load();
    await identity.recordLaunch(resolvedDevice.appVersion);
    final client = Agent44Http(
      baseUri: apiBaseUrl ?? defaultApiBaseUrl,
      publicKey: publicKey,
      identityHeaders: identity.headers,
      platform: resolvedDevice.platform,
      client: httpClient,
    );
    final created = Agent44Client._(client, identity, resolvedDevice, plainIdentityStorage: store is SharedPreferencesStorage);
    // Messages a previous run left unsent, read from the device; nothing is sent here.
    await created.outbox.restore();
    return created;
  }

  final Agent44Http http;
  final IdentityStore identity;

  /// Whether the signed-in user is kept in plain SharedPreferences (the default storage), so
  /// [identify] can warn once when it's given a signature.
  final bool _plainIdentityStorage;
  bool _warnedPlainSignature = false;
  DeviceContext _device;
  DeviceContext get device => _device;

  late final ConversationsApi conversations;

  /// The user's messages that agent44 doesn't have yet. The chat puts a message here the
  /// moment Send is pressed, shows it at once and sends it in the background; unsent
  /// messages are kept on the device and tried again ([MessageOutbox.retryFailed]) when
  /// the app starts, comes back to the foreground or reaches agent44 again, once agent44
  /// has said a repeat can't send a message twice ([MessengerSettings.idempotentSends]).
  late final MessageOutbox outbox;
  late final HelpApi help;
  late final EngagementApi engagement;
  late final DevicesApi devices;
  late final UsersApi users;

  final _identityChanges = StreamController<void>.broadcast();
  final _conversationActivity = StreamController<String>.broadcast();
  final _events = StreamController<Agent44Event>.broadcast();
  final _localMessagesChanged = StreamController<void>.broadcast();
  final List<LocalMessage> _localMessages = [];
  List<LocalMessage> _welcomeMessages = const [];
  int _localSeq = 0;

  /// What happens in the SDK: chats opening and closing, messages, pushes, answers.
  Stream<Agent44Event> get events => _events.stream;

  /// Reports [event] on [events]. The SDK's screens call this; apps rarely need to.
  void emit(Agent44Event event) {
    if (!_events.isClosed) _events.add(event);
  }

  /// Messages shown in the chat by the app ([showMessage]), oldest first. They live in
  /// memory on this device and are never sent to agent44.
  List<LocalMessage> get localMessages => List.unmodifiable(_localMessages);

  /// Fires when [localMessages] changes, so an open chat shows them right away.
  Stream<void> get localMessagesChanged => _localMessagesChanged.stream;

  /// Shows [content] in the chat as a message from the team, on this device only.
  LocalMessage showMessage(MessageContent content) {
    final message = LocalMessage(id: 'local_${++_localSeq}', content: content, createdAt: DateTime.now());
    _localMessages.add(message);
    if (!_localMessagesChanged.isClosed) _localMessagesChanged.add(null);
    return message;
  }

  /// Messages that open every new conversation (a greeting, a first question), from
  /// [Agent44.configure]'s `welcomeMessages`. Local, like [localMessages].
  List<LocalMessage> get welcomeMessages => _welcomeMessages;

  set welcomeMessages(List<LocalMessage> messages) {
    _welcomeMessages = List.unmodifiable(messages);
    if (!_localMessagesChanged.isClosed) _localMessagesChanged.add(null);
  }

  /// Sets [welcomeMessages] from content, dated now.
  void setWelcomeMessages(List<MessageContent> contents) {
    final now = DateTime.now();
    welcomeMessages = [
      for (var i = 0; i < contents.length; i++)
        LocalMessage(
          id: 'welcome_$i',
          content: contents[i],
          createdAt: now.add(Duration(microseconds: i)),
        ),
    ];
  }

  /// Replaces a local or welcome message's content (to record a picker's choice or a
  /// field's answer).
  void updateLocalMessage(String id, MessageContent content) {
    final i = _localMessages.indexWhere((m) => m.id == id);
    if (i >= 0) {
      _localMessages[i] = LocalMessage(id: id, content: content, createdAt: _localMessages[i].createdAt);
    } else {
      final w = _welcomeMessages.indexWhere((m) => m.id == id);
      if (w < 0) return;
      _welcomeMessages = List.unmodifiable([
        for (final m in _welcomeMessages) m.id == id ? LocalMessage(id: id, content: content, createdAt: m.createdAt) : m,
      ]);
    }
    if (!_localMessagesChanged.isClosed) _localMessagesChanged.add(null);
  }

  void clearLocalMessages() {
    _localMessages.clear();
    if (!_localMessagesChanged.isClosed) _localMessagesChanged.add(null);
  }

  /// Starts a workflow built in agent44 (AI agent › Workflows) whose trigger is
  /// "started by your app", by its id ([slug], set there): in [conversationId], else
  /// the user's newest open conversation, else a new one (which counts against the
  /// user's new conversations for the day). Returns that conversation with the
  /// workflow's first messages.
  ///
  /// Throws [ArgumentError] for a blank [slug], and [Agent44Exception] when agent44
  /// can't be reached, refuses or sends an unexpected response: status 404 for a
  /// workflow that doesn't exist, is off or isn't on the workspace's plan, 409 when
  /// the conversation is already in a workflow, 429 when asked too often.
  Future<ConversationThread> runWorkflow(String slug, {String? conversationId}) async {
    final id = slug.trim();
    if (id.isEmpty) throw ArgumentError.value(slug, 'slug', 'must not be empty');
    final json = await http.postJson('/v1/workflows/${Uri.encodeComponent(id)}/run', body: {'conversation_id': ?conversationId});
    final thread = json == null ? null : ConversationThread.fromJson(json);
    if (thread == null) throw const Agent44Exception('Unexpected response');
    notifyConversationActivity(thread.conversation.id);
    return thread;
  }

  /// Conversation ids with news (a push arrived): open screens reload right away.
  Stream<String> get conversationActivity => _conversationActivity.stream;

  /// Reports news for [conversationId] on [conversationActivity]. Throws [StateError]
  /// after [close].
  void notifyConversationActivity(String conversationId) => _conversationActivity.add(conversationId);

  /// Fires after [identify] or [logout], so screens can reload.
  Stream<void> get identityChanges => _identityChanges.stream;

  /// Tells agent44 the app launched, with the device attributes. Marks the SDK as
  /// installed in the dashboard and keeps the user's "last seen" current.
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses it.
  Future<void> ping({Map<String, Object?> attributes = const {}}) async {
    await _identify(attributes: attributes);
    emit(SessionLoaded(sessionId: identity.anonymousId, userId: identity.userId));
  }

  /// Signs the user in to agent44 with your app's own user id and profile.
  ///
  /// Anything they did anonymously on this device (conversations, AI answers) moves
  /// to them. [Agent44User.attributes] are merged into what's stored; a null value
  /// removes a key. Throws [ArgumentError] for a malformed profile, or an attribute
  /// that can't be encoded as JSON (a `DateTime`), and sends nothing.
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses the sign-in.
  /// The previous identity (anonymous, or the user signed in before) then stays in
  /// place, in memory and on the device, so calling [identify] again later is safe.
  Future<void> identify(Agent44User user) async {
    user.validate();
    _warnIfSignatureInPlainStorage(user);
    final next = IdentityStore.normalizeUser(user.userId, signature: user.signature, token: user.token);
    final anonymousId = identity.anonymousId;
    // Sent as the new user, but kept only once agent44 has it: a failed call leaves the
    // device as it was, never sending a user id the server didn't learn about.
    await _identify(user: next, profile: user.toProfileJson(), attributes: user.attributes);
    // A logout() while the call was in flight wins: don't sign back in.
    if (identity.anonymousId != anonymousId) return;
    await identity.setUserId(next.userId, signature: next.userHash, token: next.userToken);
    _identityChanges.add(null);
    emit(SessionLoaded(sessionId: identity.anonymousId, userId: identity.userId));
  }

  /// Asked for a fresh sign-in token when agent44 answers 401 `identity_token_expired`
  /// (`Agent44.configure`'s `onTokenExpired`). Return null when there's none (the user
  /// signed out of the provider): the request then stays refused.
  Future<String?> Function()? onTokenExpired;

  Future<bool>? _refreshing;

  /// Replaces the signed-in user's sign-in token, when the app's provider refreshes it
  /// (Firebase `idTokenChanges`, Supabase `onAuthStateChange`), so requests rarely meet
  /// an expired one. Ignored while nobody is signed in. Never throws for a blank token
  /// (it clears the stored one).
  Future<void> updateUserToken(String? token) => identity.setUserToken(token);

  /// One refresh for every request refused at the same time.
  Future<bool> _refreshToken() => _refreshing ??= _askForToken().whenComplete(() => _refreshing = null);

  Future<bool> _askForToken() async {
    final ask = onTokenExpired;
    if (ask == null || !identity.isIdentified) return false;
    final userId = identity.userId;
    final String? token;
    try {
      token = IdentityStore.normalizeToken(await ask());
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.userToken, e, stack, 'agent44: onTokenExpired failed');
      return false;
    }
    // A sign-out or another user while the app was asked: that token isn't theirs.
    if (token == null || identity.userId != userId) return false;
    await identity.setUserToken(token);
    return true;
  }

  /// The signature is enough, with the public key, to act as the user, and it doesn't expire;
  /// SharedPreferences are plain files that device backups copy. Debug and profile builds say
  /// so once (via [sdkLog], silent in release); the SDK still works as before.
  void _warnIfSignatureInPlainStorage(Agent44User user) {
    if (_warnedPlainSignature || !_plainIdentityStorage || user.signature == null) return;
    _warnedPlainSignature = true;
    sdkLog(
      'agent44: identify() got an identity signature, but the SDK keeps it in plain SharedPreferences, '
      'which device backups copy. Pass storage: SecureIdentityStorage(secure: …) to Agent44.configure '
      '(see the README, "Keep the signature out of backups").',
    );
  }

  /// Sets custom attributes on the current user (merged; null removes a key).
  ///
  /// Throws [Agent44Exception] when agent44 can't be reached or refuses them, and
  /// [ArgumentError] for a value that can't be encoded as JSON (a `DateTime`: send
  /// `toIso8601String()`), which isn't sent.
  Future<void> setAttributes(Map<String, Object?> attributes) => _identify(attributes: attributes, includeDevice: false);

  /// Signs out: the device gets a new anonymous id, so the next person doesn't see
  /// this user's conversations.
  ///
  /// Never throws for network errors: the sign-out happens on the device, and telling
  /// agent44 about the new anonymous id afterwards is best effort (failures are logged;
  /// the next launch pings again). Errors from the [Agent44Storage] are thrown as they
  /// are.
  Future<void> logout() async {
    await identity.reset();
    clearLocalMessages();
    // The next person on this device mustn't send what this one left unsent.
    await outbox.clear();
    _identityChanges.add(null);
    try {
      await ping();
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.ping, e, stack, 'agent44: ping after sign-out failed: $e');
    }
  }

  /// Overrides what the SDK read about the device (for example a custom app version).
  void overrideDevice(DeviceContext device) => _device = device;

  /// Posts to `/v1/identify` as the stored identity, or as [user] (a sign-in not kept yet).
  Future<void> _identify({
    ({String userId, String? userHash, String? userToken})? user,
    Map<String, Object?> profile = const {},
    Map<String, Object?> attributes = const {},
    bool includeDevice = true,
  }) async {
    final userId = user == null ? identity.userId : user.userId;
    final userHash = user == null ? identity.userHash : user.userHash;
    final userToken = user == null ? identity.userToken : user.userToken;
    final payload = <String, Object?>{
      'anonymous_id': identity.anonymousId,
      'external_user_id': ?userId,
      'user_hash': ?userHash,
      // Only for a sign-in not kept yet: the stored token goes in the X-A44-User-Token
      // header, which a retry after onTokenExpired rebuilds with the fresh token. In the
      // body (encoded once, and read first by the server) it would stay the expired one.
      if (user != null) 'user_token': ?userToken,
      ...profile,
      'attributes': {if (includeDevice) ..._device.toAttributes(), ...attributes},
    };
    await http.postJson('/v1/identify', body: payload, identity: user == null ? null : identity.headersFor(userId, userHash, userToken));
  }

  void close() {
    outbox.close();
    http.close();
    unawaited(_identityChanges.close());
    unawaited(_conversationActivity.close());
    unawaited(_events.close());
    unawaited(_localMessagesChanged.close());
  }
}

/// Why [publicKey] can't be a public SDK key, or null when it looks like one.
///
/// Catches mistakes only (empty, a secret key, a stray character); the server
/// decides whether the key is valid. Never includes the key itself.
/// Why [Agent44.configure] has no key on [platform] (`ios`, `android`, `web`, or another
/// OS's name): which argument to pass.
String noKeyProblem(String platform) => switch (platform) {
  'ios' => 'No public SDK key for iOS: pass publicKeyIos (or publicKey), an iOS app\'s key from Settings › Apps',
  'android' => 'No public SDK key for Android: pass publicKeyAndroid (or publicKey), an Android app\'s key from Settings › Apps',
  'web' => 'No public SDK key for the web: pass publicKeyWeb (or publicKey), a Web app\'s key from Settings › Apps',
  _ => 'No public SDK key: pass publicKey, or publicKeyIos / publicKeyAndroid / publicKeyWeb for this platform ($platform)',
};

String? publicKeyProblem(String publicKey) {
  if (publicKey.isEmpty) return 'publicKey is empty: pass the public SDK key (a44_pub_…) from Settings › Apps';
  if (publicKey.startsWith('a44_sec_')) {
    return 'publicKey is a secret key (a44_sec_…), which must never ship in an app: '
        'pass the public SDK key (a44_pub_…) from Settings › Apps';
  }
  if (!Agent44Client._keyFormat.hasMatch(publicKey)) return 'publicKey is not a public SDK key (a44_pub_…); find it in Settings › Apps';
  return null;
}

/// A message the app showed in the chat with [Agent44Client.showMessage].
class LocalMessage {
  const LocalMessage({required this.id, required this.content, required this.createdAt});
  final String id;
  final MessageContent content;
  final DateTime createdAt;
}
