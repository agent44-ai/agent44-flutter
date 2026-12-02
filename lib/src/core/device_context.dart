import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../version.dart';

/// What the SDK knows about the device and app, sent as contact attributes (shown
/// under "Device and app" in the inbox) and as `platform` / `app_version` for help
/// articles, in-app messages and changelog targeting.
class DeviceContext {
  const DeviceContext({
    required this.platform,
    this.appVersion,
    this.build,
    this.osVersion,
    this.osApiLevel,
    this.deviceModel,
    this.locale,
    this.bundleId,
  });

  /// `ios` or `android`: the server's targeting and AI agent read these, never "flutter".
  final String platform;

  /// The marketing version (`CFBundleShortVersionString` / `versionName`), e.g. `4.2.1`.
  final String? appVersion;
  final String? build;

  /// The system version: iOS's `systemVersion` (`17.4.1`), Android's release (`14`).
  final String? osVersion;

  /// Android's API level (`Build.VERSION.SDK_INT`, e.g. `34`); null on iOS. Sent to
  /// `/v1/prompts` so an update whose new build needs a newer Android isn't shown to a
  /// device that can't install it.
  final int? osApiLevel;
  final String? deviceModel;
  final String? locale;
  final String? bundleId;

  bool get isIOS => platform == 'ios';

  /// Attribute names the dashboard already labels (lib/contacts/segments.ts).
  Map<String, Object> toAttributes() => {
    'platform': platform,
    'app_version': ?appVersion,
    'build': ?build,
    'os_version': ?osVersion,
    'device_model': ?deviceModel,
    'locale': ?locale,
    'sdk': 'flutter',
    'sdk_version': sdkVersion,
  };

  /// Query parameters for targeted content.
  Map<String, String?> targeting() => {'platform': platform, 'app_version': appVersion};

  /// Reads the running app and device. Never throws: what can't be read is left out.
  static Future<DeviceContext> load() async {
    final platform = Platform.isIOS ? 'ios' : 'android';
    String? appVersion, build, bundleId, osVersion, model;
    int? apiLevel;
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = info.version.isEmpty ? null : info.version;
      build = info.buildNumber.isEmpty ? null : info.buildNumber;
      bundleId = info.packageName.isEmpty ? null : info.packageName;
    } catch (_) {}
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isIOS) {
        final ios = await plugin.iosInfo;
        osVersion = ios.systemVersion;
        model = ios.modelName.isNotEmpty ? ios.modelName : ios.utsname.machine;
      } else if (Platform.isAndroid) {
        final android = await plugin.androidInfo;
        osVersion = android.version.release;
        apiLevel = android.version.sdkInt;
        model = '${android.manufacturer} ${android.model}'.trim();
      }
    } catch (_) {}
    return DeviceContext(
      platform: platform,
      appVersion: appVersion,
      build: build,
      osVersion: osVersion,
      osApiLevel: apiLevel,
      deviceModel: model,
      locale: PlatformDispatcher.instance.locale.toLanguageTag(),
      bundleId: bundleId,
    );
  }
}

/// Compares app versions the way the server does: numeric parts left to right,
/// missing parts are 0 (`4.2` == `4.2.0`). Anything after the numbers is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final match = RegExp(r'^\d+(\.\d+){0,3}').firstMatch(v.trim());
    return (match?.group(0) ?? '0').split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }

  final x = parts(a), y = parts(b);
  for (var i = 0; i < 4; i++) {
    final l = i < x.length ? x[i] : 0, r = i < y.length ? y[i] : 0;
    if (l != r) return l < r ? -1 : 1;
  }
  return 0;
}
