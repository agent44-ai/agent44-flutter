import 'material.dart';

/// The SDK's own line icons: outlines on a 24×24 grid, drawn with round ends and
/// joins, so they look the same on every platform without an icon font or package.
///
/// Each is a list of [GlyphShape]s in SVG terms (path data, circles and rounded
/// rectangles), drawn by [GlyphIcon].
@immutable
class Glyph {
  const Glyph(this.shapes, {this.matchTextDirection = false});

  final List<GlyphShape> shapes;

  /// Mirror in right-to-left languages (arrows and chevrons).
  final bool matchTextDirection;
}

/// One part of a [Glyph].
@immutable
sealed class GlyphShape {
  const GlyphShape();
}

/// SVG path data (`d`), stroked, or [filled] as well.
class GlyphPath extends GlyphShape {
  const GlyphPath(this.d, {this.filled = false});
  final String d;
  final bool filled;
}

/// A circle, stroked, or [filled].
class GlyphCircle extends GlyphShape {
  const GlyphCircle(this.cx, this.cy, this.r, {this.filled = false});
  final double cx;
  final double cy;
  final double r;
  final bool filled;
}

/// A rectangle with corners of radius [rx], stroked.
class GlyphRect extends GlyphShape {
  const GlyphRect(this.x, this.y, this.width, this.height, {this.rx = 0});
  final double x;
  final double y;
  final double width;
  final double height;
  final double rx;
}

/// The SDK's icons.
abstract final class Glyphs {
  static const close = Glyph([GlyphPath('M6 6l12 12M18 6 6 18')]);

  /// A paper plane, pointing up and to the end.
  static const send = Glyph([GlyphPath('M21 3 10 14M21 3l-7 18-4-7-7-4z')], matchTextDirection: true);

  /// A speech bubble: conversations and messages.
  static const chat = Glyph([GlyphPath('M5 4h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-8l-5 4v-4H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z')]);

  /// Two speech bubbles: earlier conversations.
  static const chats = Glyph([
    GlyphPath('M4 4h11a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H9l-4 3v-3H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z'),
    GlyphPath('M20 9a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2h-1v3l-4-3h-3'),
  ]);

  static const chevronRight = Glyph([GlyphPath('m9 6 6 6-6 6')], matchTextDirection: true);

  /// An arrow pointing the reading direction's way: go on, open.
  static const arrowRight = Glyph([GlyphPath('M5 12h14M13 6l6 6-6 6')], matchTextDirection: true);

  /// An arrow down onto a line: download an update.
  static const download = Glyph([GlyphPath('M12 4v11M7 10l5 5 5-5M5 20h14')]);

  /// Pointing down: closes a screen that slid up.
  static const chevronDown = Glyph([GlyphPath('m6 9 6 6 6-6')]);

  static const paperclip = Glyph([GlyphPath('M20 11.5 12 19.5a5 5 0 0 1-7-7L13.5 4a3.5 3.5 0 0 1 5 5L10 17.5a2 2 0 0 1-3-3L14.5 7')]);

  static const check = Glyph([GlyphPath('m5 12.5 4.5 4.5L19 7.5')]);

  static const checkCircle = Glyph([GlyphCircle(12, 12, 9), GlyphPath('m8.5 12.5 2.5 2.5 4.5-5')]);

  /// An exclamation mark in a circle: something went wrong.
  static const alert = Glyph([GlyphCircle(12, 12, 9), GlyphPath('M12 7.5v5.5M12 16.5h.01')]);

  static const clock = Glyph([GlyphCircle(12, 12, 9), GlyphPath('M12 7v5l3 2')]);

  static const star = Glyph([GlyphPath('m12 3.5 2.6 5.3 5.8.8-4.2 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8-4.2-4.1 5.8-.8z')]);

  /// [star], filled.
  static const starFilled = Glyph([GlyphPath('m12 3.5 2.6 5.3 5.8.8-4.2 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8-4.2-4.1 5.8-.8z', filled: true)]);

  /// A play button in a circle: audio and video.
  static const play = Glyph([GlyphCircle(12, 12, 9), GlyphPath('M10 8.5v7l5.5-3.5z')]);

  /// An article.
  static const document = Glyph([GlyphPath('M7 3h7l5 5v13H7z'), GlyphPath('M14 3v5h5M10 13h6M10 17h4')]);

