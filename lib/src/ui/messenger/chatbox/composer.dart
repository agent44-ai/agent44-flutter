import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;

import '../../../api/conversations_api.dart';
import '../../../messenger/outbox.dart';
import '../../glyphs.dart';
import '../../material.dart';
import '../../material_fallback.dart';
import '../../motion.dart';
import '../../scope.dart';
import '../attachment_picker.dart';
import '../messenger_style.dart';

/// The chat's message box: a white card with the field on top, and under it buttons
/// that attach a file or a photo and the "Send" button.
///
/// Send hands the message to [onSend] and empties the box at once, ready for the next
/// one: the chat shows the message and sends it in the background ([MessageOutbox]),
/// and says so there if it couldn't be sent.
class Composer extends StatefulWidget {
  const Composer({super.key, required this.onSend, this.initialText, this.hint, this.enabled = true});

  /// The text and the files uploaded for it (pictures with their bytes, for the bubble).
  final void Function(String body, List<OutgoingAttachment> attachments) onSend;
  final String? initialText;
  final String? hint;
  final bool enabled;

  @override
  State<Composer> createState() => _ComposerState();
}

class _Pending {
  _Pending(this.name, {this.preview});
  final String name;

  /// A picked picture's bytes: its thumbnail in the chip (image pickers name files like
  /// "image_picker_3F2A…", which says nothing to the user).
  final Uint8List? preview;
  String? id;
  bool failed = false;

  /// The upload, once it's in: what the message carries.
  OutgoingAttachment? uploaded;

  /// Why it failed, shown again when a later message is cleared.
  String? error;
}

/// The most files one message can carry.
const _maxAttachments = 10;

class _ComposerState extends State<Composer> {
  late final _controller = TextEditingController(text: widget.initialText);
  final _pending = <_Pending>[];
  String? _error;

  /// What [_error] is about: the chip whose upload failed, or [_limitReached], so
  /// removing a chip clears the message that came with it.
  Object? _errorSource;
  static const _limitReached = Object();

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

  bool get _uploading => _pending.any((p) => p.id == null && !p.failed);
  bool get _canSend => widget.enabled && !_uploading && (_controller.text.trim().isNotEmpty || _pending.any((p) => p.id != null));

  /// Failed chips stay until removed but don't take one of the message's slots.
  bool get _full => _pending.where((p) => !p.failed).length >= _maxAttachments;

  void _setError(String? error, [Object? source]) {
    _error = error;
    _errorSource = error == null ? null : source;
  }

  /// Why the picker gave nothing back, for the user.
  String _pickError(Object error) {
    final strings = Agent44Scope.of(context).strings;
    if (error is UnsupportedAttachmentException) return strings.attachmentUnsupported;
    // image_picker on iOS: photo_access_denied.
    if (error is PlatformException && error.code.endsWith('_access_denied')) return strings.attachmentPermissionDenied;
    return strings.attachmentPickFailed;
  }

  Future<void> _attach(Future<PickedFile?> Function() pick) async {
    final scope = Agent44Scope.of(context);
    PickedFile? file;
    // The name of a file the picker refused for its size, without reading it.
    String? oversized;
    try {
      file = await pick();
    } on AttachmentTooLargeException catch (e) {
      oversized = e.name;
    } catch (e) {
      if (mounted) setState(() => _setError(_pickError(e)));
      return;
    }
    final name = file?.name ?? oversized;
    if (name == null || !mounted) return;
    if (_full) {
      setState(() => _setError(scope.strings.attachmentLimit, _limitReached));
      return;
    }
    final pending = _Pending(name, preview: file != null && file.contentType.startsWith('image/') ? file.bytes : null);
    final refused = file == null
        ? scope.strings.attachmentTooLarge
        : !ConversationsApi.allowedTypes.contains(file.contentType)
        ? scope.strings.attachmentUnsupported
        : file.bytes.length > ConversationsApi.maxAttachmentBytes
        ? scope.strings.attachmentTooLarge
        : null;
    setState(() {
      _pending.add(pending);
      _setError(null);
      if (refused != null) _fail(pending, refused);
    });
    if (file == null || refused != null) return;
    try {
      final uploaded = await scope.client.conversations.upload(bytes: file.bytes, filename: file.name, contentType: file.contentType);
      if (!mounted) return;
      final attachment = OutgoingAttachment(
        id: uploaded.id,
        name: uploaded.name,
        type: uploaded.type,
        size: uploaded.size,
        // The picture as picked, for the bubble: shown before the server's copy is fetched.
        bytes: uploaded.type.startsWith('image/') ? file.bytes : null,
      );
      setState(() {
        pending.id = uploaded.id;
        pending.uploaded = attachment;
      });
    } catch (e) {
      if (mounted) setState(() => _fail(pending, scope.describe(e)));
    }
  }

