import '../core/device_context.dart';
import '../core/http.dart';

/// Push tokens for the current user (`/v1/push/devices`).
///
/// The app's public key decides the push service: APNs for an iOS app's key, Firebase
/// Cloud Messaging for an Android app's. So on iOS the token is the raw APNs device
/// token (lowercase hex), on Android the FCM registration token.
class DevicesApi {
  DevicesApi(this._http, this._device, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  final Agent44Http _http;
  final DeviceContext Function() _device;

  /// Registers (or moves) [token] to the current user.
  ///
  /// [environment] is iOS only: `sandbox` for development builds, `production` for
  /// TestFlight and the App Store; null keeps what's stored. [enabled] is false when
  /// the user turned notifications off.
  ///
  /// Throws `Agent44Exception` when agent44 can't be reached or refuses the token.
  Future<void> register(String token, {String? environment, bool enabled = true}) {
    final device = _device();
    return _http.postJson(
      '/v1/push/devices',
      body: {
        'token': token,
        'environment': ?environment,
        if (device.appVersion != null) 'app_version': device.appVersion,
        if (device.locale != null) 'locale': device.locale,
        // Minutes east of UTC right now, so a campaign sent "at 9:00 in each person's
        // time zone" reaches this device at its 9:00. (Dart has no IANA zone name.)
        'utc_offset_minutes': _now().timeZoneOffset.inMinutes,
        'enabled': enabled,
      },
    );
  }

  /// Removes [token] (on sign-out, before the user id is cleared). The token goes in the
  /// JSON body, not the path, so it never lands in access logs. Throws
  /// `Agent44Exception` when agent44 can't be reached or refuses.
  Future<void> unregister(String token) => _http.delete('/v1/push/devices', body: {'token': token});
}
