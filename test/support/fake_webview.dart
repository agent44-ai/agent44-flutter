import 'dart:async';

import 'package:agent44/src/ui/material.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart' show AndroidWebViewController;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// A web view for widget tests, which have no native one: it records the pages it's
/// asked to load and lets a test act as the page (finish loading, fail, follow a link).
class FakeWebViewPlatform extends WebViewPlatform {
  /// Every controller made, oldest first.
  final controllers = <FakeWebViewController>[];

  FakeWebViewController get last => controllers.last;

  /// [FakeWebViewController.autoFinish] for the controllers made from now on: off, a
  /// test can act as the page before its first load finishes (a redirect, say).
  bool autoFinish = true;

  /// Whether the controllers made from now on are Android's ([FakeAndroidWebViewController]),
  /// as on an Android device. Off, they're no platform's in particular.
  bool android = false;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) {
    final controller = (android ? FakeAndroidWebViewController(params) : FakeWebViewController(params))..autoFinish = autoFinish;
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _FakeWebViewWidget(params);
}

class FakeWebViewController extends PlatformWebViewController {
  FakeWebViewController(super.params) : super.implementation();

  /// The pages loaded, in order (the history; [goBack] drops the last).
  final history = <Uri>[];
  FakeNavigationDelegate? delegate;
  Color? background;

  Uri? get current => history.isEmpty ? null : history.last;

  /// Pages finish loading right after they start, unless a test turns it off to see
  /// the loading state (then call [finish]).
  bool autoFinish = true;

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    history.add(params.uri);
    delegate?.onUrlChange?.call(UrlChange(url: '${params.uri}'));
    delegate?.onPageStarted?.call('${params.uri}');
    if (autoFinish) scheduleMicrotask(finish);
  }

  /// The page has loaded.
  void finish() {
    delegate?.onProgress?.call(100);
    delegate?.onPageFinished?.call('$current');
  }

  /// The page failed to load.
  void fail(WebResourceErrorType type, {bool mainFrame = true}) => delegate?.onWebResourceError?.call(
    WebResourceError(errorCode: -1, description: 'net::ERR', errorType: type, isForMainFrame: mainFrame),
  );

  /// The user tapped a link to [url]: loads it when the app lets it. Returns whether it did.
  Future<bool> tapLink(String url, {bool mainFrame = true}) async {
    final decision = await delegate!.onNavigationRequest!(NavigationRequest(url: url, isMainFrame: mainFrame));
    if (decision == NavigationDecision.navigate && mainFrame) {
      history.add(Uri.parse(url));
      delegate?.onUrlChange?.call(UrlChange(url: url));
      finish();
    }
    return decision == NavigationDecision.navigate;
  }

  /// The page moved to [url] by itself, as a web app's client-side navigation does
  /// (`history.pushState`): no navigation request, only the URL change.
  void pushUrl(String url) {
    history.add(Uri.parse(url));
    delegate?.onUrlChange?.call(UrlChange(url: url));
  }

  @override
  Future<bool> canGoBack() async => history.length > 1;

  @override
  Future<void> goBack() async {
    if (history.length > 1) history.removeLast();
    delegate?.onUrlChange?.call(UrlChange(url: '$current'));
    finish();
  }

  @override
  Future<String?> currentUrl() async => current?.toString();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async => background = color;

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async => delegate = handler as FakeNavigationDelegate;

  @override
  Future<void> reload() async => finish();
}

/// [FakeWebViewController] as Android's controller (`is AndroidWebViewController`), for
/// what the SDK sets through it. It records the file settings, and what they were at
/// each page load; the rest of Android's own API isn't there (it throws).
class FakeAndroidWebViewController extends FakeWebViewController implements AndroidWebViewController {
  FakeAndroidWebViewController(super.params);

  /// Android's defaults (file access: in an app that targets API 29 or lower).
  bool allowFileAccess = true;
  bool allowContentAccess = true;

  /// For each page loaded, in order: whether it could have read `file://` or
  /// `content://` URLs.
  final loadedWithDeviceFiles = <bool>[];

  @override
  Future<void> setAllowFileAccess(bool allow) async => allowFileAccess = allow;

  @override
  Future<void> setAllowContentAccess(bool enabled) async => allowContentAccess = enabled;

  @override
  Future<void> loadRequest(LoadRequestParams params) {
    loadedWithDeviceFiles.add(allowFileAccess || allowContentAccess);
    return super.loadRequest(params);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeNavigationDelegate extends PlatformNavigationDelegate {
  FakeNavigationDelegate(super.params) : super.implementation();

  NavigationRequestCallback? onNavigationRequest;
  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  ProgressCallback? onProgress;
  WebResourceErrorCallback? onWebResourceError;
  UrlChangeCallback? onUrlChange;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async =>
      this.onNavigationRequest = onNavigationRequest;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async => this.onPageStarted = onPageStarted;

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async => this.onPageFinished = onPageFinished;

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async => this.onProgress = onProgress;

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async => this.onWebResourceError = onWebResourceError;

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async => this.onUrlChange = onUrlChange;

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}

  @override
  Future<void> setOnHttpAuthRequest(HttpAuthRequestCallback onHttpAuthRequest) async {}

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {}
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) {
    final controller = params.controller as FakeWebViewController;
    return Text('web page: ${controller.current}', textDirection: TextDirection.ltr);
  }
}

/// The fake every test in this package runs with (set in flutter_test_config.dart).
final fakeWebViews = FakeWebViewPlatform();

/// Installs [fakeWebViews] as the web view for [testMain].
FutureOr<void> withFakeWebViews(FutureOr<void> Function() testMain) async {
  WebViewPlatform.instance = fakeWebViews;
  await testMain();
}
