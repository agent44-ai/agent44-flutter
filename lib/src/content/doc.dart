import '../core/json.dart';

/// Rich content from agent44: help articles, changelog updates, posts and What's New.
///
/// It's ProseMirror (Tiptap) JSON limited to a fixed set of nodes and marks
/// (`lib/help/content.ts` on the server). Targeting `variant` blocks are resolved by
/// the server before they reach the SDK. Anything unknown is kept as a [DocNode] and
/// skipped by [DocView], so newer content never breaks an older SDK.
class Doc {
  const Doc(this.content);

  final List<DocNode> content;

  static const empty = Doc([]);

  factory Doc.fromJson(Object? json) {
    final map = obj(json);
    if (map == null) return empty;
    return Doc(list(map['content'], DocNode.fromJson));
  }

  bool get isEmpty => content.isEmpty;

  /// All the text, for word counts or previews.
  String get plainText => content.map((n) => n.plainText).where((t) => t.isNotEmpty).join('\n');
}

class DocNode {
  const DocNode({required this.type, this.attrs = const {}, this.content = const [], this.text, this.marks = const []});

  /// `paragraph`, `heading`, `text`, `bulletList`, `image`, `callout`, `table`…
  final String type;
  final Json attrs;
  final List<DocNode> content;

  /// For `text` nodes.
  final String? text;
  final List<DocMark> marks;

  static DocNode? fromJson(Json json) {
    final type = str(json['type']);
    if (type == null) return null;
    return DocNode(
      type: type,
      attrs: obj(json['attrs']) ?? const {},
      content: list(json['content'], DocNode.fromJson),
      text: str(json['text']),
      marks: list(json['marks'], DocMark.fromJson),
    );
  }

  String? attr(String key) => str(attrs[key]);
  int? intAttr(String key) => integer(attrs[key]);

  String get plainText {
    if (type == 'text') return text ?? '';
    if (type == 'hardBreak') return '\n';
    final sep = const {'paragraph', 'heading', 'codeBlock'}.contains(type) ? '' : '\n';
    return content.map((n) => n.plainText).join(sep);
  }
}

class DocMark {
  const DocMark({required this.type, this.attrs = const {}});

  /// `bold`, `italic`, `underline`, `strike`, `code` or `link` (with `href`).
  final String type;
  final Json attrs;

  String? get href => str(attrs['href']);

  static DocMark? fromJson(Json json) {
    final type = str(json['type']);
    return type == null ? null : DocMark(type: type, attrs: obj(json['attrs']) ?? const {});
  }
}

/// Turns image `src` paths in a [Doc] into URLs.
///
/// The server sends paths such as `/media/help/<center>/<file>` with a `media_prefix`
/// and `media_base` next to the doc: the URL is the path with the prefix replaced by
/// the base. Images can be resized with `?w=` (64, 128, 256, 512, 1024 or 2048).
class MediaResolver {
  const MediaResolver({this.base, this.prefix});

  final String? base;
  final String? prefix;

  static const none = MediaResolver();
  static const widths = [64, 128, 256, 512, 1024, 2048];

  factory MediaResolver.fromJson(Json json) => MediaResolver(base: str(json['media_base']), prefix: str(json['media_prefix']));

  /// The URL for [src], sized to at least [width] logical pixels × [pixelRatio].
  String? resolve(String? src, {double? width, double pixelRatio = 1}) {
    if (src == null || src.isEmpty) return null;
    String url;
    if (src.startsWith('https://') || src.startsWith('http://')) {
      url = src;
    } else if (base != null && prefix != null && src.startsWith(prefix!)) {
      url = '$base${src.substring(prefix!.length)}';
    } else {
      return null;
    }
    if (width == null || !url.startsWith(base ?? '\u0000')) return url;
    final wanted = width * pixelRatio;
    final w = widths.firstWhere((w) => w >= wanted, orElse: () => widths.last);
    return '$url${url.contains('?') ? '&' : '?'}w=$w';
  }
}
