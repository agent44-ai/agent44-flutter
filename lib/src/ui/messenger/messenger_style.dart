import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:url_launcher/url_launcher.dart';

import '../../core/links.dart' show poweredByUrl;
import '../../models/messenger.dart';
import '../common.dart' show WebPageScope, decodeSize, pageBackground;
import '../glyphs.dart';
import '../motion.dart';
import '../material.dart';
import '../scope.dart';
import '../../theme/contrast.dart';
import '../strings.dart';

/// The colours of the messenger's tabs (home, messages, help, updates): neutral greys
/// around white cards, near-black text and buttons, and the brand colour for accents.
///
/// The brand colour is the customer's, so it can be anything: as a fill or accent
/// ([brand]) it's used as set, but as text or icons ([brandText], [onBrandTint]) it's
/// darkened (lightened in dark mode), keeping its hue, until it reads at 4.5:1.
///
/// With the SDK's own theme the greys are fixed, so the brand colour doesn't tint
/// them. A theme given in [Agent44Theme.light] or [Agent44Theme.dark] is used as given.
class MessengerPalette {
  const MessengerPalette({
    required this.page,
    required this.card,
    required this.border,
    required this.divider,
    required this.text,
    required this.muted,
    required this.strong,
    required this.onStrong,
    required this.chip,
    required this.brand,
    required this.brandText,
    required this.brandTint,
    required this.onBrandTint,
  });

  /// Behind everything.
  final Color page;

  /// Cards and the bottom navigation.
  final Color card;
  final Color border;

  /// Between the rows of a card.
  final Color divider;
  final Color text;

  /// Section labels, times, descriptions and icons.
  final Color muted;

  /// The main button ("Send us a message") and the selected filter chip.
  final Color strong;
  final Color onStrong;

  /// The close button and neutral labels.
  final Color chip;

  /// The brand colour for fills and accents: dots, the gradient, borders, progress bars.
  final Color brand;

  /// The brand colour for text and icons on the page or a card (the selected tab):
  /// [brand], darkened or lightened until it reads at 4.5:1 on both.
  final Color brandText;

  /// The brand colour, faint: behind the conversations' icon and the "New" label.
  final Color brandTint;

  /// Text and icons on [brandTint] (the Online pill, "New" labels, search highlights,
  /// the selected rail item), at 4.5:1 or more.
  final Color onBrandTint;

  static MessengerPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final sdkTheme = Agent44Scope.maybeOf(context)?.theme;
    final custom = dark ? sdkTheme?.dark != null : sdkTheme?.light != null;
    final brand = scheme.primary;
    if (custom) {
      return MessengerPalette(
        page: dark ? scheme.surface : scheme.surfaceContainerLow,
        card: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
        border: scheme.outlineVariant,
        divider: scheme.outlineVariant.withValues(alpha: 0.6),
        text: scheme.onSurface,
        muted: scheme.onSurfaceVariant,
        strong: scheme.onSurface,
        onStrong: scheme.surface,
        chip: scheme.surfaceContainerHighest,
        brand: brand,
        brandText: brand,
        brandTint: scheme.primaryContainer,
        onBrandTint: scheme.onPrimaryContainer,
      );
    }
    if (dark) {
      const card = Color(0xFF1A1D22);
      final lifted = _lift(brand);
      final tint = Color.alphaBlend(brand.withValues(alpha: 0.24), card);
      return MessengerPalette(
        page: const Color(0xFF0F1114),
        card: card,
        border: const Color(0xFF2A2E35),
        divider: const Color(0xFF24282E),
        text: const Color(0xFFF3F4F6),
        muted: const Color(0xFF9AA1AD),
        strong: const Color(0xFFF3F4F6),
        onStrong: const Color(0xFF14161A),
        chip: const Color(0xFF2A2E35),
        brand: lifted,
        // The card is lighter than the page, so reading on it means reading on both.
        brandText: readableOn(lifted, card),
        brandTint: tint,
        onBrandTint: readableOn(Color.lerp(brand, Colors.white, 0.55)!, tint),
      );
    }
    const page = Color(0xFFF3F4F6);
    final tint = Color.alphaBlend(brand.withValues(alpha: 0.14), Colors.white);
    return MessengerPalette(
      page: page,
      card: Colors.white,
      border: const Color(0xFFE4E6EA),
      divider: const Color(0xFFEEF0F3),
      text: const Color(0xFF14161A),
      muted: const Color(0xFF5B6270),
      strong: const Color(0xFF14161A),
      onStrong: Colors.white,
      chip: const Color(0xFFE6E8EC),
      brand: brand,
      // The page is darker than the white cards, so reading on it means reading on both.
      brandText: readableOn(brand, page),
      brandTint: tint,
      onBrandTint: readableOn(Color.lerp(brand, Colors.black, 0.25)!, tint),
    );
  }

  /// A dark brand colour, lightened enough to read on the dark page.
  static Color _lift(Color color) {
    final hsl = HSLColor.fromColor(color);
    return hsl.lightness < 0.45 ? hsl.withLightness(0.55).toColor() : color;
  }

  /// Dark status-bar icons on a light page, light ones on a dark page.
  /// The status bar's icons for the page, over no scrim: the backdrop runs on under the status bar
  /// (Android's default translucent scrim showed as a grey strip above the screens).
  SystemUiOverlayStyle get overlay =>
      (ThemeData.estimateBrightnessForColor(page) == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: const Color(0x00000000),
      );
}

