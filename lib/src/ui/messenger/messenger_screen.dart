import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;

import '../../agent44.dart';
import '../../content/doc.dart';
import '../../models/conversation.dart';
import '../../models/engagement.dart';
import '../../models/help.dart';
import '../../models/messenger.dart';
import '../common.dart';
import '../engagement/changelog_screen.dart';
import '../engagement/post_screen.dart';
import '../help/article_screen.dart';
import '../help/help_center_screen.dart';
import '../glyphs.dart';
import '../material.dart';
import '../motion.dart';
import '../scope.dart';
import '../strings.dart';
import 'conversation_list.dart';
import 'conversation_screen.dart';
import 'messenger_style.dart';

export 'conversation_list.dart' show ConversationListScreen, ConversationListView;

/// The messenger's tabs, along its bottom.
enum MessengerTab { home, messages, help, updates }

class _Home {
  const _Home(this.settings, this.conversations, this.featured, this.posts, this.changelog, this.changelogMedia);
  final MessengerSettings settings;
  final List<Conversation> conversations;
  final List<HelpArticleSummary> featured;
  final List<Post> posts;
  final List<ChangelogEntry> changelog;
  final MediaResolver changelogMedia;

  bool get hasHelp => settings.showHelp && settings.helpCenter != null;
  bool get hasUpdates => settings.showUpdates && changelog.isNotEmpty;

  List<MessengerTab> get tabs => [
    MessengerTab.home,
    MessengerTab.messages,
    if (hasHelp) MessengerTab.help,
    if (hasUpdates) MessengerTab.updates,
  ];
}

/// The messenger: tabs for the home (greeting, the latest conversation, popular
/// articles, news and the newest update), the user's conversations, the help center
/// and the changelog. Help shows when the workspace has a help center, and updates
/// when the changelog has any.
class MessengerScreen extends StatefulWidget {
  const MessengerScreen({super.key, this.initialTab = MessengerTab.home});

  /// The tab to open on; the home when the workspace doesn't have that one.
  final MessengerTab initialTab;

  @override
  State<MessengerScreen> createState() => _MessengerScreenState();
}

class _MessengerScreenState extends State<MessengerScreen> {
  /// The last home that loaded. It stays on screen while the next one loads, and when
  /// that one fails.
  _Home? _home;

  /// Why the first load failed, shown in place of the messenger until a load works.
  Object? _error;

  /// The load under way, if any.
  Future<void>? _loading;

  /// Goes up with every load: only the newest one's answer is shown.
  int _generation = 0;

  StreamSubscription<void>? _identity;
  late MessengerTab _tab = widget.initialTab;

  /// The tabs opened so far: each is built the first time it's shown, then kept.
  final _opened = <MessengerTab>{};

  /// Goes up whenever the conversations may have changed, so the messages tab reloads.
  int _conversationsRevision = 0;