  void _fail(_Pending pending, String error) {
    pending
      ..failed = true
      ..error = error;
    _setError(error, pending);
  }

  void _remove(_Pending pending) {
    setState(() {
      _pending.remove(pending);
      if (identical(_errorSource, pending) || identical(_errorSource, _limitReached)) {
        // Fall back to another failed chip's reason, if one is left.
        final failed = _pending.where((p) => p.error != null).lastOrNull;
        _setError(failed?.error, failed);
      }
    });
  }

  void _submit() {
    if (!_canSend) return;
    final body = _controller.text.trim();
    final attachments = [for (final p in _pending) ?p.uploaded];
    // The box is free for the next message straight away; the chat shows this one.
    setState(() {
      _controller.clear();
      _pending.clear();
      _setError(null);
    });
    widget.onSend(body, attachments);
  }

  /// Opens [pick], unless the message already has as many files as it can carry:
  /// then it says why instead of opening a picker whose file would be dropped.
  void _choose(Future<PickedFile?> Function() pick) {
    if (_full) {
      setState(() => _setError(Agent44Scope.of(context).strings.attachmentLimit, _limitReached));
      return;
    }
    _attach(pick);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final active = _canSend;
    final canAttach = widget.enabled;
    Widget attachButton(Glyph glyph, String tooltip, Future<PickedFile?> Function() pick) => SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          foregroundColor: palette.muted,
          disabledForegroundColor: palette.muted.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: GlyphIcon(glyph, size: 22),
        onPressed: canAttach ? () => _choose(pick) : null,
      ),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Material(
          color: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: palette.border),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error, fontSize: 13),
                      semanticsLabel: _error,
                    ),
                  ),
                if (_pending.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final p in _pending)
                          InputChip(
                            visualDensity: VisualDensity.compact,
                            avatar: p.preview != null && !p.failed
                                ? _Thumbnail(bytes: p.preview!, uploading: p.id == null)
                                : p.id == null && !p.failed
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                : GlyphIcon(
                                    p.failed ? Glyphs.alert : Glyphs.check,
                                    size: 16,
                                    color: p.failed ? theme.colorScheme.error : palette.brandText,
                                    strokeWidth: 2,
                                  ),
                            label: Text(
                              p.preview != null && p.name.startsWith('image_picker_') ? strings.attachPhoto : p.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                            deleteIcon: const GlyphIcon(Glyphs.close, size: 16),
                            onDeleted: () => _remove(p),
                          ),
                      ],
                    ),
                  ),
                TextField(
                  contextMenuBuilder: sdkTextFieldContextMenu,
                  controller: _controller,
                  enabled: widget.enabled,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 10000,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(fontSize: 15, height: 1.4, color: palette.text),
                  decoration: InputDecoration(
                    hintText: widget.hint ?? strings.composerHint,
                    hintStyle: TextStyle(color: palette.muted),
                    counterText: '',
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  ),
                ),
                Row(
                  children: [
                    attachButton(Glyphs.paperclip, strings.attach, pickDocument),
                    const SizedBox(width: 2),
                    attachButton(Glyphs.image, strings.attachPhotoTooltip, pickPhoto),
                    const Spacer(),
                    _SendButton(label: strings.send, onPressed: active ? _submit : null),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The near-black "Send" button with a paper plane, greyed out until there's
/// something to send.
class _SendButton extends StatelessWidget {
  const _SendButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    // Its colour eases in as there's something to send; it presses to 0.94 and springs back (M11).
    return Agent44Press(
      enabled: onPressed != null,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          animationDuration: Agent44Motion.micro,
          backgroundColor: palette.strong,
          foregroundColor: palette.onStrong,
          disabledBackgroundColor: palette.chip,
          disabledForegroundColor: palette.muted,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text(label), const SizedBox(width: 8), const GlyphIcon(Glyphs.send, size: 16)],
        ),
      ),
    );
  }
}

/// A picked picture in its chip, dimmed under a spinner while it uploads.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.bytes, required this.uploading});
  final Uint8List bytes;
  final bool uploading;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 24,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: 96,
            gaplessPlayback: true,
            opacity: AlwaysStoppedAnimation(uploading ? 0.5 : 1),
          ),
        ),
        if (uploading) const Padding(padding: EdgeInsets.all(5), child: CircularProgressIndicator(strokeWidth: 2)),
      ],
    ),
  );
}