/// How the messenger lays out its content: [compact] on phones, [wide] beside the
/// navigation rail on tablets. The messenger sets it with [MessengerLayoutScope];
/// screens opened on their own are [compact].
@immutable
class MessengerLayout {
  const MessengerLayout._({required this.wide, required this.maxWidth, required this.gutter});

  static const compact = MessengerLayout._(wide: false, maxWidth: 600, gutter: 20);
  static const expanded = MessengerLayout._(wide: true, maxWidth: 960, gutter: 32);

  /// Beside the navigation rail, with the home in two columns.
  final bool wide;

  /// The widest the content gets: wider screens centre it.
  final double maxWidth;

  /// The space at each side of the content.
  final double gutter;

  static MessengerLayout of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MessengerLayoutScope>()?.layout ?? compact;
}

/// Sets the [MessengerLayout] below it.
class MessengerLayoutScope extends InheritedWidget {
  const MessengerLayoutScope({super.key, required this.layout, required super.child});
  final MessengerLayout layout;

  @override
  bool updateShouldNotify(MessengerLayoutScope oldWidget) => layout != oldWidget.layout;
}

/// [child] centred, as wide as the space it's in but no wider than the
/// [MessengerLayout]'s maximum.
class MessengerColumn extends StatelessWidget {
  const MessengerColumn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final maxWidth = MessengerLayout.of(context).maxWidth;
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: SizedBox(width: math.min(constraints.maxWidth, maxWidth), child: child),
      ),
    );
  }
}

/// A tab's large title ("Messages", "Help"…) with the close button at the end.
class MessengerTitleBar extends StatelessWidget {
  const MessengerTitleBar({super.key, required this.title, this.back = false});
  final String title;

  /// A screen pushed from another SDK screen: a back arrow before the title, no close button.
  final bool back;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(MessengerLayout.of(context).gutter, 12, MessengerLayout.of(context).gutter, 0),
      // At least as high as the close button; large text makes it taller.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            if (back) ...[const MessengerBackButton(), const SizedBox(width: 12)],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: palette.text,
                    fontSize: 28,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.56,
                  ),
                ),
              ),
            ),
            if (!back) const MessengerCloseButton(),
          ],
        ),
      ),
    );
  }
}

