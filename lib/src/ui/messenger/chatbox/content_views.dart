import 'dart:async' show unawaited;

import 'package:flutter/semantics.dart' show SemanticsService;

import '../../../core/links.dart' show openContentLink;
import '../../../models/message_content.dart';
import '../../../theme/contrast.dart' show onColorFor;
import '../../common.dart' show decodeSize;
import '../../glyphs.dart';
import '../../material.dart';
import '../../material_fallback.dart';
import '../../scope.dart';
import '../../strings.dart';
import '../messenger_style.dart' show MessengerPalette;

/// Opens [url] outside the app, when it's a link the SDK opens ([Agent44Scope.openLink]).
void _open(BuildContext context, String url) => (Agent44Scope.maybeOf(context)?.openLink(url) ?? openContentLink(url, const {})).ignore();

/// The parts of [content] drawn under (or instead of) the bubble's text: a picker's
/// buttons, a field, a carousel, a GIF, a file or an audio clip. Text content draws
/// nothing here: it's the bubble's text.
class ContentView extends StatelessWidget {
  const ContentView({super.key, required this.content, this.onChoose, this.onSubmitField, this.onConfirm, this.busy = false});

  final MessageContent content;

  /// Called when the user picks a choice; null makes the picker read-only.
  final void Function(PickerContent picker, PickerChoice choice)? onChoose;

  /// Called when the user answers a field; null makes it read-only.
  final void Function(FieldContent field, String value)? onSubmitField;

  /// Called when the user taps Confirm (true) or Cancel (false) on a confirm card; null
  /// makes it read-only.
  final void Function(ConfirmContent card, bool confirm)? onConfirm;

  /// An answer is being sent: buttons are disabled.
  final bool busy;

  @override
  Widget build(BuildContext context) => switch (content) {
    final ConfirmContent card => ConfirmView(card: card, onDecide: busy ? null : onConfirm, busy: busy),
    TextContent() => const SizedBox.shrink(),
    final PickerContent picker => PickerView(picker: picker, onChoose: busy ? null : onChoose),
    final FieldContent field => FieldView(field: field, onSubmit: busy ? null : onSubmitField),
    final CarouselContent carousel => CarouselView(carousel: carousel),
    final AnimationContent animation => _AnimationView(animation: animation),
    final FileContent file => FileChip(name: file.name, glyph: Glyphs.document, onTap: () => _open(context, file.url)),
    final AudioContent audio => FileChip(
      name: audio.duration > 0 ? _duration(audio.duration) : Agent44Scope.of(context).strings.attachFile,
      glyph: Glyphs.play,
      onTap: () => _open(context, audio.url),
    ),
  };

  static String _duration(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// A picker's choices, one outlined button per line. Once one is chosen it's filled
/// and the others lock.
class PickerView extends StatelessWidget {
  const PickerView({super.key, required this.picker, this.onChoose});

  final PickerContent picker;
  final void Function(PickerContent picker, PickerChoice choice)? onChoose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = picker.selected;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final choice in picker.choices)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ChoiceButton(
                label: [if (choice.icon != null) choice.icon!, choice.label].join('  '),
                selected: choice.selected,
                dimmed: chosen != null && !choice.selected,
                onPressed: chosen != null || onChoose == null ? null : () => onChoose!(picker, choice),
                scheme: scheme,
              ),
            ),
        ],
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({required this.label, required this.selected, required this.dimmed, required this.onPressed, required this.scheme});

  final String label;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onPressed;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    final padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    if (selected) {
      return Semantics(
        selected: true,
        child: FilledButton(
          onPressed: null,
          style: FilledButton.styleFrom(
            shape: shape,
            padding: padding,
            disabledBackgroundColor: MessengerPalette.of(context).brand,
            disabledForegroundColor: onColorFor(MessengerPalette.of(context).brand),
            alignment: AlignmentDirectional.centerStart,
          ),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              const GlyphIcon(Glyphs.check, size: 18, strokeWidth: 2),
            ],
          ),
        ),
      );
    }
    final palette = MessengerPalette.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        shape: shape,
        padding: padding,
        alignment: AlignmentDirectional.centerStart,
        // The palette's ink and muted text on its card: 4.5:1 or more in light and dark,
        // whatever the brand colour (the border carries the brand).
        foregroundColor: palette.text,
        disabledForegroundColor: dimmed ? palette.muted : palette.text,
        side: BorderSide(color: dimmed ? palette.border : palette.brand.withValues(alpha: 0.5)),
        backgroundColor: palette.card,
      ),
      child: Text(label),
    );
  }
}

/// The AI agent asking the user to confirm an action: its title and details, then
/// Confirm and Cancel while it waits, or a line saying how it went.
class ConfirmView extends StatefulWidget {
  const ConfirmView({super.key, required this.card, this.onDecide, this.busy = false});

  final ConfirmContent card;
  final void Function(ConfirmContent card, bool confirm)? onDecide;

  /// The tap is on its way: the buttons stay, disabled.
  final bool busy;

  /// The line under the card for its status, or null while it waits for an answer.
  static String? outcomeFor(ConfirmContent card, Agent44Strings strings) => switch (card.status) {
    ConfirmStatus.waiting => card.isOpen() ? null : strings.confirmExpired,
    ConfirmStatus.confirmed => strings.confirmWorking,
    ConfirmStatus.done => strings.confirmDone,
    ConfirmStatus.failed => strings.confirmFailed,
    ConfirmStatus.cancelled => strings.confirmCancelled,
    ConfirmStatus.expired => strings.confirmExpired,
  };

  @override
  State<ConfirmView> createState() => _ConfirmViewState();
}

