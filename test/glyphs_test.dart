import 'package:agent44/src/ui/glyphs.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseSvgPath', () {
    test('lines, relative moves and implicit line-tos', () {
      expect(parseSvgPath('M6 6l12 12M18 6 6 18').getBounds(), const Rect.fromLTRB(6, 6, 18, 18));
      expect(parseSvgPath('m9 6 6 6-6 6').getBounds(), const Rect.fromLTRB(9, 6, 15, 18));
    });

    test('horizontal, vertical and closing', () {
      expect(parseSvgPath('M7 3h7l5 5v13H7z').getBounds(), const Rect.fromLTRB(7, 3, 19, 21));
    });

    test('arcs, with compact numbers and flags', () {
      // A half circle of radius 4 from (10, 12) to (18, 12), bulging up.
      final bounds = parseSvgPath('M10 12a4 4 0 0 1 8 0').getBounds();
      expect(bounds.left, moreOrLessEquals(10, epsilon: 0.01));
      expect(bounds.right, moreOrLessEquals(18, epsilon: 0.01));
      expect(bounds.top, moreOrLessEquals(8, epsilon: 0.01));
      expect(parseSvgPath('M10 12a4 4 0 018 0').getBounds(), bounds, reason: 'flags may run into the next number');
      expect(parseSvgPath('M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.4-1 .9-1 1.7').getBounds().bottom, moreOrLessEquals(13.5, epsilon: 0.01));
    });

    test('cubic and quadratic curves, with their smooth forms', () {
      expect(parseSvgPath('M0 0C0 10 10 10 10 0S20 -10 20 0').getBounds().right, 20);
      expect(parseSvgPath('M0 0Q5 10 10 0T20 0').getBounds().right, 20);
    });

    test('rejects what it can\'t draw', () {
      expect(() => parseSvgPath('M0 0 X 4'), throwsFormatException);
      expect(() => parseSvgPath('M0 0 A4 4 0 2 1 8 0'), throwsFormatException);
      expect(() => parseSvgPath('M0 0 L1 1 Z 4 4'), throwsFormatException);
    });

    test('every icon\'s paths parse', () {
      const all = [
        Glyphs.close, Glyphs.send, Glyphs.chat, Glyphs.chevronRight, Glyphs.document, Glyphs.image, Glyphs.home, //
        Glyphs.help, Glyphs.megaphone, Glyphs.search, Glyphs.sparkle, Glyphs.bug, Glyphs.pencil, Glyphs.mail, //
        Glyphs.external, Glyphs.dot, Glyphs.chats, Glyphs.chevronDown, Glyphs.paperclip, Glyphs.check, Glyphs.checkCircle, //
        Glyphs.alert, Glyphs.clock, Glyphs.star, Glyphs.starFilled, Glyphs.play, Glyphs.cloudOff,
      ];
      for (final glyph in all) {
        for (final shape in glyph.shapes.whereType<GlyphPath>()) {
          final bounds = parseSvgPath(shape.d).getBounds();
          expect(const Rect.fromLTRB(0, 0, 24, 24).inflate(0.01).contains(bounds.topLeft), isTrue, reason: shape.d);
          expect(const Rect.fromLTRB(0, 0, 24, 24).inflate(0.01).contains(bounds.bottomRight), isTrue, reason: shape.d);
        }
      }
    });
  });

  testWidgets('GlyphIcon takes the icon theme\'s size and colour', (tester) async {
    Widget icon(TextDirection direction, Glyph glyph) => Directionality(
      textDirection: direction,
      child: Center(
        child: IconTheme(
          data: const IconThemeData(size: 30, color: Color(0xFF123456)),
          child: GlyphIcon(glyph),
        ),
      ),
    );
    await tester.pumpWidget(icon(TextDirection.ltr, Glyphs.chevronRight));
    expect(tester.getSize(find.byType(GlyphIcon)), const Size(30, 30));
    await expectLater(find.byType(GlyphIcon), paints..path(color: const Color(0xFF123456)));
    expect(tester.takeException(), isNull);
  });
}