/// A grey round back arrow (pointing to the start edge), for screens pushed from another SDK screen.
class MessengerBackButton extends StatelessWidget {
  const MessengerBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Navigator.of(context).canPop()) return const SizedBox.shrink();
    final palette = MessengerPalette.of(context);
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        style: IconButton.styleFrom(backgroundColor: palette.chip, foregroundColor: palette.text, shape: const CircleBorder()),
        // The chevron points to the end edge: turned round, it points back (left, or right in RTL).
        icon: Transform.flip(flipX: Directionality.of(context) == TextDirection.ltr, child: const GlyphIcon(Glyphs.chevronRight, size: 20)),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// A grey round button that closes the messenger (or goes back from a screen it
/// opened). Nothing when there's nowhere to go back to. In a wide browser window
/// ([WebPageScope]) it stands aside for the one in the window's corner.
class MessengerCloseButton extends StatefulWidget {
  const MessengerCloseButton({super.key});

  @override
  State<MessengerCloseButton> createState() => _MessengerCloseButtonState();
}

class _MessengerCloseButtonState extends State<MessengerCloseButton> {
  /// The window this button counted itself in with.
  WebPageScope? _counted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = WebPageScope.maybeOf(context);
    final wanted = scope != null && Navigator.of(context).canPop() ? scope : null;
    if (wanted?.countCloseButton == _counted?.countCloseButton) return;
    _counted?.countCloseButton(-1);
    wanted?.countCloseButton(1);
    _counted = wanted;
  }

  @override
  void dispose() {
    _counted?.countCloseButton(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_counted != null || WebPageScope.maybeOf(context) != null) return const SizedBox.shrink();
    if (!Navigator.of(context).canPop()) return const SizedBox.shrink();
    final palette = MessengerPalette.of(context);
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: Agent44Scope.maybeOf(context)?.strings.close ?? MaterialLocalizations.of(context).closeButtonTooltip,
        style: IconButton.styleFrom(backgroundColor: palette.chip, foregroundColor: palette.text, shape: const CircleBorder()),
        icon: const GlyphIcon(Glyphs.close, size: 20),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// A white round button with [glyph], labelled [tooltip]: the chat's header buttons.
class MessengerRoundButton extends StatelessWidget {
  const MessengerRoundButton({super.key, required this.glyph, required this.tooltip, required this.onPressed});
  final Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(backgroundColor: palette.card, foregroundColor: palette.text, shape: const CircleBorder()),
        icon: GlyphIcon(glyph, size: 20),
        onPressed: onPressed,
      ),
    );
  }
}

/// The small grey label over a section ("Recent message", "Popular articles"…).
class MessengerSectionLabel extends StatelessWidget {
  const MessengerSectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        // A second line at large text sizes, so the label isn't cut to a word or two.
        maxLines: MediaQuery.textScalerOf(context).scale(13) > 13 * 1.3 ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: MessengerPalette.of(context).muted,
          fontSize: 13,
          height: 18 / 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
  );
}

/// A [MessengerSectionLabel] over [child].
class MessengerSection extends StatelessWidget {
  const MessengerSection({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [MessengerSectionLabel(label), child]);
}

/// A white card with a hairline border, holding [children] with a divider between them.
class MessengerCard extends StatelessWidget {
  const MessengerCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: palette.border),
    );
    return Material(
      color: palette.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, thickness: 1, color: palette.divider), children[i]],
        ],
      ),
    );
  }
}

/// One row of a [MessengerCard]: an optional [icon], a title, and a chevron (or
/// [trailing]).
class MessengerRow extends StatelessWidget {
  const MessengerRow({super.key, this.icon, this.iconColor, required this.title, this.subtitle, this.trailing, required this.onTap});
  final Glyph? icon;

  /// The icon's colour. Default: grey.
  final Color? iconColor;
  final String title;
  final String? subtitle;

