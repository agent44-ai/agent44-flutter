import 'dart:async';

import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../content/doc_view.dart';
import '../../core/exceptions.dart';
import '../../core/log.dart';
import '../../core/platform.dart';
import '../../models/help.dart';
import '../common.dart';
import '../glyphs.dart';
import '../material.dart';
import '../material_fallback.dart' show sdkSelectionAreaContextMenu;
import '../messenger/messenger_style.dart';
import '../scope.dart';

/// One help article: its page on the help center's website, in a web view, with
/// "Talk to the team" under it.
///
/// The article's first load follows redirects wherever they go (to the help center's
/// custom domain, from `www.` to the apex, through a login page). After it, links to the
/// help center's other pages (the article's host or the one that load ended on) open in
/// the same view (the back button returns through them), over `https://`: an `http://`
/// one loads its `https://` version. The help center's contact link (its `contact_url`) opens the
/// SDK's chat instead, like "Talk to the team" ([Agent44Scope.onContactTeam]; without
/// one, neither the button nor the redirect: the link opens like any other, and its tap
/// is still recorded). Links anywhere else open outside the app
/// when the SDK opens them ([Agent44Scope.openLink]: `https://`, `http://`, `mailto:`,
/// `tel:` and the app's `deepLinkSchemes`), and do nothing otherwise. On Android the
/// view can't load `file://` or `content://` URLs.
///
/// The SDK records the reader's article views and contact-link taps itself, against
/// their contact, so the page is loaded with the embed marker `?a44_embed=sdk`: the
/// help center then leaves those to the SDK (it remembers the marker while the reader
/// follows links inside the view, and an `http://` link's `https://` page is loaded
/// with it too) and keeps only its own "Was this helpful?". Each other article the
/// reader opens in the view, on either of the help center's hosts, is recorded as a
/// view too, once.
///
/// On the web (a Flutter web build) there's no web view: the article is drawn in the
/// app from its content ([DocView]), with "Was this helpful?" under it. Links to other
/// articles open here, the help center's contact link opens the chat, and other links
/// open in a new tab when the SDK opens them.
class ArticleScreen extends StatefulWidget {
  const ArticleScreen({super.key, required this.articleId, this.title, this.url});

  /// The article's public id.
  final String articleId;

  /// The header's title. Default: the article's, once loaded.
  final String? title;

  /// The article's web page, when known ([HelpArticleSummary.url]). Without it, it's
  /// looked up from [articleId] first.
  final String? url;

  @override
  // The platform never changes while the app runs, so the choice is fixed per screen.
  // ignore: no_logic_in_create_state
  State<ArticleScreen> createState() => isWebPlatform ? _DocArticleState() : _ArticleScreenState();
}

class _ArticleScreenState extends State<ArticleScreen> {
  WebViewController? _controller;
  String? _title;
  Uri? _home;

  /// The hosts whose pages open in the view: the article's and the one its first load
  /// ended on. Null while that load is in progress, when every web page stays in the view.
  Set<String>? _siteHosts;

  /// The `https://` page loaded in place of an `http://` link, until it finishes: the
  /// same `http://` link again means that page sends it back to `http://`.
  Uri? _upgrading;

  /// The help center's contact link, once its details have loaded.
  Uri? _contactUrl;

  /// Why the article couldn't be shown: the lookup failed, or the page didn't load.
  Object? _error;

  /// 0 to 100 while a page loads, else null.
  int? _progress;
  bool _canGoBack = false;
  bool _started = false;

  /// The article on screen: [ArticleScreen.articleId], then whichever help center
  /// article the reader opens in the view. Contact taps are counted against it.
  late String _shownArticle = widget.articleId;

