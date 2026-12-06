import '../../models/help.dart';
import '../common.dart';
import '../glyphs.dart';
import '../material.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';
import 'article_screen.dart';
import 'search_screen.dart';

class _HelpHome {
  const _HelpHome(this.info, this.collections, this.featured, this.uncollected);
  final HelpCenterInfo info;
  final List<HelpCollection> collections;
  final List<HelpArticleSummary> featured;
  final List<HelpArticleSummary> uncollected;
}

/// The help center's home: search, Ask AI, tabs, collections and articles.
class HelpCenterScreen extends StatelessWidget {
  const HelpCenterScreen({super.key, this.tabId});

  /// The tab to open; the first when null.
  final String? tabId;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MessengerPalette.of(context).page,
    body: AnnotatedRegion(
      value: MessengerPalette.of(context).overlay,
      child: HelpCenterView(tabId: tabId),
    ),
  );
}

/// The help center's home, as the messenger's help tab and inside [HelpCenterScreen]:
/// the title, search, Ask AI, the help center's tabs as filters, then its collections
/// and the articles outside them.
class HelpCenterView extends StatefulWidget {
  const HelpCenterView({super.key, this.tabId, this.showFeatured = true, this.onContactTeam});

  /// The tab to open; the first when null.
  final String? tabId;

  /// Show the tab's popular articles (the messenger's home already does).
  final bool showFeatured;

  /// What "Talk to the team" does. Default: the scope's [Agent44Scope.onContactTeam]
  /// (no button without either).
  final VoidCallback? onContactTeam;

  @override
  State<HelpCenterView> createState() => _HelpCenterViewState();
}

class _HelpCenterViewState extends State<HelpCenterView> {
  late String? _tabId = widget.tabId;
  Future<_HelpHome?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<_HelpHome?> _load() async {
    final help = Agent44Scope.of(context).client.help;
    final info = await help.info();
    if (info == null) return null;
    final tab = _tabId ?? (info.tabs.isEmpty ? null : info.tabs.first.id);
    final results = await Future.wait([
      help.collections(tabId: tab),
      widget.showFeatured ? help.articles(tabId: tab, featured: true) : Future.value(const <HelpArticleSummary>[]),
      help.articles(tabId: tab),
    ]);
    final collections = results[0] as List<HelpCollection>;
    final articles = results[2] as List<HelpArticleSummary>;
    return _HelpHome(info, collections, results[1] as List<HelpArticleSummary>, articles.where((a) => a.collectionId == null).toList());
  }