  /// What's at the end of the row. Default: a chevron.
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (icon != null) ...[GlyphIcon(icon!, size: 20, color: iconColor ?? palette.muted), const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w500),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                trailing ?? MessengerChevron(color: palette.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ›, pointing the reading direction's way.
class MessengerChevron extends StatelessWidget {
  const MessengerChevron({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) => GlyphIcon(Glyphs.chevronRight, size: 18, color: color ?? MessengerPalette.of(context).muted);
}

/// A square of the faint brand colour with a speech bubble: a conversation's icon.
class ConversationIcon extends StatelessWidget {
  const ConversationIcon({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: palette.brandTint, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Center(
          child: GlyphIcon(Glyphs.chat, size: size * 0.5, color: palette.onBrandTint, strokeWidth: 2),
        ),
      ),
    );
  }
}

/// The near-black button: [label] with a paper plane at the end. [expand] fills the
/// width; otherwise it's a pill sized to its label.
class MessengerSendButton extends StatelessWidget {
  const MessengerSendButton({super.key, required this.label, required this.onPressed, this.expand = true});
  final String label;
  final VoidCallback onPressed;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    const plane = GlyphIcon(Glyphs.send, size: 20);
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: palette.strong,
        foregroundColor: palette.onStrong,
        minimumSize: Size(expand ? double.infinity : 0, expand ? 52 : 48),
        padding: EdgeInsets.symmetric(horizontal: expand ? 18 : 22),
        shape: expand ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)) : const StadiumBorder(),
        textStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      child: expand
          ? Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 12),
                plane,
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: text),
                const SizedBox(width: 10),
                plane,
              ],
            ),
    );
  }
}

/// "Powered by agent44", linking to agent44.ai in the browser ([poweredByUrl]). [small] fits it under a card that's
/// short on room (the chat message on phones).
class PoweredByAgent44 extends StatelessWidget {
  const PoweredByAgent44({super.key, this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final poweredBy = Agent44Scope.of(context).strings.poweredBy;
    final mark = small ? 12.0 : 16.0;
    return Center(
      heightFactor: 1,
      child: Semantics(
        link: true,
        label: '$poweredBy agent44',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => launchUrl(poweredByUrl, mode: LaunchMode.externalApplication).ignore(),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: small ? 4 : 6),
            // Wraps under large text, the logo going under "Powered by".
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: small ? 6 : 8,
              children: [
                Text(
                  poweredBy,
                  style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted.withValues(alpha: 0.85), fontSize: small ? 11.5 : null),
                ),
                // The logo (mark, then name) reads left to right in every language.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomPaint(
                        size: Size.square(mark),
                        painter: AgentMarkPainter(
                          palette.muted,
                          theme.brightness == Brightness.dark ? const Color(0xFF6B95FF) : const Color(0xFF2F6BFF),
                        ),
                      ),
                      SizedBox(width: small ? 4 : 5),
                      Text(
                        'agent44',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: small ? 13 : null,
                          color: palette.muted,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          height: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// agent44's mark, the open 4: eight dots on a 4×4 grid, the one at the end of the
/// crossbar in the [accent] colour. Same geometry as the brand's `logo.tsx`.
class AgentMarkPainter extends CustomPainter {
  AgentMarkPainter(this.color, this.accent);
  final Color color;
  final Color accent;

  /// Dot centres as (column, row), 0 to 3.
  static const _dots = [(2, 0), (1, 1), (2, 1), (0, 2), (1, 2), (2, 2), (2, 3)];
  static const _accentDot = (3, 2);

  @override
  void paint(Canvas canvas, Size size) {
    // In the brand's 104-unit box the dots sit 28 apart, 10 from the edge, radius 10.
    final unit = size.width / 104;
    Offset at((int, int) dot) => Offset((10 + dot.$1 * 28) * unit, (10 + dot.$2 * 28) * unit);
    final paint = Paint()..color = color;
    for (final dot in _dots) {
      canvas.drawCircle(at(dot), 10 * unit, paint);
    }
    canvas.drawCircle(at(_accentDot), 10 * unit, paint..color = accent);
  }

  @override
  bool shouldRepaint(AgentMarkPainter oldDelegate) => oldDelegate.color != color || oldDelegate.accent != accent;
}

/// "10 Nov", or "10 Nov 2025" for another year.
String dayDate(DateTime time, Agent44Strings strings, {DateTime? now}) {
  final local = time.toLocal();
  final current = now ?? DateTime.now();
  return strings.shortDate(local.day, local.month, year: local.year == current.year ? null : local.year);
}

/// The workspace's logo, else the first letter of its name (or a dot) on the brand
/// colour.
class MessengerLogoTile extends StatelessWidget {
  const MessengerLogoTile({super.key, required this.settings, this.size = 36});
  final MessengerSettings settings;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = settings.name.trim();
    final letter = RegExp(r'[\p{L}\p{N}]', unicode: true).firstMatch(name)?.group(0);
    final initial = Center(
      child: letter == null
          ? Container(
              width: size / 3,
              height: size / 3,
              decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.onPrimary),
            )
          : Text(
              letter.toUpperCase(),
              // Drawn like an icon: the tile's size is fixed, so its letter is too.
              textScaler: TextScaler.noScaling,
              style: TextStyle(color: scheme.onPrimary, fontSize: size * 0.47, fontWeight: FontWeight.w700),
            ),
    );
    final logo = settings.logoUrl;
    final radius = size * 0.28;
    final chip = MessengerPalette.of(context).chip;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: logo == null ? scheme.primary : null, borderRadius: BorderRadius.circular(radius)),
        child: logo == null
            ? initial
            : Image.network(
                logo,
                fit: BoxFit.cover,
                cacheWidth: decodeSize(context, size),
                // While the logo loads: a pulsing placeholder, never a solid square; then it fades in (M12).
                frameBuilder: (context, child, frame, synchronous) {
                  if (synchronous) return ColoredBox(color: chip, child: child);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (frame == null) Agent44Skeleton(color: chip, width: size, height: size, radius: radius),
                      AnimatedOpacity(
                        key: const ValueKey('logo'),
                        opacity: frame == null ? 0 : 1,
                        duration: Agent44Motion.reduced(context) ? Agent44Motion.micro : Agent44Motion.short,
                        curve: Agent44Motion.enter,
                        child: ColoredBox(color: chip, child: child),
                      ),
                    ],
                  );
                },
                errorBuilder: (_, _, _) => ColoredBox(color: scheme.primary, child: initial),
              ),
      ),
    );
  }
}

