import 'dart:async';

import 'package:agent44/src/ui/messenger/messenger_style.dart' show BrandDots;

import '../../test/support/fake_webview.dart';

/// Every test runs with a fake web view: widget tests have no native one, and help
/// articles open in a web view. The brand dots stay still: their endless twinkle
/// would keep `pumpAndSettle` from settling.
FutureOr<void> testExecutable(FutureOr<void> Function() testMain) {
  BrandDots.animate = false;
  return withFakeWebViews(testMain);
}
