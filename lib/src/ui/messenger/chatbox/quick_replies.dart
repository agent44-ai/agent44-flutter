import '../../../models/message_content.dart';
import '../../material.dart';
import '../../motion.dart';
import '../messenger_style.dart';

/// A question's choices as chips over the message box (a picker with
/// [PickerStyle.quickReplies]): shown for the newest message only, until it's answered.
/// A tap sends the choice's label as the user's message; typing works too.
class QuickReplies extends StatelessWidget {
  const QuickReplies({super.key, required this.picker, required this.onChoose});

  final PickerContent picker;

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
                  child: Agent44Press(
                    scale: 0.97,
                    enabled: onChoose != null,
                    child: _Chip(
                      label: [if (choice.icon != null) choice.icon!, choice.label].join(' '),
                      onPressed: onChoose == null ? null : () => onChoose!(choice),
                      palette: palette,
                      style: theme.textTheme.labelLarge,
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

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onPressed, required this.palette, required this.style});

  final String label;
  final VoidCallback? onPressed;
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
                  color: onPressed == null ? palette.muted : palette.text,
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