/// The backdrop every SDK screen sits on, as on the messenger's home: the page colour,
/// then [BrandGradient] and [BrandDots] spreading from the top end corner, under
/// [child].
///
/// Put it outside the screen's `SafeArea`, so it runs on behind the status bar. A
/// screen with an app bar wraps its whole `Scaffold` in it and gives the scaffold and
/// the app bar a transparent background ([BrandBackdrop.appBar] does the latter).
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key, required this.child});

  final Widget child;

  /// How tall the gradient and dots are: taller than the gradient's reach, so it fades
  /// out before their bottom edge.
  static const double height = 440;

  /// An app bar that lets the backdrop show through, in the messenger's colours.
  static AppBar appBar(BuildContext context, {Widget? title, List<Widget>? actions}) {
    final palette = MessengerPalette.of(context);
    return AppBar(
      backgroundColor: Colors.transparent,
      foregroundColor: palette.text,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: palette.overlay,
      title: title,
      actions: actions,
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: pageBackground(context),
    child: Stack(
      fit: StackFit.expand,
      children: [
        const Positioned(left: 0, top: 0, right: 0, height: height, child: BrandGradient()),
        const Positioned(left: 0, top: 0, right: 0, height: height, child: BrandDots()),
        child,
      ],
    ),
  );
}

