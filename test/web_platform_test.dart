import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/client.dart' show noKeyProblem;
import 'package:agent44/src/core/device_context.dart' show webBrowser;
import 'package:agent44/src/core/platform.dart';
import 'package:agent44/src/ui/common.dart' show WebPageWidth;
import 'package:agent44/src/ui/messenger/messenger_style.dart' show MessengerCloseButton;
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

/// Flutter web: the SDK in a browser. These tests stand in for the browser with
/// [debugRuntimePlatform]; the web build itself is checked by CI's `flutter build web`.
void main() {
  tearDown(() => debugRuntimePlatform = null);

  group('the browser as device_model', () {
    const macChrome =
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
    const iphoneSafari =
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1';
    const windowsEdge =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.2903.86';
    const androidFirefox = 'Mozilla/5.0 (Android 14; Mobile; rv:133.0) Gecko/133.0 Firefox/133.0';

    test('names the browser, its major version and its OS', () {
      expect(webBrowser('chrome', macChrome), 'Chrome 131 on macOS');
      expect(webBrowser('safari', iphoneSafari), 'Safari 17 on iOS');
      expect(webBrowser('edge', windowsEdge), 'Edge 131 on Windows');
      expect(webBrowser('firefox', androidFirefox), 'Firefox 133 on Android');
    });

    test('leaves out what it can\'t tell', () {
      expect(webBrowser('chrome', 'Chrome/131.0'), 'Chrome 131');
      expect(webBrowser('chrome', null), 'Chrome');
      expect(webBrowser('unknown', macChrome), isNull);
    });
  });

  test('the missing key names the platform\'s own argument', () {
    expect(noKeyProblem('web'), contains('publicKeyWeb'));
    expect(noKeyProblem('ios'), contains('publicKeyIos'));
    expect(noKeyProblem('android'), contains('publicKeyAndroid'));
    expect(noKeyProblem('linux'), startsWith('No public SDK key'));
  });

  test('requests from a browser name the platform web and leave User-Agent to the browser', () async {
    debugRuntimePlatform = 'web';
    final api = FakeApi({'GET /v1/messenger': messengerJson});
    final client = await api.createClient(
      device: const DeviceContext(platform: 'web', appVersion: '2.0.0'),
    );
    await client.conversations.settings();
    final headers = api.calls.last.headers;
    expect(headers['x-a44-platform'], 'web');
    expect(headers['x-a44-sdk'], 'flutter');
    expect(headers.containsKey('user-agent'), isFalse);
    client.close();

    debugRuntimePlatform = 'ios';
    final ios = await api.createClient(
      device: const DeviceContext(platform: 'ios', appVersion: '2.0.0'),
    );
    await ios.conversations.settings();
    expect(api.calls.last.headers['user-agent'], startsWith('agent44-flutter/'));
    ios.close();
  });

  testWidgets('configure on the web takes publicKeyWeb, and push does nothing there', (tester) async {
    debugRuntimePlatform = 'web';
    final api = FakeApi({
      'POST /v1/identify': null,
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations': {'conversations': <Object>[]},
      'GET /v1/prompts': {'prompts': <Object>[], 'media_base': null, 'media_prefix': null},
      'POST /v1/push/devices': {'id': 'd1', 'enabled': true},
    });
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.runAsync(() async {
      await Agent44.configure(
        publicKeyIos: 'a44_pub_ios_key_0123456789abcdef',
        publicKeyWeb: testKey,
        storage: MemoryStorage(),
        httpClient: api.client,
        showInAppMessages: false,
        requestPushPermission: () async => true,
        device: const DeviceContext(platform: 'web', appVersion: '2.0.0'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(Agent44.isConfigured, isTrue);
      expect(api.calls.first.headers['authorization'], 'Bearer $testKey');
      expect(Agent44.client.engagement.capabilities, isNot(contains('push_prompt')));
      await Agent44.setPushToken('some-token');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(api.called('POST', '/v1/push/devices'), isEmpty);
  });

  group('a help article on the web', () {
    final routes = <String, Object?>{
      'GET /v1/help': {
        'name': 'Akmi Help',
        'url': 'https://akmi.agent44.ai/help-center',
        'contact_url': 'https://akmi.agent44.ai/help-center/contact',
        'tabs': <Object>[],
      },
      'GET /v1/help/articles/abc123def4': {
        'id': 'abc123def4',
        'title': 'Get a refund',
        'url': 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund',
        'headings': <Object>[],
        'doc': {
          'type': 'doc',
          'content': [
            {
              'type': 'paragraph',
              'content': [
                {'type': 'text', 'text': 'Open Settings, then Billing.'},
              ],
            },
          ],
        },
      },
      'POST /v1/help/events': null,
      'POST /v1/help/articles/abc123def4/feedback': null,
    };

    testWidgets('is drawn in the app, records the view and takes a rating', (tester) async {
      debugRuntimePlatform = 'web';
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ArticleScreen(articleId: 'abc123def4')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Get a refund'), findsOneWidget);
      expect(find.textContaining('Open Settings, then Billing.', findRichText: true), findsOneWidget);
      final views = api.called('POST', '/v1/help/events').map((c) => (c.body! as Map)['type']);
      expect(views, ['article_view']);

      await tester.scrollUntilVisible(find.text('Yes'), 100);
      await tester.tap(find.text('Yes'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Thanks for the feedback'), findsOneWidget);
      expect((api.called('POST', '/v1/help/articles/abc123def4/feedback').single.body! as Map)['rating'], 1);
    });
  });

  testWidgets('a wide browser window holds SDK screens to a readable width', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const key = Key('screen');
    Future<double> widthOn(String platform) async {
      debugRuntimePlatform = platform;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        const MaterialApp(
          home: WebPageWidth(child: SizedBox.expand(key: key)),
        ),
      );
      return tester.getSize(find.byKey(key)).width;
    }

    expect(await widthOn('web'), WebPageWidth.maxWidth);
    expect(await widthOn('ios'), 1400, reason: 'tablets keep their own layout');
  });

  testWidgets('in a wide browser window the close button moves to the window corner', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugRuntimePlatform = 'web';
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const SizedBox()));
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const WebPageWidth(
            child: Scaffold(
              body: Align(alignment: Alignment.topLeft, child: MessengerCloseButton()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final buttons = find.byType(IconButton);
    expect(buttons, findsOneWidget, reason: 'one close button, not one in the column as well');
    expect(tester.getTopRight(buttons).dx, 1400 - 24);
    await tester.tap(buttons);
    await tester.pumpAndSettle();
    expect(find.byType(WebPageWidth), findsNothing);
  });
}