  /// The articles whose view was recorded on this screen, so each counts once.
  late final Set<String> _viewed = {widget.articleId};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _title = widget.title;
    unawaited(Agent44Scope.of(context).client.help.trackView(widget.articleId));
    unawaited(_loadContactUrl());
    _start();
  }

  /// Finds the help center's contact link, which [_decide] sends to the chat. Best
  /// effort: without it, the link opens like any other.
  Future<void> _loadContactUrl() async {
    try {
      final info = await Agent44Scope.of(context).client.help.info();
      final url = info?.contactUrl == null ? null : Uri.tryParse(info!.contactUrl!.trim());
      if (mounted) _contactUrl = url != null && url.hasScheme ? url : null;
    } catch (e) {
      sdkLog('agent44: loading the help center\'s contact link failed: $e');
    }
  }

  /// What "Talk to the team" does, or null when the scope has nothing to open.
  VoidCallback? get _contactTeam {
    final scope = Agent44Scope.of(context);
    final open = scope.onContactTeam;
    if (open == null) return null;
    return () {
      scope.client.help.trackContactClick(_shownArticle).ignore();
      open(context);
    };
  }

  /// Finds the article's page (unless it was given) and opens it.
  Future<void> _start() async {
    final scope = Agent44Scope.of(context);
    setState(() {
      _error = null;
      _progress = 0;
    });
    try {
      var uri = _webPage(widget.url);
      if (uri == null) {
        final article = await scope.client.help.article(widget.articleId);
        uri = _webPage(article.summary.url);
        _title ??= article.title;
      }
      if (uri == null) throw Agent44Exception(scope.strings.somethingWentWrong, statusCode: 404);
      if (!mounted) return;
      _open(uri);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// [url] when it's a whole web address (not a path), else null; an `http://` one as
  /// its `https://` version.
  static Uri? _webPage(String? url) {
    final uri = url == null ? null : Uri.tryParse(url.trim());
    if (uri == null || !_isWeb(uri)) return null;
    return _secure(uri);
  }

  /// Whether [uri] is an `https://` or `http://` address with a host.
  static bool _isWeb(Uri uri) => (uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty;

  /// [uri] over `https://` (`http://a:80/x` → `https://a/x`; another port is kept).
  static Uri _secure(Uri uri) => uri.isScheme('https') ? uri : uri.replace(scheme: 'https');

  /// The query parameter that tells the help center's page it's inside the SDK, so it
  /// doesn't record views and contact clicks the SDK records (`lib/help/embed.ts` on the
  /// server).
  static const _embedParam = 'a44_embed';

  /// [page] with the SDK's embed marker added to its query (anything already there kept).
  static Uri _embedded(Uri page) => page.replace(queryParameters: {...page.queryParametersAll, _embedParam: 'sdk'});

  /// The hosts whose pages are the help center's: [_siteHosts] once the first load has
  /// finished, until then the article's own.
  Set<String> get _helpHosts => _siteHosts ?? {?_home?.host};

  /// The public id of the help center article at [uri] (`/help-center/articles/<id>-<slug>`,
  /// or `/articles/<id>-<slug>` on a host the first load redirected to, on one of [hosts]),
  /// else null.
  static String? _articleIdIn(Uri? uri, Set<String> hosts) {
    if (uri == null || !_isWeb(uri) || !hosts.contains(uri.host)) return null;
    final segments = uri.pathSegments;
    final at = segments.indexOf('articles');
    if (at < 0 || (at > 0 && segments[at - 1] != 'help-center') || at + 1 >= segments.length) return null;
    return RegExp(r'^([0-9a-z]{10})(?:-[a-z0-9-]*)?$').firstMatch(segments[at + 1])?.group(1);
  }

  /// The view moved to [url] (a link, back, or the page's own navigation): records a view
  /// of the help center article there, once per article.
  void _shown(String? url) {
    final id = _articleIdIn(url == null ? null : Uri.tryParse(url), _helpHosts);
    if (id == null || !mounted) return;
    _shownArticle = id;
    if (_viewed.add(id)) unawaited(Agent44Scope.of(context).client.help.trackView(id));
  }

  void _open(Uri page) {
    final uri = _embedded(page);
    _home = uri;
    _siteHosts = null;
    _upgrading = null;
    final controller = _controller ??= WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(MessengerPalette.of(context).page)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _decide,
          onUrlChange: (change) => _shown(change.url),
          onPageStarted: (_) => _update(() => _progress ??= 0),
          onProgress: (progress) => _update(() => _progress = progress < 100 ? progress : null),
          onPageFinished: (url) async {
            _upgrading = null;
            if (_siteHosts == null) {
              final last = Uri.tryParse(url);
              _siteHosts = {?_home?.host, if (last != null && _isWeb(last)) last.host};
            }
            final canGoBack = await _controller?.canGoBack() ?? false;
            _update(() {
              _progress = null;
              _canGoBack = canGoBack;
            });
          },
          onWebResourceError: (error) {
            // A failed image or script leaves the page usable; a failed page doesn't.
            if (error.isForMainFrame ?? true) _update(() => _error = _describe(error));
          },
        ),
      );
    // Before the page loads: both are sent to the web view ahead of the load.
    unawaited(_denyDeviceFiles(controller));
    setState(() => _error = null);
    unawaited(controller.loadRequest(uri));
  }

  /// Keeps the page away from the device's files on Android: no `file://` URLs and no
  /// `content://` ones (other apps' content providers). The page is a website and needs
  /// neither, and Android's web view allows the first by default in apps that target
  /// API 29 or lower, and the second always. iOS needs nothing: WKWebView only reads
  /// files for a page loaded from a file, which this view never does.
  static Future<void> _denyDeviceFiles(WebViewController controller) async {
    final platform = controller.platform;
    if (platform is! AndroidWebViewController) return;
    try {
      await Future.wait([platform.setAllowFileAccess(false), platform.setAllowContentAccess(false)]);
    } catch (e) {
      sdkLog('agent44: turning off file access in the article\'s web view failed: $e');
    }
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  /// The help center's own pages open here (every web page until the first load
  /// finishes, so its redirects are followed), over `https://`, and its contact link
  /// opens the chat; anything else opens outside the app, if the SDK opens it at all
  /// ([Agent44Scope.openLink]). Embeds inside the page (videos, say) load as they are.
  NavigationDecision _decide(NavigationRequest request) {
    if (!request.isMainFrame) return NavigationDecision.navigate;
    if (!mounted) return NavigationDecision.prevent;
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.isScheme('about') || uri.isScheme('data')) return NavigationDecision.navigate;
    final contact = _contactUrl;
    if (contact != null && _sameLink(uri, contact)) {
      final contactTeam = _contactTeam;
      if (contactTeam != null) {
        contactTeam();
        return NavigationDecision.prevent;
      }
      // No chat to open: the link opens as any other below, and the tap still counts,
      // since the page leaves it to the SDK.
      Agent44Scope.of(context).client.help.trackContactClick(_shownArticle).ignore();
    }
    final hosts = _siteHosts;
    final firstLoad = hosts == null;
    if (_isWeb(uri) && (firstLoad || hosts.contains(uri.host))) {
      if (uri.isScheme('https')) return NavigationDecision.navigate;
      // The SDK loads this page itself, so a help center page gets the embed marker.
      final secure = _helpHosts.contains(uri.host) ? _embedded(_secure(uri)) : _secure(uri);
      if (secure != _upgrading) {
        _upgrading = secure;
        unawaited(_controller?.loadRequest(secure));
        return NavigationDecision.prevent;
      }
      // Its https:// page sent it back to http://: not in the view.
      sdkLog('agent44: $secure redirects to http://, which the article\'s web view doesn\'t load');
      if (firstLoad) {
        _update(() => _error = Agent44Exception(Agent44Scope.of(context).strings.somethingWentWrong, statusCode: 500));
        return NavigationDecision.prevent;
      }
    }
    Agent44Scope.of(context).openLink(request.url).ignore();
    return NavigationDecision.prevent;
  }

  /// Whether [a] and [b] are the same link, ignoring case where URLs do, a trailing
  /// `/` and the `#fragment`.
  static bool _sameLink(Uri a, Uri b) {
    String path(Uri uri) {
      final p = uri.path.endsWith('/') ? uri.path.substring(0, uri.path.length - 1) : uri.path;
      return uri.isScheme('mailto') ? p.toLowerCase() : p;
    }

    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        a.port == b.port &&
        path(a) == path(b) &&
        a.query == b.query;
  }

  /// A page that didn't load, as an [Agent44Exception]: a network one when the device
  /// couldn't reach the help center ("You're offline…"), else "Something went wrong"
  /// rather than the browser's own message.
  Agent44Exception _describe(WebResourceError error) {
    const network = {
      WebResourceErrorType.hostLookup,
      WebResourceErrorType.connect,
      WebResourceErrorType.timeout,
      WebResourceErrorType.io,
      WebResourceErrorType.failedSslHandshake,
    };
    return network.contains(error.errorType)
        ? Agent44Exception(error.description, cause: error)
        : Agent44Exception(
            Agent44Scope.of(context).strings.somethingWentWrong,
            statusCode: error.errorCode > 0 ? error.errorCode : 500,
            cause: error,
          );
  }

  Future<void> _retry() async {
    final controller = _controller;
    if (controller != null && _home != null) {
      setState(() {
        _error = null;
        _progress = 0;
      });
      _siteHosts = null;
      _upgrading = null;
      await controller.loadRequest(_home!);
    } else {
      await _start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final controller = _controller;
    final contactTeam = _contactTeam;
    final Widget body;
    if (_error != null) {
      body = ErrorView(error: _error!, onRetry: _retry);
    } else if (controller == null) {
      body = const LoadingView();
    } else {
      body = Stack(
        children: [
          Positioned.fill(child: WebViewWidget(controller: controller)),
          if (_progress != null)
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              child: LinearProgressIndicator(
                value: _progress == 0 ? null : _progress! / 100,
                minHeight: 2,
                color: palette.brand,
                backgroundColor: Colors.transparent,
              ),
            ),
        ],
      );
    }
    return PopScope(
      // Back goes back through the help center's pages before it leaves the article.
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _controller?.goBack();
        final canGoBack = await _controller?.canGoBack() ?? false;
        _update(() => _canGoBack = canGoBack);
      },
      child: BrandBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: BrandBackdrop.appBar(context, title: _title == null ? null : Text(_title!, overflow: TextOverflow.ellipsis)),
          body: body,
          bottomNavigationBar: contactTeam == null ? null : _ContactBar(onPressed: contactTeam),
        ),
      ),
    );
  }
}

