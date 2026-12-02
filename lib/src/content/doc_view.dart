import 'package:flutter/gestures.dart';
import '../ui/material.dart';
import '../ui/material_fallback.dart';
import '../ui/messenger/messenger_style.dart' show MessengerPalette;

import '../core/links.dart' show openContentLink;
import '../models/help.dart' show HelpHeading, publicArticleId;
import '../ui/scope.dart';
import '../ui/strings.dart';
import 'doc.dart';

/// Renders a [Doc] (help article, changelog update, post, What's New) natively.
///
/// * Images resolve through [media] and open full screen on tap.
/// * Links to help center articles call [onOpenArticle]; `#anchor` links scroll to
///   the heading; everything else opens outside the app when it's `https://`,
///   `http://`, `mailto:`, `tel:` or one of the app's `deepLinkSchemes`, and is
///   ignored otherwise ([Agent44Scope.openLink]).
/// * Video embeds show a thumbnail that opens the video.
///
/// Wrap it in a [SelectionArea] to let readers select text.
class DocView extends StatefulWidget {
  const DocView({
    super.key,
    required this.doc,
    this.media = MediaResolver.none,
    this.headings = const [],
    this.baseUrl,
    this.onOpenArticle,
    this.onLink,
  });

  final Doc doc;
  final MediaResolver media;

  /// The article's headings from the API, whose ids anchor links point at.
  final List<HelpHeading> headings;

  /// Where site-relative links (`/path`) point, e.g. the help center's URL.
  final String? baseUrl;

  /// Called with a help article's public id when a link points at one.
  final void Function(String articleId)? onOpenArticle;

  /// Return true to handle a link yourself.
  final bool Function(String href)? onLink;

  @override
  State<DocView> createState() => DocViewState();
}

class DocViewState extends State<DocView> {
  final _recognizers = <TapGestureRecognizer>[];
  final _headingKeys = <String, GlobalKey>{};

