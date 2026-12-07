import 'dart:ui' show PlatformDispatcher;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../version.dart';
import 'platform.dart';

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

  /// `ios`, `android` or `web` (a Flutter web build): the server's targeting and AI
  /// agent read these, never "flutter".
  final String platform;

  /// The marketing version (`CFBundleShortVersionString` / `versionName`), e.g. `4.2.1`.
  final String? appVersion;
  final String? build;

  /// The system version: iOS's `systemVersion` (`17.4.1`), Android's release (`14`);
  /// null on the web, where browsers don't tell it reliably.
  final String? osVersion;

  /// Android's API level (`Build.VERSION.SDK_INT`, e.g. `34`); null on iOS. Sent to
  /// `/v1/prompts` so an update whose new build needs a newer Android isn't shown to a
  /// device that can't install it.
  final int? osApiLevel;
  final String? deviceModel;
  final String? locale;
  final String? bundleId;

  bool get isIOS => platform == 'ios';

  /// A Flutter web build, in a browser: no push, no store page.
  bool get isWeb => platform == 'web';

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
    final os = runtimePlatform();
    final platform = os == 'ios' || os == 'web' ? os : 'android';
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
      if (os == 'web') {
        final web = await plugin.webBrowserInfo;
        model = webBrowser(web.browserName.name, web.userAgent);
      } else if (os == 'ios') {
        final ios = await plugin.iosInfo;
        osVersion = ios.systemVersion;
        model = ios.modelName.isNotEmpty ? ios.modelName : ios.utsname.machine;
      } else if (os == 'android') {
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

/// A Flutter web build's `device_model`: the browser, its major version and its OS
/// (`Chrome 131 on macOS`), from `device_info_plus`'s browser name and the user agent.
/// Unknown parts are left out; null when the browser isn't known.
String? webBrowser(String browserName, String? userAgent) {
  final ua = userAgent ?? '';
  final browser = switch (browserName) {
    'chrome' => 'Chrome',
    'edge' => 'Edge',
    'firefox' => 'Firefox',
    'safari' => 'Safari',
    'opera' => 'Opera',
    'samsungInternet' => 'Samsung Internet',
    'msie' => 'Internet Explorer',
    _ => null,
  };
  final os = RegExp(r'iPhone|iPad').hasMatch(ua)
      ? 'iOS'
      : ua.contains('Android')
      ? 'Android'
      : ua.contains('CrOS')
      ? 'ChromeOS'
      : ua.contains('Mac OS X')
      ? 'macOS'
      : ua.contains('Windows')
      ? 'Windows'
      : ua.contains('Linux')
      ? 'Linux'
      : null;
  final versionPattern = switch (browserName) {
    'edge' => RegExp(r'Edg/(\d+)'),
    'firefox' => RegExp(r'Firefox/(\d+)'),
    'opera' => RegExp(r'OPR/(\d+)'),
    'samsungInternet' => RegExp(r'SamsungBrowser/(\d+)'),
    'safari' => RegExp(r'Version/(\d+)'),
    'chrome' => RegExp(r'(?:Chrome|CriOS)/(\d+)'),
    _ => null,
  };
  if (browser == null) return null;
  final version = versionPattern?.firstMatch(ua)?.group(1);
  final named = version == null ? browser : '$browser $version';
  return os == null ? named : '$named on $os';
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