  /// How many conversations have unread replies, for the messages tab's badge. It's
  /// [Agent44.unreadCount] when this is the SDK's own client (pushed or embedded), so the
  /// launcher and pushes agree with the messenger; otherwise the messenger's own.
  ValueNotifier<int>? _unread;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = Agent44Scope.of(context).client;
    _unread ??= Agent44.isConfigured && identical(Agent44.client, client) ? Agent44.unreadCount : ValueNotifier<int>(0);
    if (_generation == 0) _loading = _track(_load());
    _identity ??= client.identityChanges.listen((_) => _reload());
  }

  @override
  void dispose() {
    _identity?.cancel();
    if (!identical(_unread, Agent44.unreadCount)) _unread?.dispose();
    super.dispose();
  }

  /// Loads the home again. What's on screen stays until it has, and when it fails (a
  /// snack bar says why). With [join], a load already under way is joined instead of
  /// starting another one.
  Future<void> _reload({bool join = false}) {
    final loading = _loading;
    if (join && loading != null) return loading;
    if (!mounted) return Future.value();
    setState(() {
      _error = null;
      _conversationsRevision++;
    });
    return _loading = _track(_load());
  }

  /// Shows what [load] brings, unless a newer load has started meanwhile. Never fails.
  Future<void> _track(Future<_Home> load) {
    final generation = ++_generation;
    return load
        .then<void>(
          (home) {
            if (!mounted || generation != _generation) return;
            setState(() {
              _home = home;
              _error = null;
              // The tab asked for may not be there (updates without any): the home shows instead,
              // and is kept like any tab opened.
              if (!home.tabs.contains(_tab)) _tab = MessengerTab.home;
              _opened.add(_tab);
            });
            _unread!.value = home.conversations.where((c) => c.unread).length;
          },
          onError: (Object error) {
            if (!mounted || generation != _generation) return;
            if (_home == null) {
              setState(() => _error = error);
            } else {
              _showReloadError(error);
            }
          },
        )
        .whenComplete(() {
          if (generation == _generation) _loading = null;
        });
  }

  /// A reload failed with the home on screen: it stays, and a snack bar says why.
  void _showReloadError(Object error) {
    final scope = Agent44Scope.of(context);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(scope.describe(error)),
          // The snack bar can outlive the screen.
          action: SnackBarAction(label: scope.strings.retry, onPressed: () => mounted ? _reload() : null),
        ),
      );
  }

  Future<_Home> _load() async {
    final client = Agent44Scope.of(context).client;
    // Help, news and the changelog are extras: the home still opens when they fail.
    final settings = client.conversations.settings();
    final conversations = client.conversations.list();
    // Awaited below, but only once settings and the changelog are in: if one of those throws first,
    // or it fails before then, its error must not reach the zone (the app's crash reporting).
    unawaited(conversations.then<void>((_) {}, onError: (Object _) {}));
    final featured = settings
        .then((s) => s.showHelp && s.helpCenter != null ? client.help.articles(featured: true) : Future.value(const <HelpArticleSummary>[]))
        .then<List<HelpArticleSummary>>((v) => v, onError: (Object _) => const <HelpArticleSummary>[]);
    final posts = client.engagement.posts().then<List<Post>>((v) => v.$1, onError: (Object _) => const <Post>[]);
    final changelog = client.engagement.changelog(limit: 1).then<ChangelogPage?>((page) => page, onError: (Object _) => null);
    final page = await changelog;
    final news = await posts;
    // For the dashboard's analytics: what the home puts on screen (once each per session).
    for (final post in news.take(3)) {
      unawaited(client.engagement.trackPost(post.id, InAppMessageEvent.shown));
    }
    if (page != null && page.entries.isNotEmpty) {
      unawaited(client.engagement.trackChangelog(page.entries.first.id, InAppMessageEvent.shown));
    }
    return _Home(
      await settings,
      await conversations,
      await featured,
      news,
      // A changelog that fails to load keeps the last one known, so the updates tab doesn't come and go.
      page?.entries ?? _home?.changelog ?? const [],
      page?.media ?? _home?.changelogMedia ?? MediaResolver.none,
    );
  }

  void _select(MessengerTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _opened.add(tab);
    });
    // Back home, it shows what changed meanwhile (a conversation started from messages),
    // without starting another load while one is under way.
    if (tab == MessengerTab.home) _reload(join: true);
  }

  Future<void> _startConversation(BuildContext context) async {
    await Agent44Scope.of(context).push(context, const ConversationScreen());
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Scaffold(
      backgroundColor: pageBackground(context),
      body: AnnotatedRegion(
        // The tab bar's colour runs on under Android's navigation bar, not a black strip.
        value: palette.overlay.copyWith(
          systemNavigationBarColor: palette.card,
          systemNavigationBarDividerColor: palette.card,
          systemNavigationBarIconBrightness: ThemeData.estimateBrightnessForColor(palette.card) == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= messengerRailWidth;
            return MessengerLayoutScope(
              layout: wide ? MessengerLayout.expanded : MessengerLayout.compact,
              child: Builder(
                builder: (context) {
                  final home = _home;
                  if (home == null) {
                    final gutter = MessengerLayout.of(context).gutter;
                    return BrandBackdrop(
                      child: SafeArea(
                        child: Column(
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 0),
                              child: const Align(alignment: AlignmentDirectional.centerEnd, child: MessengerCloseButton()),
                            ),
                            Expanded(
                              child: _error != null ? ErrorView(error: _error!, onRetry: _reload) : const LoadingView(),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final tabs = home.tabs;
                  final current = tabs.contains(_tab) ? _tab : MessengerTab.home;
                  final pages = IndexedStack(
                    index: tabs.indexOf(current),
                    sizing: StackFit.expand,
                    children: [
                      for (final tab in tabs)
                        TickerMode(
                          enabled: tab == current,
                          // The page fades in and rises 4 pt each time its tab is picked (M3).
                          child: Agent44Enter(
                            kind: Agent44EnterKind.tab,
                            animate: false,
                            replay: tab == current,
                            child: _opened.contains(tab) || tab == current ? _page(context, tab, home) : const SizedBox.shrink(),
                          ),
                        ),
                    ],
                  );
                  if (wide && WebPageScope.maybeOf(context) != null) {
                    // A wide browser window: the tabs float in a bar at the bottom, over
                    // the pages, which keep room for it below their content.
                    final media = MediaQuery.of(context);
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: MediaQuery(
                            data: media.copyWith(padding: media.padding.copyWith(bottom: media.padding.bottom + _FloatingTabBar.clearance)),
                            child: pages,
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 20 + media.padding.bottom,
                          child: Center(
                            child: _FloatingTabBar(tabs: tabs, current: current, unread: _unread!, onSelect: _select),
                          ),
                        ),
                      ],
                    );
                  }
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _NavigationRail(settings: home.settings, tabs: tabs, current: current, unread: _unread!, onSelect: _select),
                        // The rail takes the inset on its side.
                        Expanded(
                          child: MediaQuery.removePadding(
                            context: context,
                            removeLeft: Directionality.of(context) == TextDirection.ltr,
                            removeRight: Directionality.of(context) == TextDirection.rtl,
                            child: pages,
                          ),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      // The navigation bar below takes the bottom inset.
                      Expanded(
                        child: MediaQuery.removePadding(context: context, removeBottom: true, child: pages),
                      ),
                      _NavigationBar(tabs: tabs, current: current, unread: _unread!, onSelect: _select),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _page(BuildContext context, MessengerTab tab, _Home home) => switch (tab) {
    MessengerTab.home => _HomeTab(
      home: home,
      onReload: _reload,
      onStart: () => _startConversation(context),
      onOpenUpdates: home.hasUpdates ? () => _select(MessengerTab.updates) : null,
    ),
    MessengerTab.messages => ConversationListView(settings: home.settings, revision: _conversationsRevision, onChanged: () => _reload()),
    MessengerTab.help => HelpCenterView(showFeatured: false, onContactTeam: () => _startConversation(context)),
    MessengerTab.updates => const ChangelogView(),
  };
}

/// From this width the messenger has a navigation rail at the side instead of the bar
/// at the bottom, and the home has two columns.
const messengerRailWidth = 600.0;

/// A tab's icon and label.
(Glyph, String) _tabLook(MessengerTab tab, Agent44Strings strings) => switch (tab) {
  MessengerTab.home => (Glyphs.home, strings.homeTab),
  MessengerTab.messages => (Glyphs.chat, strings.messengerTitle),
  MessengerTab.help => (Glyphs.help, strings.helpTitle),
  MessengerTab.updates => (Glyphs.megaphone, strings.updatesTab),
};

/// A tab's icon. The messages tab's carries a badge with how many conversations have
/// unread replies.
class _TabIcon extends StatelessWidget {
  const _TabIcon({required this.tab, required this.glyph, required this.size, required this.color, required this.unread});
  final MessengerTab tab;
  final Glyph glyph;
  final double size;
  final Color color;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final icon = GlyphIcon(glyph, size: size, color: color);
    if (tab != MessengerTab.messages) return icon;
    // The count keeps its size, like the icon it sits on (and like the platforms' own
    // tab badges): grown with large text it covered the icon and was cut off by the
    // rail's tile. Screen readers get the count from the tab's label.
    return Badge(
      isLabelVisible: unread > 0,
      label: Text(unread > 9 ? '9+' : '$unread', textScaler: TextScaler.noScaling),
      child: icon,
    );
  }
}

/// [label] for screen readers, with the unread count on the messages tab.
String _tabSemanticsLabel(MessengerTab tab, String label, int unread, Agent44Strings strings) =>
    tab == MessengerTab.messages && unread > 0 ? '$label, ${strings.unreadConversationsLabel(unread)}' : label;

/// The messenger's side navigation on tablets: the workspace's logo, then an icon and
/// a label per tab, the current one on a faint brand-colour block.
class _NavigationRail extends StatelessWidget {
  const _NavigationRail({required this.settings, required this.tabs, required this.current, required this.unread, required this.onSelect});
  final MessengerSettings settings;
  final List<MessengerTab> tabs;
  final MessengerTab current;

  /// For the messages tab's badge.
  final ValueListenable<int> unread;
  final ValueChanged<MessengerTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final ltr = Directionality.of(context) == TextDirection.ltr;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        border: BorderDirectional(end: BorderSide(color: palette.border)),
      ),
      child: SafeArea(
        left: ltr,
        right: !ltr,
        child: SizedBox(
          width: 88,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 16),
            child: Column(
              children: [
                MessengerLogoTile(settings: settings, size: 34),
                const SizedBox(height: 24),
                for (final tab in tabs)
                  ValueListenableBuilder<int>(
                    valueListenable: unread,
                    builder: (context, unread, _) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _TabTile(tab: tab, selected: tab == current, unread: unread, onSelect: onSelect),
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

/// A tab in [_NavigationRail] and [_FloatingTabBar]: its icon over its label, on a
/// faint brand-colour block when [selected].
class _TabTile extends StatelessWidget {
  const _TabTile({required this.tab, required this.selected, required this.unread, required this.onSelect});
  final MessengerTab tab;
  final bool selected;
  final int unread;
  final ValueChanged<MessengerTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final strings = Agent44Scope.of(context).strings;
    final theme = Theme.of(context);
    final color = selected ? palette.onBrandTint : palette.muted;
    final (icon, label) = _tabLook(tab, strings);
    return Semantics(
      button: true,
      selected: selected,
      label: _tabSemanticsLabel(tab, label, unread, strings),
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.brandTint : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(tab),
          // At least 58 high; large text makes it taller.
          child: Container(
            width: 72,
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _TabIcon(tab: tab, glyph: icon, size: 22, color: color, unread: unread),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(color: color, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The messenger's tabs in a wide browser window: a rounded bar floating at the bottom
/// of the window, over the page.
class _FloatingTabBar extends StatelessWidget {
  const _FloatingTabBar({required this.tabs, required this.current, required this.unread, required this.onSelect});
  final List<MessengerTab> tabs;
  final MessengerTab current;

  /// For the messages tab's badge.
  final ValueListenable<int> unread;
  final ValueChanged<MessengerTab> onSelect;

  /// The room pages keep below their content for the bar: its height and the gap under it.
  static const clearance = 96.0;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: ValueListenableBuilder<int>(
          valueListenable: unread,
          builder: (context, unread, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, tab) in tabs.indexed) ...[
                if (i > 0) const SizedBox(width: 4),
                _TabTile(tab: tab, selected: tab == current, unread: unread, onSelect: onSelect),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The messenger's bottom navigation: an icon and a label per tab, the current one in
/// the brand colour.
class _NavigationBar extends StatelessWidget {
  const _NavigationBar({required this.tabs, required this.current, required this.unread, required this.onSelect});
  final List<MessengerTab> tabs;
  final MessengerTab current;

  /// For the messages tab's badge.
  final ValueListenable<int> unread;
  final ValueChanged<MessengerTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final strings = Agent44Scope.of(context).strings;
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: SafeArea(
        top: false,
        child: MessengerColumn(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                for (final tab in tabs)
                  Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: unread,
                      builder: (context, unread, _) {
                        final selected = tab == current;
                        final color = selected ? palette.brandText : palette.muted;
                        final (icon, label) = _tabLook(tab, strings);
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: _tabSemanticsLabel(tab, label, unread, strings),
                          excludeSemantics: true,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => onSelect(tab),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _TabIcon(tab: tab, glyph: icon, size: 24, color: color, unread: unread),
                                  const SizedBox(height: 3),
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium?.copyWith(color: color, fontSize: 12, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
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

/// The home tab: the workspace's logo and name, the greeting, the button that starts
/// a conversation, then the latest conversation (the latest unread one, if any), popular
/// articles, news and the newest update.
class _HomeTab extends StatelessWidget {
  const _HomeTab({required this.home, required this.onReload, required this.onStart, this.onOpenUpdates});
  final _Home home;
  final Future<void> Function() onReload;
  final VoidCallback onStart;
  final VoidCallback? onOpenUpdates;

  @override
  Widget build(BuildContext context) {
    final layout = MessengerLayout.of(context);
    final start = MessengerSendButton(label: Agent44Scope.of(context).strings.newConversation, onPressed: onStart);
    final availability = _availability(context);
    final Widget body;
    if (layout.wide) {
      // Conversations and news on the start side, help and updates on the end side.
      var first = <Widget>[?_recent(context), ?_news(context)];
      var second = <Widget>[?_articles(context), ?_update(context, large: true)];
      if (first.isEmpty || second.isEmpty) {
        final all = [...first, ...second];
        first = [for (var i = 0; i < all.length; i += 2) all[i]];
        second = [for (var i = 1; i < all.length; i += 2) all[i]];
      }
      Widget column(List<Widget> sections) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final section in sections) Padding(padding: const EdgeInsets.only(top: 24), child: section)],
      );
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Title(settings: home.settings),
          const SizedBox(height: 16),
          _Greeting(settings: home.settings),
          const SizedBox(height: 24),
          _Columns(
            start: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [start, ?availability]),
            end: const SizedBox.shrink(),
          ),
          const SizedBox(height: 8),
          _Columns(start: column(first), end: column(second)),
        ],
      );
    } else {
      final sections = <Widget>[?_recent(context), ?_articles(context), ?_news(context), ?_update(context)];
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Brand(settings: home.settings),
          const SizedBox(height: 32),
          _Greeting(settings: home.settings),
          const SizedBox(height: 24),
          start,
          ?availability,
          for (final section in sections) Padding(padding: const EdgeInsets.only(top: 24), child: section),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: onReload,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Stack(
              // The gradient runs on behind the sections below the header.
              clipBehavior: Clip.none,
              children: [
                const Positioned(left: 0, top: 0, right: 0, height: 440, child: BrandGradient()),
                const Positioned(left: 0, top: 0, right: 0, height: 440, child: BrandDots()),
                SafeArea(
                  bottom: false,
                  child: MessengerColumn(
                    child: Padding(padding: EdgeInsets.fromLTRB(layout.gutter, layout.wide ? 28 : 12, layout.gutter, 0), child: body),
                  ),
                ),
              ],
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              // Clear of the home indicator on tablets; on phones the navigation bar takes it.
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 32, 16, 12 + MediaQuery.paddingOf(context).bottom),
                child: const PoweredByAgent44(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// When the team replies (or that the AI agent answers now), with a dot, under the
  /// button.
  Widget? _availability(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final s = home.settings;
    final status = s.aiAgentName != null && !s.teamOnline ? strings.aiAnswersNow(s.aiAgentName!) : s.expectedReply;
    if (status.isEmpty) return null;
    final available = s.teamOnline || s.aiAgentName != null;
    final palette = MessengerPalette.of(context);
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 13, height: 18 / 13);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5, left: 2, right: 2),
            decoration: BoxDecoration(shape: BoxShape.circle, color: available ? const Color(0xFF2FD072) : const Color(0xFFF5B82E)),
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(status, style: style)),
        ],
      ),
    );
  }

  /// The newest conversation with a reply the user hasn't read, else the newest one.
  Widget? _recent(BuildContext context) {
    if (home.conversations.isEmpty) return null;
    final conversation = home.conversations.firstWhere((c) => c.unread, orElse: () => home.conversations.first);
    return MessengerSection(
      label: Agent44Scope.of(context).strings.recentMessage,
      child: _RecentConversation(conversation: conversation, onReturn: onReload),
    );
  }

  Widget? _articles(BuildContext context) {
    if (!home.hasHelp || home.featured.isEmpty) return null;
    final scope = Agent44Scope.of(context);
    return MessengerSection(
      label: scope.strings.featured,
      child: MessengerCard(
        children: [
          for (final article in home.featured.take(3))
            MessengerRow(
              icon: Glyphs.document,
              title: article.title,
              onTap: () => scope.push(context, ArticleScreen(articleId: article.id, title: article.title, url: article.url)),
            ),
        ],
      ),
    );
  }

  Widget? _news(BuildContext context) {
    if (home.posts.isEmpty) return null;
    final scope = Agent44Scope.of(context);
    return MessengerSection(
      label: scope.strings.latestNews,
      child: MessengerCard(
        children: [
          for (final post in home.posts.take(3))
            MessengerRow(
              title: post.title,
              subtitle: post.excerpt,
              onTap: () => scope.push(context, PostScreen(postId: post.id, title: post.title)),
            ),
        ],
      ),
    );
  }

  Widget? _update(BuildContext context, {bool large = false}) {
    if (home.changelog.isEmpty) return null;
    final scope = Agent44Scope.of(context);
    final entry = home.changelog.first;
    return MessengerSection(
      label: scope.strings.latestUpdates,
      child: _UpdateCard(
        large: large,
        entry: entry,
        media: home.changelogMedia,
        onTap: () => scope.push(context, ChangelogEntryScreen(entryId: entry.id, title: entry.title)),
      ),
    );
  }
}

/// Two equal columns, [start] and [end], side by side.
class _Columns extends StatelessWidget {
  const _Columns({required this.start, required this.end});
  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: start),
      const SizedBox(width: 20),
      Expanded(child: end),
    ],
  );
}

/// The phone home's top: the workspace's logo and name, and the close button.
class _Brand extends StatelessWidget {
  const _Brand({required this.settings});
  final MessengerSettings settings;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        MessengerLogoTile(settings: settings),
        const SizedBox(width: 10),
        Expanded(child: _Name(settings: settings)),
        const MessengerCloseButton(),
      ],
    ),
  );
}

/// The tablet home's top: the workspace's name (its logo is on the rail) and the
/// close button.
class _Title extends StatelessWidget {
  const _Title({required this.settings});
  final MessengerSettings settings;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        Expanded(child: _Name(settings: settings)),
        const MessengerCloseButton(),
      ],
    ),
  );
}

class _Name extends StatelessWidget {
  const _Name({required this.settings});
  final MessengerSettings settings;

  @override
  Widget build(BuildContext context) => Text(
    settings.name.trim(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(color: MessengerPalette.of(context).text, fontSize: 15, fontWeight: FontWeight.w600),
  );
}

/// The workspace's greeting ("Hi there!" and a waving hand) over "How can we help?" in grey.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.settings});
  final MessengerSettings settings;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final style = Theme.of(
      context,
    ).textTheme.headlineMedium?.copyWith(fontSize: 28, height: 34 / 28, fontWeight: FontWeight.w500, letterSpacing: -0.56);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: GreetingText(settings.greeting, style: style?.copyWith(color: palette.text)),
        ),
        Text(strings.startCardTitle, style: style?.copyWith(color: palette.muted)),
      ],
    );
  }
}

