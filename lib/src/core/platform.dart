import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

/// Where the app runs: `ios`, `android` or `web` (Flutter web, in a browser), else the
/// OS's own name (`macos`, `windows`, `linux`), which agent44 doesn't support.
///
/// `dart:io`'s [Platform] throws in a browser, so nothing else in the SDK reads it: ask
/// here instead.
String runtimePlatform() {
  final override = debugRuntimePlatform;
  if (override != null) return override;
  if (kIsWeb) return 'web';
  if (Platform.isIOS) return 'ios';
  if (Platform.isAndroid) return 'android';
  return Platform.operatingSystem;
}

/// Overrides [runtimePlatform] in tests (`'web'`, `'ios'`…); null reads the real one.
@visibleForTesting
String? debugRuntimePlatform;

/// Whether the app runs in a browser (Flutter web), as [runtimePlatform] sees it.
bool get isWebPlatform => runtimePlatform() == 'web';
