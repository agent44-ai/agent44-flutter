import 'package:shared_preferences/shared_preferences.dart';

import 'log.dart';

/// Where the SDK keeps its few on-device values (the anonymous id, the signed-in
/// user id, the last app version, seen in-app messages, the push token).
abstract class Agent44Storage {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

/// The default: SharedPreferences, under keys prefixed `agent44.`.
class SharedPreferencesStorage implements Agent44Storage {
  SharedPreferencesStorage();

  Future<SharedPreferences>? _prefs;
  Future<SharedPreferences> get _instance => _prefs ??= SharedPreferences.getInstance();

  @override
  Future<String?> read(String key) async => (await _instance).getString('agent44.$key');

  @override
  Future<void> write(String key, String? value) async {
    final prefs = await _instance;
    if (value == null) {
      await prefs.remove('agent44.$key');
    } else {
      await prefs.setString('agent44.$key', value);
    }
  }
}

/// Keeps the signed-in user (their id and identity-verification hash) in [secure], and
/// everything else in [storage] (SharedPreferences unless you pass one).
///
/// The hash is enough, with the app's public key, to act as that user, and it doesn't
/// expire. SharedPreferences are plain files that Android's auto-backup and iOS device
/// backups copy, so pass a [secure] store backed by the Keychain and the Android Keystore
/// (the README has one built on flutter_secure_storage):
///
/// ```dart
/// await Agent44.configure(publicKey: '…', storage: SecureIdentityStorage(secure: FlutterSecureStorageAdapter()));
/// ```
///
/// * A user id and hash kept in [storage] by an earlier version move to [secure] the first
///   time they're read, so a signed-in user stays signed in.
/// * Values in [secure] count only once this install has written them (it notes that in
///   [storage]). Keychain items outlive the app, so a reinstalled app starts signed out
///   instead of bringing back the last user.
/// * If [secure] can't be read (for example a Keychain item that only opens while the device
///   is unlocked), the SDK runs signed out for that launch rather than failing to start.
///   If it can't delete, the stored identity is ignored from then on, so a sign-out holds.
class SecureIdentityStorage implements Agent44Storage {
  SecureIdentityStorage({required this.secure, Agent44Storage? storage}) : storage = storage ?? SharedPreferencesStorage();

  /// Where the user id, hash and sign-in token go.
  final Agent44Storage secure;

  /// Where everything else goes.
  final Agent44Storage storage;

  /// The keys kept in [secure]. The id goes with its proofs so they never disagree.
  static const secureKeys = {'user_id', 'user_hash', 'user_token'};

  /// Set in [storage] once this install has put something in [secure].
  static const _markerKey = 'identity_in_secure_storage';

  @override
  Future<String?> read(String key) async {
    if (!secureKeys.contains(key)) return storage.read(key);
    final legacy = await storage.read(key);
    if (legacy != null) {
      await _moveToSecure();
      return legacy;
    }
    if (await storage.read(_markerKey) == null) return null;
    try {
      return await secure.read(key);
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.storage, e, stack, 'agent44: reading "$key" from secure storage failed: $e');
      return null;
    }
  }

  /// Moves the identity an earlier version kept in [storage] to [secure]. The first time,
  /// keys with nothing to move are cleared in [secure], so a value a previous install left
  /// there can't join them. A value that fails to move stays in [storage] and moves later.
  Future<void> _moveToSecure() async {
    try {
      final first = await storage.read(_markerKey) == null;
      for (final key in secureKeys) {
        final value = await storage.read(key);
        if (value != null || first) await write(key, value);
      }
    } catch (e, stack) {
      sdkError(Agent44ErrorContext.storage, e, stack, 'agent44: moving the user to secure storage failed: $e');
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    if (!secureKeys.contains(key)) return storage.write(key, value);
    if (value == null) {
      try {
        await secure.write(key, null);
      } catch (e, stack) {
        sdkError(Agent44ErrorContext.storage, e, stack, 'agent44: deleting "$key" from secure storage failed: $e');
        await storage.write(_markerKey, null);
      }
    } else {
      // Secure value first, then the marker: a failure in between leaves the value unread.
      await secure.write(key, value);
      await storage.write(_markerKey, '1');
    }
    // Drops the copy an earlier version kept in plain storage.
    await storage.write(key, null);
  }
}

/// Keeps values in memory only. For tests, or apps that don't want anything stored.
class MemoryStorage implements Agent44Storage {
  MemoryStorage([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}
