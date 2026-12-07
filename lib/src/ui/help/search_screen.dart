import 'dart:async';

import '../../models/help.dart';
import '../common.dart';
import '../glyphs.dart';
import '../material.dart';
import '../material_fallback.dart';
import '../messenger/conversation_screen.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';
import 'article_screen.dart';

/// Search the help center as you type: the matching articles, with what matched
/// highlighted, then a button that starts a conversation.
class HelpSearchScreen extends StatefulWidget {
  const HelpSearchScreen({super.key, this.initialQuery = '', this.onContactTeam});

  final String initialQuery;

  /// What "Send us a message" under the results does, given the search's context.
  /// Default: the scope's [Agent44Scope.onContactTeam], else a new conversation.
  final void Function(BuildContext context)? onContactTeam;

  @override
  State<HelpSearchScreen> createState() => _HelpSearchScreenState();
}

class _HelpSearchScreenState extends State<HelpSearchScreen> {
  late final _controller = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  String _query = '';

  /// The latest search's articles; they stay on screen while the next one loads.
  List<HelpArticleSummary>? _results;

  /// The query [_results] are for, which highlights them.
  String _resultsQuery = '';
  Object? _error;
  bool _loading = false;

  /// Goes up with each search, so an older one that finishes late is ignored.
  int _searches = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    if (widget.initialQuery.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _search(widget.initialQuery));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(value));
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    _search('');
  }

  Future<void> _search(String value, {bool again = false}) async {
    if (!mounted) return;
    final q = value.trim();
    if (q == _query && !again) return;
    final search = ++_searches;
    setState(() {
      _query = q;
      _error = null;
      _loading = q.length >= 2;
      if (q.length < 2) _results = null;
    });
    if (q.length < 2) return;
    try {
      final results = await Agent44Scope.of(context).client.help.search(q);
      if (!mounted || search != _searches) return;
      setState(() {
        _results = results;
        _resultsQuery = q;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || search != _searches) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _contactTeam() {
    final scope = Agent44Scope.of(context);
    scope.client.help.trackContactClick().ignore();
    if (widget.onContactTeam != null) {
      widget.onContactTeam!(context);
    } else if (scope.onContactTeam != null) {
      scope.onContactTeam!(context);
    } else {
      scope.push(context, const ConversationScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final gutter = MessengerLayout.of(context).gutter;
    return Scaffold(
      backgroundColor: pageBackground(context),
      body: AnnotatedRegion(
        value: palette.overlay,
        child: BrandBackdrop(
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                MessengerColumn(child: MessengerTitleBar(title: strings.searchTitle)),
                MessengerColumn(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 0),
                    child: _SearchField(
                      controller: _controller,
                      hint: strings.searchHelp,
                      clearLabel: strings.clearSearch,
                      onChanged: _onChanged,
                      onSubmitted: _search,
                      onClear: _clear,
                    ),
                  ),
                ),
                SizedBox(
                  height: 2,
                  child: _loading && _results != null
                      ? LinearProgressIndicator(minHeight: 2, color: palette.brand, backgroundColor: Colors.transparent)
                      : null,
                ),
                Expanded(
                  child: MediaQuery.removePadding(context: context, removeTop: true, child: _body(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final gutter = MessengerLayout.of(context).gutter;
    if (_error != null) return ErrorView(error: _error!, onRetry: () => _search(_query, again: true));
    final results = _results;
    if (results == null) return _loading ? const LoadingView() : const SizedBox.shrink();
    return ListView(
      // The explicit padding stops the list adding the bottom inset itself.
      padding: EdgeInsets.fromLTRB(0, 14, 0, 24 + MediaQuery.paddingOf(context).bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        MessengerColumn(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        GlyphIcon(Glyphs.search, size: 32, color: palette.muted, strokeWidth: 1.6),
                        const SizedBox(height: 10),
                        Text(
                          strings.noResults,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: palette.muted, fontSize: 15),
                        ),
                      ],
                    ),
                  )
                else
                  MessengerSection(
                    label: '${strings.articles} · ${results.length}',
                    child: MessengerCard(
                      children: [for (final article in results) _ResultRow(article: article, query: _resultsQuery)],
                    ),
                  ),
                const SizedBox(height: 24),
                MessengerSectionLabel(strings.cantFindIt),
                MessengerSendButton(label: strings.newConversation, onPressed: _contactTeam),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The search field: white, with a search icon, and a button that empties it while
/// it has text. Focused, its border and icon take the brand colour, with a faint halo.
class _SearchField extends StatefulWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final focused = _focus.hasFocus;
    final text = Theme.of(context).textTheme.bodyLarge?.copyWith(color: palette.text, fontSize: 16);
    final radius = BorderRadius.circular(16);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: color, width: width),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: focused ? palette.brandTint : palette.brandTint.withValues(alpha: 0), spreadRadius: 4)],
      ),
      child: TextField(
        contextMenuBuilder: sdkTextFieldContextMenu,
        controller: widget.controller,
        focusNode: _focus,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: text,
        cursorColor: palette.brand,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: text?.copyWith(color: palette.muted),
          prefixIcon: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
            child: GlyphIcon(Glyphs.search, size: 22, color: focused ? palette.brandText : palette.muted, strokeWidth: 2),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          suffixIcon: widget.controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: widget.clearLabel,
                  icon: GlyphIcon(Glyphs.close, size: 20, color: palette.muted),
                  onPressed: widget.onClear,
                ),
          filled: true,
          fillColor: palette.card,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          border: border(palette.border, 1),
          enabledBorder: border(palette.border, 1),
          focusedBorder: border(palette.brand, 1.5),
        ),
      ),
    );
  }
}

