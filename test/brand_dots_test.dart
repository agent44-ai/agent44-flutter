import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/messenger_style.dart';
import 'package:flutter_test/flutter_test.dart';

/// The brand dots twinkle (each grid of the scatter fading on its own beat, like the
/// web's `brandDotLayers()`), and stay still under reduced motion. The other tests run
/// with them still (flutter_test_config.dart).
void main() {
  setUp(() => BrandDots.animate = true);
  tearDown(() => BrandDots.animate = false);

  Widget dots({bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: const SizedBox(width: 390, height: 440, child: BrandDots()),
    ),
  );

  List<double> opacities(WidgetTester tester) => [
    for (final fade in tester.widgetList<FadeTransition>(
      find.descendant(of: find.byType(BrandDots), matching: find.byType(FadeTransition)),
    ))
      fade.opacity.value,
  ];

  testWidgets('seven layers twinkle on their own beats, between a quarter and full strength', (tester) async {
    await tester.pumpWidget(dots());
    final start = opacities(tester);
    expect(start, hasLength(7));
    // Each starts part way into its beat, so they don't fade together.
    expect(start.toSet(), hasLength(7));
    await tester.pump(const Duration(milliseconds: 1500));
    final later = opacities(tester);
    for (var i = 0; i < 7; i++) {
      expect(later[i], isNot(start[i]));
      expect(later[i], inInclusiveRange(0.25, 1.0));
    }
    // Replaced, it stops its controllers (a leaked ticker fails the test).
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduced motion draws them still, in one layer', (tester) async {
    await tester.pumpWidget(dots(reduceMotion: true));
    expect(opacities(tester), isEmpty);
    // Nothing keeps asking for frames.
    await tester.pumpAndSettle();
  });
}