/// A soft wash of the brand colour (the dashboard's, or `Agent44Theme.brandColor`)
/// spreading from the top end corner (the right, or the left in right-to-left
/// languages) and fading out within [reach] of it.
///
/// Placed behind the messenger's home, the chat and the in-app messages. Give it at
/// least [reach] of height when it doesn't fill the screen, so it fades out before its
/// bottom edge.
class BrandGradient extends StatelessWidget {
  const BrandGradient({super.key, this.reach = 420});

  /// How far from the corner the colour reaches, at most: never further than the
  /// longest side.
  final double reach;

  @override
  Widget build(BuildContext context) {
    // In a wide browser window the window draws it, across its whole width.
    if (WebPageScope.maybeOf(context) != null) return const SizedBox.shrink();
    final palette = MessengerPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _BrandGradientPainter(
              palette.brand.withValues(alpha: dark ? 0.24 : 0.2),
              reach,
              Directionality.maybeOf(context) ?? TextDirection.ltr,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandGradientPainter extends CustomPainter {
  _BrandGradientPainter(this.color, this.reach, this.direction);
  final Color color;
  final double reach;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final radius = math.min(size.longestSide, reach);
    final alpha = color.a;
    // Strong in the corner, then a long, soft tail.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: AlignmentDirectional.topEnd,
          radius: radius / size.shortestSide,
          colors: [
            color,
            color.withValues(alpha: alpha * 0.55),
            color.withValues(alpha: alpha * 0.18),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.3, 0.65, 1],
        ).createShader(rect, textDirection: direction),
    );
  }

  @override
  bool shouldRepaint(_BrandGradientPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.reach != reach || oldDelegate.direction != direction;
}

/// Dots of the brand colour scattered on a 12pt grid, fading out from the top end
/// corner (the right, or the left in right-to-left languages), and twinkling: each
/// grid of the scatter fades to a quarter of itself and back on its own beat, so it
/// shimmers without moving. Still when the platform asks for reduced motion
/// (`MediaQuery.disableAnimations`). Drawn over [BrandGradient] on the messenger's
/// home, the chat and chat messages.
///
/// The same pattern and beats as the dashboard's `brandDotLayers()` (agent44-nextjs,
/// `lib/engagement/sdk-look.ts`), which draws its preview and the web messenger:
/// change both.
class BrandDots extends StatefulWidget {
  const BrandDots({super.key});

  /// Whether the dots twinkle. The SDK's own tests and screenshots turn it off
  /// (test/flutter_test_config.dart, tool/screenshots): an endless animation never
  /// lets `pumpAndSettle` settle. Not part of the public API (lib/src).
  static bool animate = true;

  @override
  State<BrandDots> createState() => _BrandDotsState();
}

class _BrandDotsState extends State<BrandDots> with TickerProviderStateMixin {
  /// One controller per twinkling layer, in [_dotLayers]' order; null while still.
  List<AnimationController>? _controllers;
  List<Animation<double>>? _opacities;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moving = BrandDots.animate && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (moving && _controllers == null) {
      final controllers = [
        for (final layer in _dotLayers)
          if (layer.twinkle case final beat?) _start(beat),
      ];
      _controllers = controllers;
      final fade = Tween<double>(begin: 1, end: _twinkleLow).chain(CurveTween(curve: Curves.easeInOut));
      _opacities = [for (final controller in controllers) controller.drive(fade)];
    } else if (!moving && _controllers != null) {
      _stop();
    }
  }

