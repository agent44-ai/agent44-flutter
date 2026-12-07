import 'dart:async';

import 'package:agent44/src/ui/messenger/messenger_style.dart' show BrandDots;
import 'package:agent44/src/ui/motion.dart' show Agent44Motion;

import 'support/fake_webview.dart';

/// Every test runs with a fake web view: widget tests have no native one, and help
/// articles open in a web view. The brand dots and the SDK's own motion stay still: an
/// endless twinkle or a typing loop would keep `pumpAndSettle` from settling
/// (test/motion_test.dart turns motion back on). A `Future`, not `FutureOr`, so the tests
/// also run in a browser (`flutter test --platform chrome`).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  BrandDots.animate = false;
  Agent44Motion.animate = false;
  await withFakeWebViews(testMain);
}
