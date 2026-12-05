import '../../../models/message_content.dart';
import '../../material.dart';
import '../../motion.dart';
import '../messenger_style.dart';

/// A question's choices as chips over the message box (a picker with
/// [PickerStyle.quickReplies]): shown for the newest message only, until it's answered.
/// A tap sends the choice's label as the user's message; typing works too.
class QuickReplies extends StatelessWidget {
  const QuickReplies({super.key, required this.picker, required this.onChoose, this.chosen});

  final PickerContent picker;

  /// The value of the chip that was tapped, while its answer is on its way: that chip
  /// stays as it is and the others fade out (docs/sdk/motion.md, M9).
  final String? chosen;

  /// Null while an answer is on its way: the chips can't be tapped.
  final void Function(PickerChoice choice)? onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: picker.text,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              // The chips rise in one after another, 30 ms apart (docs/sdk/motion.md, M9).
              for (final (i, choice) in picker.choices.indexed)
                Agent44Enter(
                  kind: Agent44EnterKind.chip,
                  delay: Agent44Motion.chipStagger * i,
                  child: _Leaving(
                    leaving: chosen != null && choice.value != chosen,
                    child: Agent44Press(
                      scale: 0.97,
                      enabled: onChoose != null,
                      child: _Chip(
                        label: [if (choice.icon != null) choice.icon!, choice.label].join(' '),
                        onPressed: onChoose == null ? null : () => onChoose!(choice),
                        chosen: choice.value == chosen,
                        palette: palette,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A chip that wasn't tapped fades out over `micro` and can't be tapped any more.
class _Leaving extends StatelessWidget {
  const _Leaving({required this.leaving, required this.child});

  final bool leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: leaving,
    child: ExcludeSemantics(
      excluding: leaving,
      child: AnimatedOpacity(opacity: leaving ? 0 : 1, duration: Agent44Motion.micro, curve: Agent44Motion.leave, child: child),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onPressed, required this.palette, required this.style, this.chosen = false});

  final String label;
  final VoidCallback? onPressed;

  /// The tapped chip keeps its look while its answer is sent.
  final bool chosen;
  final MessengerPalette palette;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(side: BorderSide(color: palette.brand.withValues(alpha: 0.45)));
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: palette.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: shape,
          child: ConstrainedBox(
            // 44 points to tap, whatever the label's size.
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(
                label,
                style: (style ?? const TextStyle()).copyWith(
                  // Ink on the card, like the picker's buttons: it reads in dark mode whatever the brand.
                  color: onPressed == null && !chosen ? palette.muted : palette.text,
                  fontSize: 14,
                  height: 20 / 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