  /// Loads the help center again (for [tabId], when given). What's on screen stays
  /// until it has.
  Future<void> _reload({String? tabId}) async {
    if (tabId != null) _tabId = tabId;
    final next = _load();
    setState(() {
      _future = next;
    });
    await next.then((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    return FutureBuilder<_HelpHome?>(
      future: _future,
      builder: (context, snapshot) {
        // Until the help center first loads: the title bar (and its close button) in place, inside
        // the safe area, with placeholder rows under it. No search field over an empty page.
        final Widget body;
        if (!snapshot.hasError && snapshot.connectionState != ConnectionState.done && !snapshot.hasData) {
          body = const LoadingView();
        } else if (snapshot.hasError) {
          body = ErrorView(error: snapshot.error!, onRetry: _reload);
        } else if (snapshot.data == null) {
          body = EmptyView(glyph: Glyphs.document, message: strings.noResults);
        } else {
          body = RefreshIndicator(onRefresh: _reload, child: _content(context, snapshot.data!));
        }
        return BrandBackdrop(
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                MessengerColumn(child: MessengerTitleBar(title: strings.helpTitle)),
                Expanded(child: body),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context, _HelpHome home) {
    final scope = Agent44Scope.of(context);
    final strings = scope.strings;
    final palette = MessengerPalette.of(context);
    final topLevel = home.collections.where((c) => c.parentId == null).toList();
    final tabs = home.info.tabs;
    final selected = _tabId ?? (tabs.isEmpty ? null : tabs.first.id);
    final contact = widget.onContactTeam ?? (scope.onContactTeam == null ? null : () => scope.onContactTeam!(context));
    final sections = <Widget>[
      if (home.featured.isNotEmpty)
        MessengerSection(
          label: strings.featured,
          child: ArticleCard(articles: home.featured),
        ),
      if (topLevel.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final collection in topLevel)
              _CollectionRow(
                collection: collection,
                onTap: () => scope.push(context, CollectionScreen(collection: collection, all: home.collections)),
              ),
          ],
        ),
      if (home.uncollected.isNotEmpty)
        MessengerSection(
          label: strings.articles,
          child: ArticleList(articles: home.uncollected),
        ),
    ];
    return ListView(
      // The explicit padding stops the list adding the bottom inset itself.
      padding: EdgeInsets.only(top: 16, bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        MessengerColumn(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: MessengerLayout.of(context).gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_SearchField(hint: home.info.searchPlaceholder, onTap: () => scope.push(context, const HelpSearchScreen()))],
            ),
          ),
        ),
        if (tabs.length > 1)
          MessengerColumn(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(MessengerLayout.of(context).gutter, 12, MessengerLayout.of(context).gutter, 0),
              child: Row(
                children: [
                  for (final tab in tabs)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: _TabChip(
                        label: tab.name,
                        selected: tab.id == selected,
                        onTap: tab.id == selected ? null : () => _reload(tabId: tab.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        MessengerColumn(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: MessengerLayout.of(context).gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final section in sections) Padding(padding: const EdgeInsets.only(top: 20), child: section),
                if (sections.isEmpty) EmptyView(glyph: Glyphs.document, message: strings.noResults),
                if (contact != null) ...[
                  const SizedBox(height: 24),
                  // The way out when no article answers it: a full button, not a link.
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.strong,
                      foregroundColor: palette.onStrong,
                      minimumSize: const Size(double.infinity, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    onPressed: () {
                      scope.client.help.trackContactClick();
                      contact();
                    },
                    icon: const GlyphIcon(Glyphs.chat, size: 18),
                    label: Text(strings.contactTeam),
                  ),
                ],
                const SizedBox(height: 24),
                const PoweredByAgent44(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A collection in the help center's card: its name, description and article count.
class _CollectionRow extends StatelessWidget {
  const _CollectionRow({required this.collection, required this.onTap});
  final HelpCollection collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final strings = Agent44Scope.of(context).strings;
    final description = collection.description;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        collection.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: palette.text,
                          fontSize: 16,
                          height: 22 / 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (description != null && description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 15, height: 21 / 15),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        strings.articleCountLabel(collection.articleCount),
                        style: theme.textTheme.bodySmall?.copyWith(color: palette.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const MessengerChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the help center's tabs, as a filter: near-black when selected.
class _TabChip extends StatelessWidget {
  const _TabChip({required this.label, required this.selected, this.onTap});
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    // A 36-high pill in a 44-high tap area (large text makes both taller).
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Material(
              color: selected ? palette.strong : palette.card,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: selected ? palette.onStrong : palette.muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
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

/// A collection: its sub-collections, then its articles.
class CollectionScreen extends StatelessWidget {
  const CollectionScreen({super.key, required this.collection, required this.all});

  final HelpCollection collection;
  final List<HelpCollection> all;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final palette = MessengerPalette.of(context);
    final theme = Theme.of(context);
    final children = all.where((c) => c.parentId == collection.id).toList();
    return BrandBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: BrandBackdrop.appBar(context, title: Text(collection.name)),
        body: AsyncView<List<HelpArticleSummary>>(
          load: () => scope.client.help.articles(collectionId: collection.id),
          builder: (context, articles, reload) => RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: EdgeInsets.fromLTRB(0, 8, 0, 32 + MediaQuery.paddingOf(context).bottom),
              children: [
                MessengerColumn(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: MessengerLayout.of(context).gutter),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (collection.description != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(collection.description!, style: theme.textTheme.bodyLarge?.copyWith(color: palette.muted)),
                          ),
                        if (children.isNotEmpty) ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final child in children)
                                _CollectionRow(
                                  collection: child,
                                  onTap: () => scope.push(context, CollectionScreen(collection: child, all: all)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (articles.isEmpty && children.isEmpty) EmptyView(glyph: Glyphs.document, message: scope.strings.noResults),
                        if (articles.isNotEmpty) ArticleList(articles: articles),
                      ],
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
}

/// Articles in a card, each opening [ArticleScreen].
class ArticleCard extends StatelessWidget {
  const ArticleCard({super.key, required this.articles});
  final List<HelpArticleSummary> articles;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    return MessengerCard(
      children: [
        for (final article in articles)
          MessengerRow(
            icon: Glyphs.document,
            title: article.title,
            onTap: () => scope.push(context, ArticleScreen(articleId: article.id, title: article.title, url: article.url)),
          ),
      ],
    );
  }
}

/// Articles as rows on the page, with no card around them, each opening [ArticleScreen].
class ArticleList extends StatelessWidget {
  const ArticleList({super.key, required this.articles});
  final List<HelpArticleSummary> articles;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final article in articles)
          Semantics(
            button: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => scope.push(context, ArticleScreen(articleId: article.id, title: article.title, url: article.url)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        GlyphIcon(Glyphs.document, size: 20, color: palette.muted),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            article.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w500),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const MessengerChevron(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The help center's search, drawn as a field: tapping it opens the search.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.hint, required this.onTap});
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Semantics(
      button: true,
      label: hint,
      child: Material(
        color: palette.card,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            child: Row(
              children: [
                GlyphIcon(Glyphs.search, size: 20, color: palette.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: palette.muted, fontSize: 16),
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
}