  /// A beat already [delay] seconds into its first fade, like the web's negative
  /// `animation-delay`, so the screen opens mid-twinkle.
  AnimationController _start(({double seconds, double delay}) beat) {
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (beat.seconds * 1000).round()),
    );
    controller.value = beat.delay / beat.seconds;
    controller.repeat(reverse: true);
    return controller;
  }

  void _stop() {
    for (final controller in _controllers ?? const <AnimationController>[]) {
      controller.dispose();
    }
    _controllers = null;
    _opacities = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // In a wide browser window the window draws them, across its whole width.
    if (WebPageScope.maybeOf(context) != null) return const SizedBox.shrink();
    final palette = MessengerPalette.of(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    Widget paint(List<_DotLayer> layers) => RepaintBoundary(
      child: CustomPaint(size: Size.infinite, painter: _BrandDotsPainter(palette.brand, direction, layers)),
    );
    final opacities = _opacities;
    final Widget dots;
    if (opacities == null) {
      dots = paint(_dotLayers);
    } else {
      // Each layer is painted once and faded by the compositor: no repaint per frame.
      var next = 0;
      dots = Stack(
        fit: StackFit.expand,
        children: [
          for (final layer in _dotLayers)
            layer.twinkle == null ? paint([layer]) : FadeTransition(opacity: opacities[next++], child: paint([layer])),
        ],
      );
    }
    return IgnorePointer(child: ExcludeSemantics(child: dots));
  }
}

typedef _DotLayer = ({double dx, double dy, double width, double height, double alpha, ({double seconds, double delay})? twinkle});

/// How faint a twinkling layer gets, as a share of its own opacity (the web's
/// `TWINKLE_LOW`).
const double _twinkleLow = 0.25;

/// Each layer of [BrandDots]: where its grid starts, the size of a cell, its dots'
/// opacity and its twinkle (seconds per fade, and how far into its first fade it
/// starts). Overlapping grids of different sizes make an uneven scatter, over a faint
/// even grid that stays still.
const List<_DotLayer> _dotLayers = [
  (dx: 0.0, dy: 0.0, width: 24.0, height: 36.0, alpha: 0.3, twinkle: (seconds: 3.2, delay: 0.4)),
  (dx: 12.0, dy: 12.0, width: 36.0, height: 24.0, alpha: 0.3, twinkle: (seconds: 4.1, delay: 2.3)),
  (dx: 24.0, dy: 24.0, width: 36.0, height: 60.0, alpha: 0.3, twinkle: (seconds: 3.6, delay: 1.2)),
  (dx: 12.0, dy: 0.0, width: 60.0, height: 36.0, alpha: 0.3, twinkle: (seconds: 4.6, delay: 3.1)),
  (dx: 36.0, dy: 12.0, width: 48.0, height: 84.0, alpha: 0.3, twinkle: (seconds: 3.9, delay: 0.9)),
  (dx: 0.0, dy: 36.0, width: 84.0, height: 60.0, alpha: 0.3, twinkle: (seconds: 5.0, delay: 2.7)),
  (dx: 48.0, dy: 48.0, width: 60.0, height: 84.0, alpha: 0.3, twinkle: (seconds: 4.3, delay: 1.8)),
  (dx: 0.0, dy: 0.0, width: 12.0, height: 12.0, alpha: 0.16, twinkle: null),
];

class _BrandDotsPainter extends CustomPainter {
  _BrandDotsPainter(this.color, this.direction, this.layers);
  final Color color;
  final TextDirection direction;
  final List<_DotLayer> layers;

  /// A dot sits 6pt into its cell.
  static const double _inset = 6;
  static const double _radius = 1.4;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Fully drawn in the corner, gone at 80% of the way to the opposite one.
    final fade = 0.8 * math.sqrt(size.width * size.width + size.height * size.height);
    final rtl = direction == TextDirection.rtl;
    final paint = Paint()..isAntiAlias = true;
    for (final layer in layers) {
      for (var y = layer.dy + _inset; y < size.height + _radius; y += layer.height) {
        for (var x = layer.dx + _inset; x < size.width + _radius; x += layer.width) {
          // Distance from the top end corner, measured from the top right in left-to-right.
          final fromEnd = size.width - x;
          final strength = 1 - math.sqrt(fromEnd * fromEnd + y * y) / fade;
          if (strength <= 0) continue;
          paint.color = color.withValues(alpha: color.a * layer.alpha * strength);
          canvas.drawCircle(Offset(rtl ? size.width - x : x, y), _radius, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BrandDotsPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.direction != direction || !identical(oldDelegate.layers, layers);
}