  static const image = Glyph([GlyphRect(3, 5, 18, 14, rx: 2), GlyphCircle(9, 10, 1.5), GlyphPath('m4 17 5-4 4 3 3-2 4 3')]);

  static const home = Glyph([GlyphPath('M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z')]);

  /// A question mark in a circle: help.
  static const help = Glyph([
    GlyphCircle(12, 12, 9),
    GlyphPath('M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.4-1 .9-1 1.7'),
    GlyphPath('M12 17h.01'),
  ]);

  /// A megaphone: updates and news.
  static const megaphone = Glyph([GlyphPath('M4 10v4a1 1 0 0 0 1 1h2l8 4V5L7 9H5a1 1 0 0 0-1 1z'), GlyphPath('M18.5 9.5a4 4 0 0 1 0 5')]);

  static const search = Glyph([GlyphCircle(11, 11, 6.5), GlyphPath('m20 20-4.4-4.4')]);

  /// A four-pointed star with a small one beside it: AI.
  static const sparkle = Glyph([
    GlyphPath(
      'M11 5.5 12.5 9.6a2 2 0 0 0 1.2 1.2l4.1 1.5-4.1 1.5a2 2 0 0 0-1.2 1.2L11 19.1l-1.5-4.1a2 2 0 0 0-1.2-1.2L4.2 12.3l4.1-1.5a2 2 0 0 0 1.2-1.2z',
    ),
    GlyphPath('M18.5 3v4M16.5 5h4'),
  ]);

  static const bug = Glyph([
    GlyphRect(8, 7, 8, 12, rx: 4),
    GlyphPath('M12 7V4M5 13h3M16 13h3M6 8l2.5 2M18 8l-2.5 2M6 19l2.5-2.5M18 19l-2.5-2.5'),
  ]);

  static const pencil = Glyph([GlyphPath('M4 20h4L19 9l-4-4L4 16z'), GlyphPath('m13.5 6.5 4 4')]);

  static const mail = Glyph([GlyphRect(3, 5, 18, 14, rx: 2), GlyphPath('m3 7 9 6 9-6')]);

  /// An arrow up and to the end: a link that leaves the app.
  static const external = Glyph([GlyphPath('M8 16 16 8M9 8h7v7')], matchTextDirection: true);

  /// A cloud, struck through: couldn't connect.
  static const cloudOff = Glyph([
    GlyphPath('M8.5 6.6A5.5 5.5 0 0 1 17.4 10 4 4 0 0 1 20.6 16.6M17 18H7a4.5 4.5 0 0 1-1.6-8.7'),
    GlyphPath('m3 3 18 18'),
  ]);

  /// A solid dot.
  static const dot = Glyph([GlyphCircle(12, 12, 6, filled: true)]);
}

/// [glyph] at [size] (default: the [IconTheme]'s, else 24) in [color] (default: the
/// [IconTheme]'s), with lines [strokeWidth] wide on its 24-unit grid. Decorative:
/// screen readers skip it, so label what it's on.
class GlyphIcon extends StatelessWidget {
  const GlyphIcon(this.glyph, {super.key, this.size, this.color, this.strokeWidth = 1.8});