/// "Talk to the team" under the article, as on the help center's home: the way to the
/// chat that doesn't depend on the web page.
class _ContactBar extends StatelessWidget {
  const _ContactBar({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.page,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Center(
            heightFactor: 1,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: palette.text),
              onPressed: onPressed,
              icon: const GlyphIcon(Glyphs.chat, size: 18),
              label: Text(Agent44Scope.of(context).strings.contactTeam),
            ),
          ),
        ),
      ),
    );
  }
}

/// [ArticleScreen] on the web: the article's content drawn in the app.
class _DocArticleState extends State<ArticleScreen> {
  bool _started = false;
  late Future<(HelpArticle, HelpCenterInfo?)> _load;

  /// The reader's answer to "Was this helpful?": 1, -1, or null before they answer.
  int? _rating;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final help = Agent44Scope.of(context).client.help;
    unawaited(help.trackView(widget.articleId));
    _load = _fetch();
  }

  Future<(HelpArticle, HelpCenterInfo?)> _fetch() async {
    final help = Agent44Scope.of(context).client.help;
    final info = help.info().then<HelpCenterInfo?>(
      (value) => value,
      onError: (Object e) {
        sdkLog('agent44: loading the help center\'s details failed: $e');
        return null;
      },
    );
    return (await help.article(widget.articleId), await info);
  }

  void _retry() => setState(() => _load = _fetch());

  /// What "Talk to the team" does, or null when the scope has nothing to open.
  VoidCallback? get _contactTeam {
    final scope = Agent44Scope.of(context);
    final open = scope.onContactTeam;
    if (open == null) return null;
    return () {
      scope.client.help.trackContactClick(widget.articleId).ignore();
      open(context);
    };
  }

  /// The help center's contact link opens the chat, like "Talk to the team".
  bool _onLink(String href, HelpCenterInfo? info) {
    final contact = info?.contactUrl == null ? null : Uri.tryParse(info!.contactUrl!.trim());
    final link = Uri.tryParse(href);
    final contactTeam = _contactTeam;
    if (contact == null || link == null || contactTeam == null) return false;
    if (link.host != contact.host || link.path != contact.path) return false;
    contactTeam();
    return true;
  }

  void _rate(int rating) {
    setState(() => _rating = rating);
    Agent44Scope.of(context).client.help.feedback(widget.articleId, rating).catchError((Object e) {
      sdkLog('agent44: sending the article\'s rating failed: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final contactTeam = _contactTeam;
    return BrandBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: BrandBackdrop.appBar(context, title: widget.title == null ? null : Text(widget.title!, overflow: TextOverflow.ellipsis)),
        body: FutureBuilder<(HelpArticle, HelpCenterInfo?)>(
          future: _load,
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorView(error: snapshot.error!, onRetry: _retry);
            final value = snapshot.data;
            if (value == null) return const LoadingView();
            final (article, info) = value;
            final text = Theme.of(context).textTheme;
            return SelectionArea(
              contextMenuBuilder: sdkSelectionAreaContextMenu,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
                children: [
                  Text(article.title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                  if (article.author != null) ...[const SizedBox(height: 6), Text(article.author!, style: text.bodySmall)],
                  const SizedBox(height: 12),
                  DocView(
                    doc: article.doc,
                    media: article.media,
                    headings: article.headings,
                    baseUrl: info?.url,
                    onOpenArticle: (id) => scope.push(context, ArticleScreen(articleId: id)),
                    onLink: (href) => _onLink(href, info),
                  ),
                  const SizedBox(height: 24),
                  _Helpful(rating: _rating, onRate: _rate),
                ],
              ),
            );
          },
        ),
        bottomNavigationBar: contactTeam == null ? null : _ContactBar(onPressed: contactTeam),
      ),
    );
  }
}

/// "Was this helpful?" with Yes and No, then thanks.
class _Helpful extends StatelessWidget {
  const _Helpful({required this.rating, required this.onRate});
  final int? rating;
  final void Function(int rating) onRate;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    if (rating != null) {
      return Center(
        child: Text(strings.feedbackThanks, style: TextStyle(color: palette.muted)),
      );
    }
    return Column(
      children: [
        Text(strings.wasThisHelpful, style: TextStyle(color: palette.muted)),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            OutlinedButton(onPressed: () => onRate(1), child: Text(strings.yes)),
            OutlinedButton(onPressed: () => onRate(-1), child: Text(strings.no)),
          ],
        ),
      ],
    );
  }
}
