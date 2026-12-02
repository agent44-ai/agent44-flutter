import 'dart:convert';
import 'dart:math';

import 'storage.dart';

/// Who the SDK is talking for.
///
/// Every device gets a random anonymous id the first time the SDK runs, sent as
/// `X-A44-Anonymous-Id` with every request. After [Agent44.identify], the app's own
/// user id is sent as `X-A44-User-Id` too; the server then moves anything the user
/// did anonymously (conversations, AI answers) to the identified user.
///
/// With identity verification set up in agent44, the user's signature (an HMAC of their
/// id, computed by the app's server) goes with every request as `X-A44-User-Hash`, and
/// while the workspace enforces it the server refuses a user id without it (401). Until then the
/// ids are trusted as sent, so use ids that aren't guessable (not emails or counters).
///
/// A workspace with a sign-in provider (Firebase Auth, Supabase Auth, OpenID Connect)
/// takes the user's sign-in token instead, as `X-A44-User-Token`: either proof is enough.
class IdentityStore {
  IdentityStore(this._storage);

  final Agent44Storage _storage;

  static const _anonymousKey = 'anonymous_id';
  static const _userKey = 'user_id';
  static const _hashKey = 'user_hash';
  static const _tokenKey = 'user_token';
  static const _versionKey = 'last_app_version';

  static final _anonymousFormat = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  String? _anonymousId;
  String? _userId;
  String? _userHash;
  String? _userToken;
  String? _previousVersion;
  bool _loaded = false;

  String get anonymousId => _anonymousId ?? (throw StateError('IdentityStore.load() has not run'));
  String? get userId => _userId;

  /// The identity-verification signature for [userId], if the app gave one.
  String? get userHash => _userHash;

  /// The sign-in provider's token for [userId], if the app gave one.
  String? get userToken => _userToken;
  bool get isIdentified => _userId != null;

  /// The app version of the previous launch, or null on a fresh install. Fixed for
  /// the life of the process (see [recordLaunch]).
  String? get previousVersion => _previousVersion;

  Future<void> load() async {
    if (_loaded) return;
    final stored = await _storage.read(_anonymousKey);
    if (stored != null && _anonymousFormat.hasMatch(stored)) {
      _anonymousId = stored;
    } else {
      _anonymousId = newAnonymousId();
      await _storage.write(_anonymousKey, _anonymousId);
    }
    _userId = await _storage.read(_userKey);
    _userHash = _userId == null ? null : await _storage.read(_hashKey);
    _userToken = _userId == null ? null : await _storage.read(_tokenKey);
    _loaded = true;
  }

  /// Reads the version stored by the last launch, then stores [appVersion] for the next.
  /// Call once per process.
  Future<void> recordLaunch(String? appVersion) async {
    _previousVersion = await _storage.read(_versionKey);
    if (appVersion != null) await _storage.write(_versionKey, appVersion);
  }

  /// Checks and tidies a user id, its identity-verification [signature] and its sign-in
  /// [token] (null for none) without storing anything: what [setUserId] would keep.
  static ({String userId, String? userHash, String? userToken}) normalizeUser(String userId, {String? signature, String? token}) {
    final trimmed = userId.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(userId, 'userId', 'must not be empty');
    final hash = signature?.trim().toLowerCase();
    return (
      userId: trimmed.length > 256 ? trimmed.substring(0, 256) : trimmed,
      userHash: hash == null || hash.isEmpty ? null : hash,
      userToken: normalizeToken(token),
    );
  }

  /// A sign-in token trimmed, or null when blank.
  static String? normalizeToken(String? token) {
    final trimmed = token?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// Stores the user id, its identity-verification [signature] and its sign-in [token]
  /// (null for none).
  Future<void> setUserId(String userId, {String? signature, String? token}) async {
    final user = normalizeUser(userId, signature: signature, token: token);
    _userId = user.userId;
    _userHash = user.userHash;
    _userToken = user.userToken;
    await _storage.write(_userKey, _userId);
    await _storage.write(_hashKey, _userHash);
    await _storage.write(_tokenKey, _userToken);
  }

  /// Replaces the signed-in user's sign-in token (the provider refreshed it). Ignored
  /// while nobody is signed in.
  Future<void> setUserToken(String? token) async {
    if (_userId == null) return;
    _userToken = normalizeToken(token);
    await _storage.write(_tokenKey, _userToken);
  }

  /// Signs the user out: forgets the user id and starts a new anonymous id, so the
  /// next person on this device doesn't see the previous one's conversations.
  Future<void> reset() async {
    _userId = null;
    _userHash = null;
    _userToken = null;
    _anonymousId = newAnonymousId();
    await _storage.write(_userKey, null);
    await _storage.write(_hashKey, null);
    await _storage.write(_tokenKey, null);
    await _storage.write(_anonymousKey, _anonymousId);
  }

  Map<String, String> headers() => headersFor(_userId, _userHash, _userToken);

  /// The headers for this device signed in as [userId] (anonymous when null), whether
  /// or not that's the stored user: a sign-in sends them before it's kept.
  Map<String, String> headersFor(String? userId, String? userHash, [String? userToken]) => {
    'X-A44-Anonymous-Id': anonymousId,
    'X-A44-User-Id': ?userId,
    if (userId != null && userHash != null) 'X-A44-User-Hash': userHash,
    if (userId != null && userToken != null) 'X-A44-User-Token': userToken,
  };

  /// 32 random hex characters.
  static String newAnonymousId() {
    final random = Random.secure();
    return List<String>.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  // ---- Small per-device sets (seen in-app messages, opened posts) -----------------

  Future<Set<String>> readSet(String key) async {
    final raw = await _storage.read(key);
    if (raw == null) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded.whereType<String>().toSet() : <String>{};
    } on FormatException {
      return <String>{};
    }
  }

  /// Adds [value] to the set stored under [key], keeping the newest [limit] entries.
  Future<void> addToSet(String key, String value, {int limit = 200}) async {
    final values = (await readSet(key)).toList()
      ..remove(value)
      ..add(value);
    final kept = values.length > limit ? values.sublist(values.length - limit) : values;
    await _storage.write(key, jsonEncode(kept));
  }

  Future<String?> read(String key) => _storage.read(key);
  Future<void> write(String key, String? value) => _storage.write(key, value);
}