/// The latest conversation: its last message and when it was sent, bold with a dot
/// when unread.
class _RecentConversation extends StatelessWidget {
  const _RecentConversation({required this.conversation, required this.onReturn});
  final Conversation conversation;
  final Future<void> Function() onReturn;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final c = conversation;
    final preview = c.lastMessagePreview ?? '';
    final text = preview.isEmpty ? (c.subject ?? scope.strings.messengerTitle) : preview;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: palette.border),
    );
    return Semantics(
      button: true,
      child: Material(
        color: palette.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await scope.push(context, ConversationScreen(conversationId: c.id));
            await onReturn();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ConversationIcon(size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.text,
                      fontSize: 15,
                      height: 20 / 15,
                      fontWeight: c.unread ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      shortTime(c.lastMessageAt, scope.strings),
                      style: theme.textTheme.bodySmall?.copyWith(color: palette.muted, fontSize: 13, height: 20 / 13),
                    ),
                    if (c.unread)
                      Semantics(
                        label: scope.strings.unreadReply,
                        child: Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(top: 4),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: palette.brand),
                        ),
                      ),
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

/// The newest changelog update on the home: its image when it has one (a placeholder
/// only if that fails to load), title and summary.
class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.entry, required this.media, required this.onTap, this.large = false});
  final ChangelogEntry entry;

  /// The image across the top, above the title, instead of a thumbnail beside it.
  final bool large;
  final MediaResolver media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: palette.border),
    );
    final summary = changelogSummary(entry);
    final src = entry.image ?? firstImageSrc(entry.doc);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final placeholder = Center(
      child: GlyphIcon(Glyphs.image, size: large ? 28 : 24, color: palette.muted),
    );
    final title = Text(
      entry.title,
      maxLines: large ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(color: palette.text, fontSize: large ? 16 : 15, fontWeight: FontWeight.w600),
    );
    final description = summary.isEmpty
        ? null
        : Text(
            summary,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 14, height: 19 / 14),
          );
    if (large) {
      return Semantics(
        button: true,
        child: Material(
          color: palette.card,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // No image in the update: no grey box where one would go.
                  if (src != null)
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 2.1,
                          child: ColoredBox(
                            color: palette.chip,
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final url = media.resolve(src, width: box.maxWidth, pixelRatio: pixelRatio);
                                return url == null
                                    ? placeholder
                                    : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, src == null ? 6 : 14, 4, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        if (description != null) ...[const SizedBox(height: 4), description],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final url = media.resolve(src, width: 64, pixelRatio: pixelRatio);
    return Semantics(
      button: true,
      child: Material(
        color: palette.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (src != null)
                  ExcludeSemantics(
                    child: Container(
                      width: 64,
                      height: 64,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: palette.chip, borderRadius: BorderRadius.circular(12)),
                      child: url == null ? placeholder : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
                    ),
                  ),
                if (src != null) const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      if (description != null) ...[const SizedBox(height: 2), description],
                    ],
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
