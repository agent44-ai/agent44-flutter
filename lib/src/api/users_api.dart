import '../core/http.dart';
import '../core/log.dart';
import '../models/user.dart';

/// The current user's segments and timeline events.
class UsersApi {
  UsersApi(this._http);

  final Agent44Http _http;

  static final _segment = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');
  static final _eventName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _.:-]{0,99}$');

  /// Adds segments (tags such as `vip` or `beta`) to the user, or with [overwrite]
  /// replaces them all. Segments are lowercase letters, digits, `-` and `_`; a user
  /// can have at most 50 (more is a 422).
  ///
  /// Throws [ArgumentError] for a segment that isn't 1–64 of those, starting with a
  /// letter or digit (after trimming and lowercasing), and `Agent44Exception` when
  /// agent44 can't be reached or refuses them. Both arrive through the returned future.
  Future<void> setSegments(List<String> segments, {bool overwrite = false}) async {
    final cleaned = <String>{};
    for (final raw in segments) {
      final segment = raw.trim().toLowerCase();
      if (!_segment.hasMatch(segment)) {
        throw ArgumentError.value(raw, 'segments', 'use 1–64 lowercase letters, digits, - or _');
      }
      cleaned.add(segment);
    }
    if (cleaned.isEmpty && !overwrite) return;
    await _http.postJson('/v1/segments', body: {'segments': cleaned.toList(), 'overwrite': overwrite});
  }

  /// Adds an event to the user's timeline in the inbox ("Checkout failed", "Upgraded to
  /// Pro"…) with optional [data].
  ///
  /// Best effort: network and server errors are logged, never thrown, and so is [data]
  /// that can't be encoded as JSON (an [ArgumentError], logged; the event isn't sent):
  /// the returned future always completes normally. An invalid [name] is the exception: it throws [ArgumentError]
  /// synchronously, before any future is returned, so `catchError` on the result
  /// won't see it. After trimming, a name must be 1–100 characters, all ASCII letters,
  /// digits, spaces, `_`, `.`, `:` or `-`, starting with a letter or digit.
  Future<void> trackEvent(String name, {Map<String, Object?> data = const {}, Agent44EventColor color = Agent44EventColor.blue}) {
    final trimmed = name.trim();
    if (!_eventName.hasMatch(trimmed)) {
      throw ArgumentError.value(name, 'name', 'use 1–100 letters, digits, spaces or _ . : -');
    }
    return _http
        .postJson(
          '/v1/events',
          body: {
            'name': trimmed,
            'color': color.name,
            if (data.isNotEmpty) 'data': data,
            'occurred_at': DateTime.now().toUtc().toIso8601String(),
          },
        )
        .then(
          (_) {},
          onError: (Object e, StackTrace stack) =>
              sdkError(Agent44ErrorContext.tracking, e, stack, 'agent44: tracking "$trimmed" failed: $e'),
        );
  }
}
