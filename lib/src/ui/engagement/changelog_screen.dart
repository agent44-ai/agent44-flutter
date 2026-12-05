import 'dart:async';

import '../../content/doc.dart';
import '../../content/doc_view.dart';
import '../../models/engagement.dart';
import '../common.dart';
import '../help/article_screen.dart';
import '../glyphs.dart';
import '../material.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';

/// The changelog: every update for this platform and version, newest first.
class ChangelogScreen extends StatelessWidget {
  const ChangelogScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MessengerPalette.of(context).page,
    body: AnnotatedRegion(value: MessengerPalette.of(context).overlay, child: const ChangelogView()),
  );
}

/// The changelog, as the messenger's updates tab and inside [ChangelogScreen]: the
/// newest update in a large card, the earlier ones listed under it. Each opens
/// [ChangelogEntryScreen].
class ChangelogView extends StatefulWidget {
  const ChangelogView({super.key});

  @override
  State<ChangelogView> createState() => _ChangelogViewState();
}

class _ChangelogViewState extends State<ChangelogView> {
  final _entries = <ChangelogEntry>[];
  MediaResolver _media = MediaResolver.none;
  String? _next;
  bool _loading = false;
  bool _started = false;

  /// Why the first page failed, shown in place of the list.
  Object? _error;

