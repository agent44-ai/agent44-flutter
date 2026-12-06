import 'dart:async';

import '../../models/help.dart';
import '../common.dart';
import '../material.dart';
import '../material_fallback.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';
import 'article_screen.dart';

/// Ask AI: an answer from the help center, streamed as it's written, citing its
/// sources as [n]. When nothing answers the question, offers to contact the team.
class AskAiScreen extends StatefulWidget {
  const AskAiScreen({super.key, this.intro = '', this.initialQuestion});

  final String intro;
  final String? initialQuestion;

  @override
  State<AskAiScreen> createState() => _AskAiScreenState();
}

enum _Phase { idle, thinking, answering, done, noAnswer, failed }

class _AskAiScreenState extends State<AskAiScreen> {
  final _controller = TextEditingController();
  StreamSubscription<AskEvent>? _subscription;
  _Phase _phase = _Phase.idle;
  String _question = '';
  String _answer = '';
  List<AskSource> _sources = const [];

  /// Why the answer failed: an [AskFailed], or an error from the stream itself.
  Object? _failure;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuestion != null) WidgetsBinding.instance.addPostFrameCallback((_) => _ask(widget.initialQuestion!));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _ask(String question) {
    final q = question.trim();
    if (q.length < 3) return;
    // A new question replaces the one being answered: its late events are dropped.
    _subscription?.cancel();
    _controller.clear();
    setState(() {
      _question = q;
      _answer = '';
      _sources = const [];
      _failure = null;
      _phase = _Phase.thinking;
    });
    _subscription = Agent44Scope.of(context).client.help
        .ask(q)
        .listen(
          (event) {
            if (!mounted) return;
            setState(() {
              switch (event) {
                case AskSources(:final sources):
                  // A second, empty sources event after text means the model declined.
                  _sources = sources;
                  if (sources.isEmpty) _answer = '';
                case AskDelta(:final text):
                  _answer += text;
                  _phase = _Phase.answering;
                case AskDone(:final answered):
                  _phase = answered && _answer.isNotEmpty ? _Phase.done : _Phase.noAnswer;
                case AskFailed():
                  _phase = _Phase.failed;
                  _failure = event;
              }
            });
          },
          // HelpApi.ask doesn't end with an error, but a custom client might: show it, never rethrow
          // (an uncaught error would reach the app's crash reporter as an SDK crash).
          onError: (Object error) => _fail(error),
          // Ending without AskDone or AskFailed is an unfinished answer.
          onDone: () {
            if (_phase == _Phase.thinking || _phase == _Phase.answering) {
              _fail(const AskFailed(limited: false, message: 'The answer was cut off', reason: AskFailure.interrupted));
            }
          },
          cancelOnError: true,
        );
  }

  void _fail(Object failure) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.failed;
      _failure = failure;
    });
  }

  /// The sentence under a failed answer, in the app's strings.
  String _failureText(Agent44Scope scope) {
    final strings = scope.strings;
    return switch (_failure) {
      AskFailed(reason: AskFailure.rejected, :final message) => message,
      AskFailed(reason: AskFailure.network) => strings.offline,
      AskFailed(reason: AskFailure.interrupted) => strings.askAiInterrupted,
      AskFailed(reason: AskFailure.unexpected) || null => strings.somethingWentWrong,
      final Object error => scope.describe(error),
    };
  }

  /// Asking the same question again can help unless the reader hit the limit.
  bool get _canRetry =>
      _phase == _Phase.failed &&
      switch (_failure) {
        AskFailed(limited: true) => false,
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final strings = scope.strings;
    final theme = Theme.of(context);
    return BrandBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Sideways with the keyboard up, the question box needs the room more than the title does.
        appBar: keyboardCrowded(context) ? null : BrandBackdrop.appBar(context, title: Text(strings.askAi)),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_phase == _Phase.idle && widget.intro.isNotEmpty) Text(widget.intro, style: theme.textTheme.bodyLarge),
                  if (_question.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        margin: const EdgeInsetsDirectional.only(bottom: 16, start: 48),
                        decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(18)),
                        child: Text(_question, style: TextStyle(color: theme.colorScheme.onPrimary)),
                      ),
                    ),
                  if (_phase == _Phase.thinking) const LinearProgressIndicator(),
                  if (_answer.isNotEmpty)
                    SelectionArea(
                      contextMenuBuilder: sdkSelectionAreaContextMenu,
                      child: Text.rich(_withCitations(context, _answer), style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
                    ),
                  if (_sources.isNotEmpty && (_phase == _Phase.answering || _phase == _Phase.done)) ...[
                    const SizedBox(height: 16),
                    Text(strings.sources, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    for (final source in distinctSources(_sources))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: CircleAvatar(radius: 12, child: Text('${source.n}', style: const TextStyle(fontSize: 12))),
                        title: Text(source.title),
                        subtitle: source.heading == null ? null : Text(source.heading!),
                        onTap: () => _openSource(context, source),
                      ),
                  ],
                  if (_phase == _Phase.noAnswer || _phase == _Phase.failed) ...[
                    // An unfinished answer stays above the error, so what was read isn't lost.
                    if (_answer.isNotEmpty) const SizedBox(height: 12),
                    Text(
                      _phase == _Phase.failed ? _failureText(scope) : strings.askAiNoAnswer,
                      style: _phase == _Phase.failed && _answer.isNotEmpty
                          ? theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)
                          : theme.textTheme.bodyLarge,
                    ),
                    if (_canRetry || scope.onContactTeam != null) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (_canRetry)
                            OutlinedButton.icon(
                              onPressed: () => _ask(_question),
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(strings.retry),
                            ),
                          if (scope.onContactTeam != null)
                            FilledButton.icon(
                              onPressed: () {
                                scope.client.help.trackContactClick();
                                scope.onContactTeam!(context);
                              },
                              icon: const Icon(Icons.chat_bubble_outline, size: 18),
                              label: Text(strings.contactTeam),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: TextField(
                  contextMenuBuilder: sdkTextFieldContextMenu,
                  controller: _controller,
                  textInputAction: TextInputAction.send,
                  maxLength: 300,
                  decoration: InputDecoration(
                    hintText: strings.askAiHint,
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                    suffixIcon: IconButton(tooltip: strings.send, icon: const Icon(Icons.send), onPressed: () => _ask(_controller.text)),
                  ),
                  onSubmitted: _ask,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openSource(BuildContext context, AskSource source) {
    final scope = Agent44Scope.of(context);
    if (source.articleId != null) scope.push(context, ArticleScreen(articleId: source.articleId!, title: source.title, url: source.href));
  }

  /// The answer with `[n]` as small tappable markers, and **bold** and `code` from the
  /// model's Markdown subset.
  TextSpan _withCitations(BuildContext context, String text) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final strings = Agent44Scope.of(context).strings;
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\[(\d+)\]|\*\*([^*]+)\*\*|`([^`\n]+)`');
    var last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) spans.add(TextSpan(text: text.substring(last, match.start)));
      if (match.group(1) != null) {
        final n = int.parse(match.group(1)!);
        final source = _sources.where((s) => s.n == n).firstOrNull;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.top,
            child: Semantics(
              button: source != null,
              label: strings.citationLabel(n, title: source?.title),
              child: GestureDetector(
                onTap: source == null ? null : () => _openSource(context, source),
                child: Text(
                  ' $n ',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: primary),
                ),
              ),
            ),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: match.group(3),
            style: TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Menlo', 'Courier'],
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        );
      }
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(children: spans);
  }
}

/// [sources] with one line per article: the answer can cite several parts of the
/// same article ([n] each), which would otherwise list it more than once. The first
/// citation of each article is kept, so its number is the one the answer uses first.
List<AskSource> distinctSources(List<AskSource> sources) {
  final seen = <String>{};
  return [
    for (final source in sources)
      if (seen.add(source.articleId ?? source.href.split('#').first)) source,
  ];
}