  /// Scrolls to the heading with [id]. Returns false when there's none.
  bool scrollToHeading(String id) {
    final target = _headingKeys[id]?.currentContext;
    if (target == null) return false;
    Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300), alignment: 0.05);
    return true;
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    _headingKeys.clear();
    var headingIndex = 0;
    final used = <String, int>{};
    final children = <Widget>[];
    for (final node in widget.doc.content) {
      String? anchor;
      if (node.type == 'heading') {
        anchor = headingIndex < widget.headings.length ? widget.headings[headingIndex].id : _uniqueSlug(node.plainText, used);
        headingIndex++;
      }
      final block = _block(context, node, anchor: anchor);
      if (block != null) children.add(block);
    }
    // Outside the SDK's screens (in an app built on package:material_ui), links' ink needs a Material.
    return MaterialFallback(
      material: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(children, 12)),
    );
  }

  // ---- Blocks -----------------------------------------------------------------------

  Widget? _block(BuildContext context, DocNode node, {String? anchor}) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    switch (node.type) {
      case 'paragraph':
        if (node.content.isEmpty) return const SizedBox(height: 4);
        return Text.rich(TextSpan(children: _inline(context, node.content)), style: text.bodyLarge?.copyWith(height: 1.5));
      case 'heading':
        final level = node.intAttr('level') ?? 2;
        final style = switch (level) {
          2 => text.titleLarge,
          3 => text.titleMedium,
          _ => text.titleSmall,
        };
        final key = anchor == null ? null : (_headingKeys[anchor] = GlobalKey());
        return Padding(
          key: key,
          padding: EdgeInsets.only(top: level == 2 ? 12 : 6),
          child: Semantics(
            header: true,
            child: Text.rich(
              TextSpan(children: _inline(context, node.content)),
              style: style?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        );
      case 'bulletList':
      case 'orderedList':
        final start = node.intAttr('start') ?? 1;
        final items = node.content.where((n) => n.type == 'listItem').toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(node.type == 'orderedList' ? '${start + i}.' : '•', style: text.bodyLarge?.copyWith(height: 1.5)),
                    ),
                    Expanded(child: _blocks(context, items[i].content, spacing: 6)),
                  ],
                ),
              ),
          ],
        );
      case 'blockquote':
        return Container(
          padding: const EdgeInsetsDirectional.only(start: 14),
          decoration: BoxDecoration(
            border: BorderDirectional(start: BorderSide(color: theme.colorScheme.outlineVariant, width: 3)),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            child: _blocks(context, node.content),
          ),
        );
      case 'codeBlock':
        return Container(
          decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: Text(
              node.plainText,
              style: text.bodyMedium?.copyWith(fontFamily: 'monospace', fontFamilyFallback: const ['Menlo', 'Courier']),
            ),
          ),
        );
      case 'horizontalRule':
        return const Divider(height: 24);
      case 'image':
        return _image(context, node);
      case 'callout':
        return _callout(context, node);
      case 'embed':
        return _embed(context, node);
      case 'table':
        return _table(context, node);
      case 'variant':
        // The API resolves variants; render the content if one ever arrives.
        return _blocks(context, node.content);
      default:
        // Unknown block from a newer server: show its text rather than nothing.
        final plain = node.plainText.trim();
        return plain.isEmpty ? null : Text(plain, style: text.bodyLarge);
    }
  }

  Widget _blocks(BuildContext context, List<DocNode> nodes, {double spacing = 10}) {
    final children = [for (final n in nodes) _block(context, n)].whereType<Widget>().toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(children, spacing));
  }

  Widget _image(BuildContext context, DocNode node) {
    final alt = node.attr('alt');
    final title = node.attr('title');
    return LayoutBuilder(
      builder: (context, constraints) {
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final url = widget.media.resolve(node.attr('src'), width: constraints.maxWidth, pixelRatio: ratio);
        if (url == null) return const SizedBox.shrink();
        final full = widget.media.resolve(node.attr('src'), width: 2048);
        final image = ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            url,
            semanticLabel: alt,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                  ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onTap: () {
                // The viewer keeps this screen's theme (the SDK's), not the navigator's (the app's).
                final navigator = Navigator.of(context);
                final themes = InheritedTheme.capture(from: context, to: navigator.context);
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) => themes.wrap(
                      MaterialFallback(
                        child: _ImageViewer(url: full ?? url, alt: alt),
                      ),
                    ),
                  ),
                );
              },
              child: image,
            ),
            if (title != null && title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        );
      },
    );
  }

  Widget _callout(BuildContext context, DocNode node) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (node.attr('tone')) {
      'tip' => (Icons.lightbulb_outline, Colors.green),
      'warning' => (Icons.warning_amber_rounded, Colors.amber),
      'danger' => (Icons.error_outline, scheme.error),
      _ => (Icons.info_outline, MessengerPalette.of(context).brandText),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 2, end: 10),
            child: Icon(icon, size: 20, color: color),
          ),
          Expanded(child: _blocks(context, node.content, spacing: 8)),
        ],
      ),
    );
  }

  Widget _embed(BuildContext context, DocNode node) {
    final id = node.attr('id');
    final provider = node.attr('provider');
    if (id == null) return const SizedBox.shrink();
    final (url, thumbnail, label) = switch (provider) {
      'youtube' => ('https://www.youtube.com/watch?v=$id', 'https://img.youtube.com/vi/$id/hqdefault.jpg', 'YouTube'),
      'vimeo' => ('https://vimeo.com/$id', null, 'Vimeo'),
      'loom' => ('https://www.loom.com/share/$id', null, 'Loom'),
      _ => (null, null, 'Video'),
    };
    if (url == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      // DocView also works outside the SDK's screens: English when there's no scope.
      label: (Agent44Scope.maybeOf(context)?.strings ?? const Agent44Strings()).playVideoLabel(label),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _launch(url),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (thumbnail != null)
                  Image.network(
                    thumbnail,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                  )
                else
                  ColoredBox(color: scheme.surfaceContainerHighest),
                Center(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _table(BuildContext context, DocNode node) {
    final scheme = Theme.of(context).colorScheme;
    final rows = node.content.where((r) => r.type == 'tableRow').toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    int width(DocNode row) => row.content.fold(0, (sum, cell) => sum + (cell.intAttr('colspan') ?? 1));
    final columns = rows.map(width).reduce((a, b) => a > b ? a : b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: scheme.outlineVariant, borderRadius: BorderRadius.circular(6)),
        children: [
          for (final row in rows)
            TableRow(
              decoration: row.content.isNotEmpty && row.content.every((c) => c.type == 'tableHeader')
                  ? BoxDecoration(color: scheme.surfaceContainerHighest)
                  : null,
              children: [
                for (final cell in row.content)
                  for (var span = 0; span < (cell.intAttr('colspan') ?? 1); span++)
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 80, maxWidth: 280),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: span == 0
                            ? DefaultTextStyle.merge(
                                style: cell.type == 'tableHeader' ? const TextStyle(fontWeight: FontWeight.w600) : null,
                                child: _blocks(context, cell.content, spacing: 4),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                for (var pad = width(row); pad < columns; pad++) const SizedBox.shrink(),
              ],
            ),
        ],
      ),
    );
  }

  // ---- Inline -----------------------------------------------------------------------

  List<InlineSpan> _inline(BuildContext context, List<DocNode> nodes) {
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final node in nodes)
        if (node.type == 'hardBreak')
          const TextSpan(text: '\n')
        else if (node.type == 'text')
          _textSpan(node, scheme)
        else
          TextSpan(text: node.plainText),
    ];
  }

  TextSpan _textSpan(DocNode node, ColorScheme scheme) {
    var style = const TextStyle();
    String? href;
    final decorations = <TextDecoration>[];
    for (final mark in node.marks) {
      switch (mark.type) {
        case 'bold':
          style = style.copyWith(fontWeight: FontWeight.w600);
        case 'italic':
          style = style.copyWith(fontStyle: FontStyle.italic);
        case 'underline':
          decorations.add(TextDecoration.underline);
        case 'strike':
          decorations.add(TextDecoration.lineThrough);
        case 'code':
          style = style.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Menlo', 'Courier'],
            backgroundColor: scheme.surfaceContainerHighest,
          );
        case 'link':
          href = mark.href;
      }
    }
    TapGestureRecognizer? recognizer;
    if (href != null) {
      style = style.copyWith(color: MessengerPalette.of(context).brandText);
      decorations.add(TextDecoration.underline);
      final target = href;
      recognizer = TapGestureRecognizer()..onTap = () => _openLink(target);
      _recognizers.add(recognizer);
    }
    if (decorations.isNotEmpty) style = style.copyWith(decoration: TextDecoration.combine(decorations));
    return TextSpan(text: node.text ?? '', style: style, recognizer: recognizer);
  }

  void _openLink(String href) {
    if (widget.onLink?.call(href) ?? false) return;
    if (href.startsWith('#')) {
      scrollToHeading(href.substring(1));
      return;
    }
    final articleId = publicArticleId(href.split('#').first);
    if (articleId != null && widget.onOpenArticle != null) {
      widget.onOpenArticle!(articleId);
      return;
    }
    if (href.startsWith('/') && widget.baseUrl != null) {
      final base = Uri.tryParse(widget.baseUrl!);
      final path = Uri.tryParse(href);
      if (base != null && path != null) _launch(base.replace(path: '', query: null, fragment: null).resolveUri(path).toString());
      return;
    }
    _launch(href);
  }

  /// Opens [url] outside the app, when it's a link the SDK opens ([Agent44Scope.openLink]).
  void _launch(String url) => (Agent44Scope.maybeOf(context)?.openLink(url) ?? openContentLink(url, const {})).ignore();

  static List<Widget> _spaced(List<Widget> children, double gap) => [
    for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
  ];

  /// The server's heading id (lib/help/content.ts), for docs without a headings list.
  static String _uniqueSlug(String text, Map<String, int> used) {
    var base = text.toLowerCase().replaceAll(RegExp('[\'’]'), '').replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.length > 60) base = base.substring(0, 60).replaceAll(RegExp(r'-+$'), '');
    if (base.isEmpty) base = 'section';
    final n = (used[base] ?? 0) + 1;
    used[base] = n;
    return n == 1 ? base : '$base-$n';
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.url, this.alt});
  final String url;
  final String? alt;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
    body: InteractiveViewer(
      maxScale: 5,
      child: Center(
        // Full resolution here, for zooming. A failed load shows a broken-image icon, not an error report.
        child: Image.network(
          url,
          semanticLabel: alt,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
        ),
      ),
    ),
  );
}
