import '../ui/material.dart';
import 'contrast.dart';

/// How the SDK's screens look.
///
/// The screens never use the app's own [ThemeData]: fonts, component themes and theme
/// extensions made for the app's screens break the SDK's layouts. They get their own
/// Material 3 theme from the brand colour (the dashboard's, or [brandColor]), in the
/// app's light or dark mode, with the platform's font. Change it with [fontFamily], or
/// give whole themes with [light] and [dark].
class Agent44Theme {
  const Agent44Theme({
    this.brandColor,
    this.fontFamily,
    this.light,
    this.dark,
    this.useWorkspaceBrandColor = true,
    this.chatStyle = const Agent44ChatStyle(),
  });

  /// The brand colour when neither [brandColor] nor the dashboard sets one.
  static const defaultBrandColor = Color(0xFF2F6BFF);

  /// Overrides the workspace's brand colour.
  final Color? brandColor;

  /// The font of the SDK's screens, from your app's assets (the family name in your
  /// pubspec). Default: the platform's (San Francisco on iOS, Roboto on Android).
  final String? fontFamily;

  /// Full themes for the SDK's screens, used as given instead of the SDK's own (with
  /// the brand colour applied). The app's theme is never used.
  final ThemeData? light;
  final ThemeData? dark;

  /// Use the brand colour set in the dashboard when [brandColor] isn't given.
  final bool useWorkspaceBrandColor;

  /// The chat's look: bubbles, header and team avatars.
  final Agent44ChatStyle chatStyle;

  /// The theme for an SDK screen inside [context]. Only the app's brightness (light
  /// or dark) is taken from [context]: its `package:flutter/material` [Theme], or, in an
  /// app without one (built on `package:material_ui`), the platform's.
  ThemeData resolve(BuildContext context, {String? workspaceBrandColor}) {
    final brightness = context.findAncestorWidgetOfExactType<Theme>() != null
        ? Theme.of(context).brightness
        : MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
    final brand = brandColor ?? (useWorkspaceBrandColor ? parseHexColor(workspaceBrandColor) : null);
    final given = brightness == Brightness.dark ? dark : light;
    if (given != null) {
      return brand == null ? given : given.copyWith(colorScheme: _scheme(brand, given.brightness));
    }
    return ThemeData(useMaterial3: true, colorScheme: _scheme(brand ?? defaultBrandColor, brightness), fontFamily: fontFamily);
  }

  static ColorScheme _scheme(Color brand, Brightness brightness) =>
      ColorScheme.fromSeed(seedColor: brand, brightness: brightness).copyWith(primary: brand, onPrimary: onColorFor(brand));
}

/// The chat's look. The defaults draw it like the messenger: the team's card on a
/// light page, the user's bubbles on the faint brand colour, the team's on white
/// cards under the speaker's name, with a tail on the speaker's side, and a white
/// composer with a near-black "Send" button.
class Agent44ChatStyle {
  const Agent44ChatStyle({
    this.bubbleRadius = 20,
    this.tailRadius = 6,
    @Deprecated('The chat no longer has a brand-colour header, so this does nothing.') this.headerGradient = true,
    this.showTeamAvatars = true,
    this.userBubbleColor,
    this.teamBubbleColor,
  });

  /// Corner radius of message bubbles.
  final double bubbleRadius;

  /// Radius of the corner next to the speaker (the bubble's tail).
  final double tailRadius;

  /// Shaded the old brand-colour header. The chat's header is now a card on the page.
  @Deprecated('The chat no longer has a brand-colour header, so this does nothing.')
  final bool headerGradient;

  /// Show up to three teammates' faces over the greeting of a new conversation.
  final bool showTeamAvatars;

  /// The user's bubbles. Default: the brand colour, faint, with dark text.
  final Color? userBubbleColor;

  /// The team's and AI agent's bubbles. Default: white (a dark grey in dark mode),
  /// with a hairline border.
  final Color? teamBubbleColor;
}

/// `#2f6bff` → Color, or null.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  if (match == null) return null;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}