  /// Why the next page failed, shown with a retry button at the end of the list.
  Object? _moreError;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadMore();
    }
  }

  /// Loads the next page, or with [reset] the newest one in place of the list. A
  /// failure shows where the user is looking: in place of an empty list, at the end of
  /// the list for the next page, or in a snack bar for a refresh (keeping the list).
  Future<void> _loadMore({bool reset = false}) async {
    if (_loading) return;
    final scope = Agent44Scope.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _loading = true;
      _error = null;
      _moreError = null;
    });
    try {
      final page = await scope.client.engagement.changelog(before: reset ? null : _next);
      if (!mounted) return;
      setState(() {
        if (reset) _entries.clear();
        _entries.addAll(page.entries);
        _media = page.media;
        _next = page.nextBefore;
      });
      for (final entry in page.entries) {
        unawaited(scope.client.engagement.trackChangelog(entry.id, InAppMessageEvent.shown));
      }
    } catch (e) {
      if (!mounted) return;
      if (_entries.isEmpty) {
        setState(() => _error = e);
      } else if (reset) {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(scope.describe(e)),
              // The snack bar can outlive the screen.
              action: SnackBarAction(label: scope.strings.retry, onPressed: () => mounted ? _loadMore(reset: true) : null),
            ),
          );
      } else {
        setState(() => _moreError = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The end of the list while there's more: a small spinner while the next page loads
  /// (it starts as the end scrolls near), or why it failed and a retry.
  Widget _more(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final palette = MessengerPalette.of(context);
    if (_moreError == null) {
      return Center(
        child: Semantics(
          label: scope.strings.loadMore,
          child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: palette.muted)),
        ),
      );
    }
    final theme = Theme.of(context);
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            scope.describe(_moreError!),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _loading ? null : _loadMore, child: Text(scope.strings.retry)),
      ],
    );
  }

  /// Loads the next page once the end of the list is within a screen's reach, unless one is
  /// loading or the last one failed (its retry button asks again).
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 400) _maybeLoadMore();
    return false;
  }

  void _maybeLoadMore() {
    if (_next != null && !_loading && _moreError == null && _entries.isNotEmpty) _loadMore();
  }

  void _open(BuildContext context, ChangelogEntry entry) =>
      Agent44Scope.of(context).push(context, ChangelogEntryScreen(entryId: entry.id, title: entry.title));

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    Widget body;
    if (_entries.isEmpty && _error != null) {
      body = ErrorView(error: _error!, onRetry: () => _loadMore(reset: true));
    } else if (_entries.isEmpty && _loading) {
      // Until the first page arrives, only a spinner on the backdrop, without the title bar.
      return const BrandBackdrop(child: LoadingView());
    } else if (_entries.isEmpty) {
      body = EmptyView(glyph: Glyphs.megaphone, message: strings.changelogEmpty);
    } else {
      final earlier = _entries.skip(1).toList();
      // A page too short to scroll still asks for the next one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_scroll.hasClients && _scroll.position.maxScrollExtent <= 0) _maybeLoadMore();
      });
      body = RefreshIndicator(
        onRefresh: () => _loadMore(reset: true),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ListView(
            controller: _scroll,
            // A list shorter than the screen still pulls to refresh (with a controller the
            // list isn't primary, so it wouldn't otherwise scroll).
            physics: const AlwaysScrollableScrollPhysics(),
            // The explicit padding stops the list adding the bottom inset itself.
            padding: EdgeInsets.only(top: 16, bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              MessengerColumn(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: MessengerLayout.of(context).gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ChangelogCard(entry: _entries.first, media: _media, onTap: () => _open(context, _entries.first)),
                      if (earlier.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        MessengerSection(
                          label: strings.earlier,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [for (final entry in earlier) _EarlierRow(entry: entry, onTap: () => _open(context, entry))],
                          ),
                        ),
                      ],
                      if (_next != null || _moreError != null) ...[const SizedBox(height: 20), _more(context)],
                      const SizedBox(height: 24),
                      const PoweredByAgent44(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return BrandBackdrop(
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            MessengerColumn(child: MessengerTitleBar(title: strings.latestUpdates)),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// An update in the changelog's "Earlier" list: its title on one line and its date at
/// the end, on the page with no card around it; pressing it tints the row.
class _EarlierRow extends StatelessWidget {
  const _EarlierRow({required this.entry, required this.onTap});
  final ChangelogEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    dayDate(entry.publishedAt, Agent44Scope.of(context).strings),
                    style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The newest update, at the top of the changelog: its main image (else its first
/// image), its labels and date, title and a two-line summary, on the page with no card
/// around it.
class ChangelogCard extends StatelessWidget {
  const ChangelogCard({super.key, required this.entry, required this.media, required this.onTap});

  final ChangelogEntry entry;
  final MediaResolver media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final summary = changelogSummary(entry);
    final src = entry.image ?? firstImageSrc(entry.doc);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (src != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    // 16:9 on a phone; on a tablet's wide column, no taller than 280 so the
                    // picture doesn't fill the screen (cropped, like a banner).
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: ColoredBox(
                          color: palette.chip,
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final url = media.resolve(src, width: box.maxWidth, pixelRatio: MediaQuery.devicePixelRatioOf(context));
                              return url == null
                                  ? const SizedBox.shrink()
                                  : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink());
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // The labels, then the version and date, wrapping onto a second line when
              // they don't fit.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final label in entry.labels) LabelPill(label: scope.strings.changelogLabel(label), kind: label),
                  Padding(
                    padding: EdgeInsetsDirectional.only(start: entry.labels.isEmpty ? 0 : 2),
                    child: Text(
                      [if (entry.version != null) entry.version!, dayDate(entry.publishedAt, scope.strings)].join(' · '),
                      style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                entry.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: palette.text,
                  fontSize: 18,
                  height: 24 / 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(color: palette.muted, fontSize: 15, height: 21 / 15),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// An update's excerpt, else the start of its body.
String changelogSummary(ChangelogEntry entry) {
  final excerpt = entry.excerpt?.trim() ?? '';
  if (excerpt.isNotEmpty) return excerpt;
  final text = (entry.doc?.plainText ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length > 240 ? '${text.substring(0, 240)}…' : text;
}

/// The `src` of the first image in [doc], or null.
String? firstImageSrc(Doc? doc) {
  String? find(List<DocNode> nodes) {
    for (final node in nodes) {
      if (node.type == 'image') {
        final src = node.attr('src');
        if (src != null && src.isNotEmpty) return src;
      }
      final inner = find(node.content);
      if (inner != null) return inner;
    }
    return null;
  }

  return doc == null ? null : find(doc.content);
}

/// One changelog update by id.
class ChangelogEntryScreen extends StatelessWidget {
  const ChangelogEntryScreen({super.key, required this.entryId, this.title});

  final String entryId;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    return BrandBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: BrandBackdrop.appBar(context, title: Text(scope.strings.changelogTitle)),
        body: AsyncView<(ChangelogEntry, MediaResolver)>(
          load: () async {
            final result = await scope.client.engagement.changelogEntry(entryId);
            unawaited(scope.client.engagement.trackChangelog(entryId, InAppMessageEvent.shown));
            unawaited(scope.client.engagement.trackChangelog(entryId, InAppMessageEvent.clicked));
            return result;
          },
          builder: (context, value, _) => ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
            children: [ChangelogEntryView(entry: value.$1, media: value.$2)],
          ),
        ),
      ),
    );
  }
}

/// Title, labels, version and body of a changelog update.
class ChangelogEntryView extends StatelessWidget {
  const ChangelogEntryView({super.key, required this.entry, required this.media});

  final ChangelogEntry entry;
  final MediaResolver media;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entry.image != null) MainImage(src: entry.image!, media: media),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final label in entry.labels) LabelPill(label: scope.strings.changelogLabel(label), kind: label),
            Text(
              [if (entry.version != null) entry.version!, shortTime(entry.publishedAt, scope.strings)].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(entry.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        if (entry.doc != null && !entry.doc!.isEmpty) ...[
          const SizedBox(height: 12),
          DocView(
            doc: entry.doc!,
            media: media,
            baseUrl: entry.url,
            onOpenArticle: (id) => scope.push(context, ArticleScreen(articleId: id)),
          ),
        ] else if (entry.excerpt != null) ...[
          const SizedBox(height: 8),
          Text(entry.excerpt!, style: theme.textTheme.bodyLarge),
        ],
      ],
    );
  }
}

/// An update's or post's main image, above its title: 16:9, rounded, sized to the
/// screen. Nothing when it can't be loaded.
class MainImage extends StatelessWidget {
  const MainImage({super.key, required this.src, required this.media});
  final String src;
  final MediaResolver media;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: palette.chip,
              child: LayoutBuilder(
                builder: (context, box) {
                  final url = media.resolve(src, width: box.maxWidth, pixelRatio: MediaQuery.devicePixelRatioOf(context));
                  return url == null
                      ? const SizedBox.shrink()
                      : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink());
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A changelog label ("New", "Improved", "Fixed"): "New" in the brand colour, the
/// others on [neutral] (default: grey).
class LabelPill extends StatelessWidget {
  const LabelPill({super.key, required this.label, required this.kind, this.neutral});
  final String label;
  final String kind;

  /// Behind the labels that aren't "New". Default: the palette's grey.
  final Color? neutral;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final brand = kind == 'new';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: brand ? palette.brandTint : neutral ?? palette.chip, borderRadius: BorderRadius.circular(99)),
      child: Text(
        label,
        style: TextStyle(color: brand ? palette.onBrandTint : palette.text, fontSize: 13, fontWeight: FontWeight.w600, height: 1.3),
      ),
    );
  }
}
