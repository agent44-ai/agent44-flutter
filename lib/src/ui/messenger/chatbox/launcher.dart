import '../../../agent44.dart';
import '../../../models/messenger.dart';
import '../../material.dart';
import '../../material_fallback.dart';
import '../../motion.dart';
import '../../sdk_theme.dart';
import '../../horizon.dart';
import '../../strings.dart';

/// The round chat button in the corner of the app: the brand colour, an unread
/// badge, and a tap opens the chat ([Agent44.openChat]).
///
/// Hidden while the SDK is off because [Agent44.configure] failed in a release build.
///
/// ```dart
/// Scaffold(
///   floatingActionButton: const Agent44Launcher(),
///   floatingActionButtonLocation: Agent44Launcher.onLeft
///       ? FloatingActionButtonLocation.startFloat
///       : FloatingActionButtonLocation.endFloat,
///   …
/// )
/// ```
///
/// That works whichever Material your app imports. In an app on package:flutter/material.dart,
/// [location] is the same thing in one line.
class Agent44Launcher extends StatelessWidget {
  const Agent44Launcher({super.key, this.color, this.icon, this.size = 60, this.onPressed});

  /// Default: the brand colour from [Agent44Theme.brandColor] or the dashboard.
  final Color? color;

  /// Default: the AI agent's eyes ([HorizonEyes]), blinking now and then.
  final IconData? icon;
  final double size;

  /// Default: [Agent44.openChat].
  final VoidCallback? onPressed;

  /// Whether the dashboard put the launcher bottom left (Design studio › Messenger), once the
  /// settings have loaded; false (bottom right) until then.
  ///
  /// A plain bool, so apps on package:material_ui, whose Scaffold takes its own
  /// FloatingActionButtonLocation type rather than [location]'s, can pick the corner with it.
  static bool get onLeft => Agent44.settings.value?.position == LauncherPosition.left;

  /// The corner set in Design studio › Messenger (left or right), once the settings have
  /// loaded; bottom right until then. Flutter's own Material type: apps on package:material_ui
  /// use [onLeft] instead.
  static FloatingActionButtonLocation get location => Agent44.settings.value?.position == LauncherPosition.left
      ? FloatingActionButtonLocation.startFloat
      : FloatingActionButtonLocation.endFloat;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: agent44Disabled,
    builder: (context, disabled, _) => disabled
        ? const SizedBox.shrink()
        : ValueListenableBuilder<MessengerSettings?>(
            valueListenable: Agent44.settings,
            // The SDK's theme, not the app's: the badge and tooltip look as they do in the chat.
            // MaterialFallback: in an app built on package:material_ui, it sits in that library's tree.
            builder: (context, settings, _) => MaterialFallback(
              child: SdkTheme(
                data: Agent44.theme.resolve(context, workspaceBrandColor: settings?.brandColor),
                child: Builder(builder: _button),
              ),
            ),
          ),
  );

  Widget _button(BuildContext context) {
    final strings = Agent44.isConfigured ? Agent44.strings : const Agent44Strings();
    final background = color ?? Theme.of(context).colorScheme.primary;
    final foreground = background.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    // The badge's offset is physical: nudge it inwards from whichever side its corner is on.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ValueListenableBuilder<int>(
      valueListenable: Agent44.unreadCount,
      builder: (context, unread, _) => Semantics(
        button: true,
        label: unread > 0 ? '${strings.chatWithUs}, $unread' : null,
        child: Tooltip(
          message: strings.chatWithUs,
          child: Badge(
            isLabelVisible: unread > 0,
            // The badge pops in on the settle spring (M13).
            label: _BadgePop(child: Text(unread > 9 ? '9+' : '$unread')),
            offset: Offset(rtl ? 2 : -2, 2),
            // Presses to 0.94 and springs back (M14).
            child: Agent44Press(
              child: Material(
                color: background,
                shape: const CircleBorder(),
                elevation: 6,
                shadowColor: background.withValues(alpha: 0.5),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onPressed ?? () => Agent44.openChat(context),
                  child: SizedBox.square(
                    dimension: size,
                    child: Center(
                      child: icon == null
                          ? HorizonEyes(color: foreground, size: size * 0.47)
                          : Icon(icon, color: foreground, size: size * 0.45),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The unread count popping in from 0.6 on the settle spring, once, when it first shows.
class _BadgePop extends StatelessWidget {
  const _BadgePop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Agent44Motion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: Agent44Motion.settleDuration,
      curve: Agent44Motion.settle,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: child,
    );
  }
}