  final Glyph glyph;
  final double? size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final dimension = size ?? theme.size ?? 24;
    final mirror = glyph.matchTextDirection && Directionality.maybeOf(context) == TextDirection.rtl;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: dimension,
        child: CustomPaint(painter: _GlyphPainter(glyph, color ?? theme.color ?? const Color(0xFF000000), strokeWidth, mirror)),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.strokeWidth, this.mirror);
  final Glyph glyph;
  final Color color;
  final double strokeWidth;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    if (mirror) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    // Square, centred in the space it's given, so a box that isn't square doesn't stretch it.
    final side = size.shortestSide;
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..isAntiAlias = true;
    for (final shape in glyph.shapes) {
      switch (shape) {
        case GlyphPath(:final d, :final filled):
          final path = parseSvgPath(d);
          if (filled) canvas.drawPath(path, fill);
          canvas.drawPath(path, stroke);
        case GlyphCircle(:final cx, :final cy, :final r, :final filled):
          canvas.drawCircle(Offset(cx, cy), r, filled ? fill : stroke);
        case GlyphRect(:final x, :final y, :final width, :final height, :final rx):
          canvas.drawRRect(RRect.fromLTRBR(x, y, x + width, y + height, Radius.circular(rx)), stroke);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth || oldDelegate.mirror != mirror;
}

final _paths = <String, Path>{};

/// SVG path data as a [Path]: the commands M, L, H, V, C, S, Q, T, A and Z, absolute
/// (upper case) and relative (lower case). Parsed once per string, then cached.
///
/// Throws [FormatException] for anything else.
Path parseSvgPath(String d) => _paths.putIfAbsent(d, () => _SvgPathParser(d).parse());

class _SvgPathParser {
  _SvgPathParser(this.source);
  final String source;
  var _i = 0;

  static final _number = RegExp(r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?');

  void _skip() {
    while (_i < source.length) {
      final c = source[_i];
      if (c != ' ' && c != ',' && c != '\n' && c != '\r' && c != '\t') return;
      _i++;
    }
  }

  bool get _atNumber {
    _skip();
    if (_i >= source.length) return false;
    final c = source.codeUnitAt(_i);
    return (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x2B || c == 0x2E;
  }

  double _num() {
    _skip();
    final match = _number.matchAsPrefix(source, _i);
    if (match == null) throw FormatException('Expected a number', source, _i);
    _i = match.end;
    return double.parse(match[0]!);
  }

  /// An arc's flag: one character, which may run straight into the next ("011").
  bool _flag() {
    _skip();
    if (_i >= source.length) throw FormatException('Expected a flag', source, _i);
    final c = source[_i++];
    if (c != '0' && c != '1') throw FormatException('Expected 0 or 1', source, _i - 1);
    return c == '1';
  }

  Path parse() {
    final path = Path();
    var current = Offset.zero;
    var start = Offset.zero;
    // The last curve's second control point, for S and T.
    Offset? lastCubic;
    Offset? lastQuad;
    String? command;
    while (true) {
      _skip();
      if (_i >= source.length) break;
      final c = source[_i];
      if (RegExp('[A-Za-z]').hasMatch(c)) {
        command = c;
        _i++;
      } else if (command == null || !_atNumber) {
        throw FormatException('Unexpected character', source, _i);
      }
      final relative = command.toLowerCase() == command;
      final base = relative ? current : Offset.zero;
      Offset point() => Offset(_num(), _num()) + base;
      Offset? cubic;
      Offset? quad;
      switch (command.toUpperCase()) {
        case 'M':
          current = start = point();
          path.moveTo(current.dx, current.dy);
          // Further pairs after a move are lines.
          command = relative ? 'l' : 'L';
        case 'L':
          current = point();
          path.lineTo(current.dx, current.dy);
        case 'H':
          current = Offset(_num() + (relative ? current.dx : 0), current.dy);
          path.lineTo(current.dx, current.dy);
        case 'V':
          current = Offset(current.dx, _num() + (relative ? current.dy : 0));
          path.lineTo(current.dx, current.dy);
        case 'C':
          final c1 = point();
          final c2 = point();
          current = point();
          path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, current.dx, current.dy);
          cubic = c2;
        case 'S':
          final c1 = lastCubic == null ? current : current * 2 - lastCubic;
          final c2 = point();
          current = point();
          path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, current.dx, current.dy);
          cubic = c2;
        case 'Q':
          final c1 = point();
          current = point();
          path.quadraticBezierTo(c1.dx, c1.dy, current.dx, current.dy);
          quad = c1;
        case 'T':
          final c1 = lastQuad == null ? current : current * 2 - lastQuad;
          current = point();
          path.quadraticBezierTo(c1.dx, c1.dy, current.dx, current.dy);
          quad = c1;
        case 'A':
          final rx = _num();
          final ry = _num();
          final rotation = _num();
          final largeArc = _flag();
          final sweep = _flag();
          current = point();
          path.arcToPoint(current, radius: Radius.elliptical(rx, ry), rotation: rotation, largeArc: largeArc, clockwise: sweep);
        case 'Z':
          path.close();
          current = start;
          // Z takes no numbers: one after it is an error, not another Z.
          command = null;
        default:
          throw FormatException('Unsupported command $command', source, _i - 1);
      }
      lastCubic = cubic;
      lastQuad = quad;
    }
    return path;
  }
}
