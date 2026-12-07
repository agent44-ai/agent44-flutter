import 'package:flutter/foundation.dart' show kDebugMode;

import '../core/exceptions.dart';
import '../core/platform.dart';
import 'glyphs.dart';
import 'material.dart';
import 'messenger/messenger_style.dart' show MessengerPalette;
import 'motion.dart';
import 'scope.dart';
import 'strings.dart';

/// Loads [load] and builds [builder] with the result, with loading, error and retry states.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder, this.empty});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T value, Future<void> Function() reload) builder;

  /// Shown instead of [builder] when it returns true for the value.
  final bool Function(T value)? empty;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.load();

  Future<void> _reload() async {
    final next = widget.load();
    setState(() {
      _future = next;
    });
    await next.then((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) return ErrorView(error: snapshot.error!, onRetry: _reload);
      if (!snapshot.hasData) return const LoadingView();
      return widget.builder(context, snapshot.data as T, _reload);
    },
  );
}

/// In place of a screen when the app's public SDK key is missing, malformed or refused:
/// what's wrong and, in debug builds, how to get a key. Release builds say only that
/// support isn't available, since the steps are for the app's developers.
///
/// Needs no [Agent44Scope]: it shows when the SDK couldn't start.
class KeySetupView extends StatelessWidget {
  const KeySetupView({super.key, required this.problem, this.strings});

  /// What's wrong with the key, for developers (English, like the SDK's logs).
  final String problem;

  /// The text to show; else the [Agent44Scope]'s, else English.
  final Agent44Strings? strings;

  /// How to get a key: the same steps in every SDK, for developers.
  static List<String> get steps => const Agent44Strings().keySetupSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final strings = this.strings ?? Agent44Scope.maybeOf(context)?.strings ?? const Agent44Strings();
    final steps = strings.keySetupSteps;
    if (!kDebugMode) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlyphIcon(Glyphs.cloudOff, size: 40, color: theme.colorScheme.outline, strokeWidth: 1.6),
              const SizedBox(height: 12),
              Text(strings.supportUnavailable, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                GlyphIcon(Glyphs.cloudOff, size: 40, color: theme.colorScheme.error, strokeWidth: 1.6),
                const SizedBox(height: 16),
                Text(strings.keySetupTitle, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(problem, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
                const SizedBox(height: 20),
                Text(strings.keySetupHowTo, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final (i, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text('${i + 1}.', style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                        ),
                        Expanded(child: Text(step, style: theme.textTheme.bodyMedium)),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Text(strings.keySetupDebugOnly, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A first load (docs/sdk/motion.md, M12): a card of rows shaped like a list, shown only
/// after 300 ms and pulsing, never a spinner. Says "Loading" to screen readers.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final block = theme.colorScheme.onSurface.withValues(alpha: 0.08);
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Agent44Skeleton(color: block, width: 160, height: 24, radius: 8),
            const SizedBox(height: 16),
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Agent44Skeleton(color: block, width: 36, height: 36, radius: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FractionallySizedBox(widthFactor: 0.6, child: Agent44Skeleton(color: block)),
                          const SizedBox(height: 8),
                          FractionallySizedBox(widthFactor: 0.85, child: Agent44Skeleton(color: block)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    if (error is Agent44Exception && error.isInvalidKey) {
      return KeySetupView(problem: 'agent44 refused the public SDK key: ${error.message}.');
    }
    final scope = Agent44Scope.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(Glyphs.cloudOff, size: 40, color: Theme.of(context).colorScheme.outline, strokeWidth: 1.6),
            const SizedBox(height: 12),
            Text(scope.describe(error), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            if (onRetry != null) ...[const SizedBox(height: 16), FilledButton.tonal(onPressed: onRetry, child: Text(scope.strings.retry))],
          ],
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, this.icon, this.glyph, required this.message, this.action}) : assert(icon != null || glyph != null);

  final IconData? icon;

  /// Shown instead of [icon].
  final Glyph? glyph;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (glyph != null)
            GlyphIcon(glyph!, size: 40, color: Theme.of(context).colorScheme.outline, strokeWidth: 1.6)
          else
            Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

/// A round avatar from a URL, else the name's initial.
class Avatar extends StatelessWidget {
  const Avatar({super.key, this.url, required this.name, this.size = 32});

  final String? url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = Text(
      name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
      style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
    );
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: scheme.primaryContainer,
        foregroundImage: url == null ? null : NetworkImage(url!),
        // An expired or broken link leaves the initial showing, without reporting to FlutterError.
        onForegroundImageError: url == null ? null : (_, _) {},
        child: initial,
      ),
    );
  }
}

/// [logical] pixels in physical pixels, to decode a network image at the size it's shown
/// (as `cacheWidth` or `cacheHeight`) rather than at full resolution.
int decodeSize(BuildContext context, double logical) => (logical * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1)).ceil();

/// Emoji and what joins or modifies them: pictographs, flags and skin tones (U+1F000 to
/// U+1FAFF), symbols and dingbats, the presentation selector, the joiner, the keycap
/// and the tags of subdivision flags.
final _emoji = RegExp(
  r'[\u{1F000}-\u{1FAFF}\u{2300}-\u{23FF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{20E3}\u{E0020}-\u{E007F}]',
  unicode: true,
);

/// The workspace's [greeting] without emoji, which not every device's fonts draw, and
/// ending in "!" where the emoji ended it: "Hi there 👋" is "Hi there!".
/// [Agent44Strings.homeGreeting] when nothing is left.
String plainGreeting(String greeting, Agent44Strings strings) {
  final text = greeting
      .replaceAll(_emoji, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r' ([.,!?…:;])'), (m) => m[1]!)
      .trim();
  if (text.isEmpty) return strings.homeGreeting;
  return RegExp(r'[.!?…。！？]$').hasMatch(text) ? text : '$text!';
}

/// Whether the greeting gets the waving hand ([WavingHand]): it had 👋, or there's none
/// and [Agent44Strings.homeGreeting] stands in ("Hi there 👋" is the default).
bool greetingWaves(String greeting) => greeting.contains('\u{1F44B}') || greeting.replaceAll(_emoji, '').trim().isEmpty;

/// The workspace's greeting as [plainGreeting], with the waving hand after it when
/// [greetingWaves].
class GreetingText extends StatelessWidget {
  const GreetingText(this.greeting, {super.key, this.style, this.textAlign});
  final String greeting;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final text = plainGreeting(greeting, Agent44Scope.of(context).strings);
    if (!greetingWaves(greeting)) return Text(text, style: style, textAlign: textAlign);
    final size = (style?.fontSize ?? 22) * MediaQuery.textScalerOf(context).scale(1);
    return Text.rich(
      TextSpan(
        text: '$text ',
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: WavingHand(size: size),
          ),
        ],
      ),
      style: style,
      textAlign: textAlign,
    );
  }
}

