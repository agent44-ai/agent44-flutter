import 'package:flutter/painting.dart';

/// WCAG's minimum contrast for body text (AA).
const double textContrast = 4.5;

/// WCAG's minimum contrast for large or bold text and for icons (AA).
const double labelContrast = 3;

/// The WCAG contrast ratio of two opaque colours, from 1 (the same) to 21 (black on
/// white).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (light, dark) = la > lb ? (la, lb) : (lb, la);
  return (light + 0.05) / (dark + 0.05);
}

/// [color], darkened on a light [background] or lightened on a dark one, keeping its
/// hue and saturation, just enough to reach [minRatio] against [background]. Already
/// readable colours come back unchanged. When even black (or white) can't reach it,
/// that's what comes back.
///
/// For a brand colour drawn as text or icons: customers pick it in the dashboard, and a
/// yellow or a light cyan is unreadable as text on white.
Color readableOn(Color color, Color background, {double minRatio = textContrast}) {
  final opaque = color.withValues(alpha: 1);
  if (contrastRatio(opaque, background) >= minRatio) return color;
  final darken = contrastRatio(const Color(0xFF000000), background) >= contrastRatio(const Color(0xFFFFFFFF), background);
  final hsl = HSLColor.fromColor(opaque);
  // Lightness moves every channel the same way, so contrast with the background grows
  // steadily towards the end: find the nearest lightness that reaches it.
  var near = hsl.lightness;
  var far = darken ? 0.0 : 1.0;
  var best = hsl.withLightness(far).toColor();
  if (contrastRatio(best, background) < minRatio) return best.withValues(alpha: color.a);
  for (var i = 0; i < 24; i++) {
    final mid = (near + far) / 2;
    final candidate = hsl.withLightness(mid).toColor();
    if (contrastRatio(candidate, background) >= minRatio) {
      best = candidate;
      far = mid;
    } else {
      near = mid;
    }
  }
  return best.withValues(alpha: color.a);
}

/// Black or white, for text and icons on a [fill] (a brand-coloured button or tile).
///
/// White while it reaches [labelContrast], otherwise black: black on yellow, orange or
/// light cyan. The bar is 3:1, not 4.5:1, because what sits on a fill is a bold label
/// or an icon, and because WCAG's ratio undersells white on saturated colours: on pure
/// red `#FF0000` black scores 5.25:1 against white's 4:1, yet white is the one that
/// reads. The web help center picks white there too.
Color onColorFor(Color fill) {
  const white = Color(0xFFFFFFFF);
  const black = Color(0xFF000000);
  return contrastRatio(white, fill) >= labelContrast ? white : black;
}