class _ConfirmViewState extends State<ConfirmView> {
  @override
  void didUpdateWidget(ConfirmView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Screen readers hear how it went when it changes, not for cards already in the
    // thread when it opens.
    final strings = Agent44Scope.of(context).strings;
    final before = ConfirmView.outcomeFor(oldWidget.card, strings);
    final now = ConfirmView.outcomeFor(widget.card, strings);
    if (now != null && now != before) {
      unawaited(SemanticsService.sendAnnouncement(View.of(context), now, Directionality.of(context)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final card = widget.card;
    final onDecide = widget.onDecide;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    final outcome = ConfirmView.outcomeFor(card, strings);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              card.title,
              style: TextStyle(color: palette.text, fontWeight: FontWeight.w600, fontSize: 15, height: 1.35),
            ),
          ),
          if (card.body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(card.body, style: TextStyle(color: palette.muted, fontSize: 14, height: 1.4)),
          ],
          const SizedBox(height: 12),
          if (outcome == null) ...[
            FilledButton(
              onPressed: onDecide == null ? null : () => onDecide(card, true),
              style: FilledButton.styleFrom(
                shape: shape,
                padding: padding,
                minimumSize: const Size.fromHeight(44),
                backgroundColor: palette.strong,
                foregroundColor: palette.onStrong,
                disabledBackgroundColor: palette.strong.withValues(alpha: 0.5),
                disabledForegroundColor: palette.onStrong,
              ),
              child: Text(card.confirmLabel),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onDecide == null ? null : () => onDecide(card, false),
              style: OutlinedButton.styleFrom(
                shape: shape,
                padding: padding,
                minimumSize: const Size.fromHeight(44),
                foregroundColor: palette.text,
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: Text(card.cancelLabel),
            ),
          ] else
            // Announced by didUpdateWidget when it changes (a live region would also be
            // read out for every finished card in the thread when it opens).
            Text(outcome, style: TextStyle(color: palette.muted, fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }
}

/// A field: a one-line box with a send button. Once answered it shows the answer.
class FieldView extends StatefulWidget {
  const FieldView({super.key, required this.field, this.onSubmit});

  final FieldContent field;
  final void Function(FieldContent field, String value)? onSubmit;

  @override
  State<FieldView> createState() => _FieldViewState();
}

class _FieldViewState extends State<FieldView> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty || widget.onSubmit == null) return;
    widget.onSubmit!(widget.field, value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = MessengerPalette.of(context);
    final strings = Agent44Scope.of(context).strings;
    final answered = widget.field.value;
    if (answered != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(answered, style: TextStyle(color: palette.text)),
              ),
              GlyphIcon(Glyphs.check, size: 18, color: palette.brandText, strokeWidth: 2),
            ],
          ),
        ),
      );
    }
    final enabled = widget.onSubmit != null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextField(
        contextMenuBuilder: sdkTextFieldContextMenu,
        controller: _controller,
        enabled: enabled,
        textInputAction: TextInputAction.send,
        keyboardType: widget.field.isEmail ? TextInputType.emailAddress : null,
        autofillHints: widget.field.isEmail ? const [AutofillHints.email] : null,
        autocorrect: !widget.field.isEmail,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: widget.field.explain.isEmpty && widget.field.isEmail ? strings.emailCaptureHint : widget.field.explain,
          hintStyle: TextStyle(color: palette.muted),
          isDense: true,
          filled: true,
          fillColor: palette.card,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: palette.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: palette.border),
          ),
          suffixIcon: IconButton(
            tooltip: strings.submit,
            icon: GlyphIcon(Glyphs.send, size: 20, color: _controller.text.trim().isEmpty ? scheme.outline : palette.brandText),
            onPressed: enabled && _controller.text.trim().isNotEmpty ? _submit : null,
          ),
        ),
      ),
    );
  }
}

/// Cards in a row the user swipes through.
class CarouselView extends StatelessWidget {
  const CarouselView({super.key, required this.carousel});

  final CarouselContent carousel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // The cards are as high as the tallest one's text and buttons, and at least 270
    // (150 without images), so large text makes them taller instead of overflowing.
    Widget card(CarouselTarget target) => Container(
      width: 220,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (target.image != null)
            SizedBox(
              height: 110,
              child: Image.network(
                target.image!,
                // Decoded at the card's width; the height follows the aspect ratio.
                cacheWidth: decodeSize(context, 220),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(color: scheme.surfaceContainerHighest),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(
              target.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              target.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const Spacer(),
          for (final action in target.actions.take(2))
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: TextButton(
                onPressed: () => _open(context, action.url),
                style: TextButton.styleFrom(shape: const RoundedRectangleBorder()),
                child: Text(action.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: carousel.targets.any((t) => t.image != null) ? 270 : 150),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < carousel.targets.length; i++) ...[if (i > 0) const SizedBox(width: 10), card(carousel.targets[i])],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimationView extends StatelessWidget {
  const _AnimationView({required this.animation});
  final AnimationContent animation;

  @override
  Widget build(BuildContext context) {
    final gif = Agent44Scope.of(context).strings.gif;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          animation.url,
          height: 160,
          // Every frame is decoded at the shown height; the width follows the aspect ratio.
          cacheHeight: decodeSize(context, 160),
          fit: BoxFit.cover,
          semanticLabel: gif,
          errorBuilder: (_, _, _) => FileChip(name: gif, glyph: Glyphs.image, onTap: () => _open(context, animation.url)),
        ),
      ),
    );
  }
}

/// A file to open: an icon and the name, underlined.
class FileChip extends StatelessWidget {
  const FileChip({super.key, required this.name, required this.glyph, required this.onTap, this.color});

  final String name;
  final Glyph glyph;
  final VoidCallback onTap;

  /// The text and icon colour. Default: the surface's.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(glyph, size: 20, color: c),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(decoration: TextDecoration.underline, color: c),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
