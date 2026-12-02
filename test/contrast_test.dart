import 'package:agent44/agent44.dart';
import 'package:agent44/src/theme/contrast.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/messenger_style.dart' show MessengerPalette;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);
const _yellow = Color(0xFFFFD600);
const _lightCyan = Color(0xFF7FE7FF);
const _navy = Color(0xFF1B1A3E);
const _page = Color(0xFFF3F4F6);

void _expectSameHue(Color a, Color b) {
  final ha = HSLColor.fromColor(a);
  final hb = HSLColor.fromColor(b);
  expect(hb.hue, closeTo(ha.hue, 2), reason: 'the hue is kept');
  expect(hb.saturation, closeTo(ha.saturation, 0.03), reason: 'the saturation is kept');
}

void main() {
  group('contrastRatio', () {
    test('runs from 1 to 21, either way round', () {
      expect(contrastRatio(_black, _white), closeTo(21, 0.001));
      expect(contrastRatio(_white, _black), closeTo(21, 0.001));
      expect(contrastRatio(_yellow, _yellow), 1);
      expect(contrastRatio(_yellow, _white), lessThan(1.5), reason: 'yellow text on white is unreadable');
    });
  });

  group('readableOn', () {
    test('darkens yellow on white, keeping its hue, to just 4.5:1', () {
      final text = readableOn(_yellow, _white);
      expect(contrastRatio(text, _white), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(text, _white), lessThan(4.8), reason: 'no darker than it needs to be');
      _expectSameHue(_yellow, text);
    });

    test('darkens a light cyan on the page', () {
      final text = readableOn(_lightCyan, _page);
      expect(contrastRatio(_lightCyan, _page), lessThan(2));
      expect(contrastRatio(text, _page), greaterThanOrEqualTo(4.5));
      _expectSameHue(_lightCyan, text);
    });

    test('leaves a dark navy, and black, as they are on white', () {
      expect(readableOn(_navy, _white), _navy);
      expect(readableOn(_black, _white), _black);
      expect(readableOn(_white, _black), _white);
    });

    test('lightens on a dark background', () {
      const blue = Color(0xFF0000FF);
      const card = Color(0xFF1A1D22);
      final text = readableOn(blue, card);
      expect(contrastRatio(text, card), greaterThanOrEqualTo(4.5));
      expect(text.computeLuminance(), greaterThan(blue.computeLuminance()));
      _expectSameHue(blue, text);
    });

    test('white on white becomes a grey that reads, and an unreachable ratio gives black', () {
      final grey = readableOn(_white, _white);
      expect(contrastRatio(grey, _white), greaterThanOrEqualTo(4.5));
      expect(readableOn(_yellow, _white, minRatio: 30), _black);
    });

    test('takes a custom ratio (3:1 for large text and icons)', () {
      final icon = readableOn(_yellow, _white, minRatio: 3);
      expect(contrastRatio(icon, _white), inInclusiveRange(3, 3.3));
    });
  });

  group('onColorFor', () {
    test('picks the foreground that reads on a brand fill', () {
      expect(onColorFor(_yellow), _black);
      expect(onColorFor(_lightCyan), _black);
      expect(onColorFor(const Color(0xFFFF8800)), _black, reason: 'white on orange is about 2.2:1');
      expect(onColorFor(const Color(0xFFFF0000)), _white, reason: 'white on pure red is 4:1, and reads better than black');
      expect(onColorFor(_navy), _white);
      expect(onColorFor(_black), _white);
      expect(onColorFor(_white), _black);
      expect(onColorFor(Agent44Theme.defaultBrandColor), _white, reason: 'agent44\'s cobalt keeps its white text');
    });
  });

  group('MessengerPalette', () {
    for (final brightness in Brightness.values) {
      testWidgets('brand text and on-tint text read at 4.5:1 with a yellow brand (${brightness.name})', (tester) async {
        final client = await tester.runAsync(FakeApi({}).createClient);
        late MessengerPalette palette;
        late ThemeData theme;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Agent44Scope(
              client: client!,
              theme: const Agent44Theme(brandColor: _yellow),
              child: Builder(
                builder: (context) => Agent44Scope.of(context).wrap(
                  Builder(
                    builder: (context) {
                      palette = MessengerPalette.of(context);
                      theme = Theme.of(context);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        expect(contrastRatio(palette.brandText, palette.card), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(palette.brandText, palette.page), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(palette.onBrandTint, palette.brandTint), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(theme.colorScheme.onPrimary, theme.colorScheme.primary), greaterThanOrEqualTo(4.5));
        if (brightness == Brightness.light) expect(palette.brand, _yellow, reason: 'fills keep the brand colour');
      });
    }
  });

  testWidgets('the selected tab of the bottom navigation reads at 4.5:1 with a yellow brand', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi({
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations': {'conversations': <Object>[]},
      'GET /v1/posts': {'posts': <Object>[], 'media_base': null, 'media_prefix': null},
      'GET /v1/changelog': {'entries': <Object>[], 'next_before': null},
      'GET /v1/help': {'name': 'Akmi Help', 'search_placeholder': 'Search for help', 'ai_answers': false, 'tabs': <Object>[]},
      'GET /v1/help/collections': {'collections': <Object>[]},
      'GET /v1/help/articles': {'articles': <Object>[]},
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(
      MaterialApp(
        home: Agent44Scope(
          client: client!,
          theme: const Agent44Theme(brandColor: _yellow),
          child: Builder(builder: (context) => Agent44Scope.of(context).wrap(const MessengerScreen())),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    final home = tester.widget<Text>(find.text('Home').last);
    final messages = tester.widget<Text>(find.text('Messages').last);
    expect(home.style!.color, isNot(messages.style!.color), reason: 'Home is the selected tab');
    expect(contrastRatio(home.style!.color!, _white), greaterThanOrEqualTo(4.5), reason: 'on the white navigation bar');
    _expectSameHue(_yellow, home.style!.color!);
  });
}