/// A waving hand, the SDK's own drawing (assets/wave.svg), so it shows the same on every
/// device whatever its emoji font.
class WavingHand extends StatelessWidget {
  const WavingHand({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Image.asset('assets/wave.png', package: 'agent44', width: size, height: size, filterQuality: FilterQuality.medium),
  );
}

/// "2m", "3h", "Yesterday", "12 Mar", in [strings]' words.
String shortTime(DateTime time, Agent44Strings strings, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final local = time.toLocal();
  final diff = current.difference(local);
  if (diff.inMinutes < 1) return strings.justNow;
  if (diff.inHours < 1) return strings.minutesAgoLabel(diff.inMinutes);
  if (diff.inDays < 1 && local.day == current.day) return strings.hoursAgoLabel(diff.inHours);
  if (diff.inDays < 2) return strings.yesterday;
  return strings.shortDate(local.day, local.month, year: local.year == current.year ? null : local.year);
}

/// Whether the keyboard leaves too little room for a screen's top bar: it's up and the window
/// is short (a phone sideways). The chat and Ask AI then drop their top bar so the message box
/// and Send fit above the keyboard; it comes back when the keyboard closes.
bool keyboardCrowded(BuildContext context) => MediaQuery.viewInsetsOf(context).bottom > 0 && MediaQuery.sizeOf(context).height < 500;

/// An SDK screen in a wide browser window (a Flutter web build): held to a readable
/// width and centred, on the screen's page colour, as if the window were a phone's
/// width. On iOS and Android, and in narrow windows, [child] as it is.
class WebPageWidth extends StatelessWidget {
  const WebPageWidth({super.key, required this.child});
  final Widget child;

  /// The widest an SDK screen gets on the web.
  static const maxWidth = 640.0;

  @override
  Widget build(BuildContext context) {
    if (!isWebPlatform) return child;
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth + 48) return child;
    final palette = MessengerPalette.of(context);
    return ColoredBox(
      color: palette.page,
      child: Center(
        child: Container(
          width: maxWidth + 2,
          // A hairline each side, so the screen's own backdrop ends on an edge.
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: palette.border),
              end: BorderSide(color: palette.border),
            ),
          ),
          // Screens that size themselves from the window see the column instead.
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}