/// One matching article: its title and the passage that matched, with the words
/// searched for highlighted, and a chevron.
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.article, required this.query});
  final HelpArticleSummary article;
  final String query;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final highlight = TextStyle(color: palette.onBrandTint, backgroundColor: palette.brandTint, fontWeight: FontWeight.w700);
    final snippet = article.snippet;
    final excerpt = article.excerpt;
    final InlineSpan? detail = snippet != null && snippet.isNotEmpty
        ? _markedSpan(snippet, highlight)
        : (excerpt == null || excerpt.isEmpty ? null : TextSpan(text: excerpt));
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => scope.push(context, ArticleScreen(articleId: article.id, title: article.title, url: article.url)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      _termsSpan(article.title, query, highlight),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: palette.text,
                        fontSize: 16,
                        height: 22 / 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 4),
                      Text.rich(
                        detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted, fontSize: 14, height: 20 / 14),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              MessengerChevron(color: palette.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A search snippet with its «matches» in [highlight].
TextSpan _markedSpan(String snippet, TextStyle highlight) {
  final spans = <TextSpan>[];
  var last = 0;
  for (final match in RegExp('«([^»]*)»').allMatches(snippet)) {
    if (match.start > last) spans.add(TextSpan(text: snippet.substring(last, match.start)));
    spans.add(TextSpan(text: match.group(1), style: highlight));
    last = match.end;
  }
  if (last < snippet.length) spans.add(TextSpan(text: snippet.substring(last)));
  return TextSpan(children: spans);
}

/// [text] with each word of [query] (ignoring case) in [highlight].
TextSpan _termsSpan(String text, String query, TextStyle highlight) {
  final terms = query.split(RegExp(r'\s+')).where((t) => t.length >= 2).map(RegExp.escape).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  if (terms.isEmpty) return TextSpan(text: text);
  final spans = <TextSpan>[];
  var last = 0;
  for (final match in RegExp(terms.join('|'), caseSensitive: false, unicode: true).allMatches(text)) {
    if (match.start > last) spans.add(TextSpan(text: text.substring(last, match.start)));
    spans.add(TextSpan(text: match.group(0), style: highlight));
    last = match.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(children: spans);
}
