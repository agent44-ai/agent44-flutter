import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show ErrorView;
import 'package:agent44/src/ui/messenger/messenger_style.dart' show PoweredByAgent44;
import 'package:agent44/src/ui/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart' show WebResourceErrorType;

import 'support/fake_api.dart';
import 'support/fake_webview.dart';

void main() {
  group('Help center', () {
    final routes = <String, Object?>{
      'GET /v1/help': {
        'name': 'Akmi Help',
        'locale': 'en',
        'url': 'https://akmi.agent44.ai/help-center',
        'brand_color': '#2f6bff',
        'hero_title': 'How can we help?',
        'search_placeholder': 'Search for articles',
        'ai_answers': true,
        'ai_intro': 'Ask a question.',
        'contact_url': null,
        'contact_label': 'Contact us',
        'tabs': [
          {'id': 't1', 'name': 'Docs'},
          {'id': 't2', 'name': 'API'},
        ],
      },
      'GET /v1/help/collections': {
        'collections': [
          {
            'id': 'col1',
            'tab_id': 't1',
            'parent_id': null,
            'name': 'Billing',
            'description': 'Plans and refunds',
            'icon': null,
            'article_count': 3,
          },
          {'id': 'col2', 'tab_id': 't1', 'parent_id': 'col1', 'name': 'Refunds', 'description': null, 'icon': null, 'article_count': 1},
        ],
      },
      'GET /v1/help/articles': (Call call) => {
        'articles': [
          {
            'id': 'abc123def4',
            'title': call.query['featured'] == '1' ? 'Get a refund' : 'Uncollected tip',
            'excerpt': 'How refunds work',
            'tab_id': 't1',
            'collection_id': call.query['featured'] == '1' ? 'col1' : null,
            'featured': true,
            'updated_at': '2026-11-01T00:00:00Z',
            'url': 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund',
          },
        ],
      },
      'GET /v1/help/articles/abc123def4': {
        'id': 'abc123def4',
        'title': 'Get a refund',
        'excerpt': null,
        'tab_id': 't1',
        'collection_id': 'col1',
        'featured': true,
        'updated_at': '2026-11-01T00:00:00Z',
        'url': 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund',
        'author': null,
        'headings': <Object>[],
        'media_base': 'https://akmi.agent44.ai/help-center/media/',
        'media_prefix': '/media/help/c1/',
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

    testWidgets('home shows tabs, featured articles, collections and uncollected articles', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const HelpCenterScreen()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Help'), findsOneWidget);
      expect(find.text('Search for articles'), findsOneWidget);
      expect(find.text('3 articles'), findsOneWidget, reason: 'the collection\'s article count');
      expect(find.text('Docs'), findsOneWidget);
      expect(find.text('API'), findsOneWidget);
      expect(find.text('Get a refund'), findsOneWidget);
      expect(find.text('Billing'), findsOneWidget);
      expect(find.text('Refunds'), findsNothing, reason: 'sub-collections live inside their parent');
      expect(find.text('Ask AI'), findsNothing, reason: 'the help center has no Ask AI row');
      await tester.scrollUntilVisible(find.text('Uncollected tip'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Uncollected tip'), findsOneWidget);
      expect(api.called('GET', '/v1/help/collections').first.query, containsPair('platform', 'ios'));
      expect(api.called('GET', '/v1/help/collections').first.query, containsPair('app_version', '4.2.1'));
    });

    testWidgets('a tab filter loads that tab, keeping the help center on screen', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const HelpCenterScreen()));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('API'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'what was there stays while the tab loads');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('GET', '/v1/help/collections').last.query, containsPair('tab', 't2'));
    });

    testWidgets('an article opens its web page in a web view and records the view', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        harness(
          client!,
          const ArticleScreen(
            articleId: 'abc123def4',
            title: 'Get a refund',
            url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund',
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Get a refund'), findsOneWidget, reason: 'the header');
      expect(fakeWebViews.last.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund?a44_embed=sdk');
      expect(find.byType(LinearProgressIndicator), findsNothing, reason: 'the page has loaded');
      expect(api.called('GET', '/v1/help/articles/abc123def4'), isEmpty, reason: 'its web page was given');
      expect(api.called('POST', '/v1/help/events').single.body, {'type': 'article_view', 'article_id': 'abc123def4'});
      expect(find.text('Was this helpful?'), findsNothing, reason: 'the web page has its own');
    });

    testWidgets('on Android, the web view can\'t read the device\'s files: off before the page loads', (tester) async {
      fakeWebViews.android = true;
      addTearDown(() => fakeWebViews.android = false);
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        harness(
          client!,
          const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final web = fakeWebViews.last as FakeAndroidWebViewController;
      expect(web.allowFileAccess, isFalse, reason: 'file:// URLs');
      expect(web.allowContentAccess, isFalse, reason: 'content:// URLs');
      expect(web.loadedWithDeviceFiles, [false], reason: 'both were off when the article loaded');
      expect(web.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund?a44_embed=sdk');
      expect(tester.takeException(), isNull);

      // The pages the SDK loads itself later (an http:// link's https:// page) too.
      expect(await web.tapLink('http://akmi.agent44.ai/help-center/articles/zyx987wvu6-b'), isFalse);
      await tester.pump();
      expect(web.loadedWithDeviceFiles, [false, false]);
    });

    testWidgets('the web page carries the SDK\'s embed marker, and other articles opened in it count once', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        harness(
          client!,
          const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-x?ref=app#steps'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final web = fakeWebViews.last;
      final loaded = web.history.single;
      expect(loaded.queryParameters, {'ref': 'app', 'a44_embed': 'sdk'}, reason: 'the page leaves views and contact clicks to the SDK');
      expect(loaded.path, '/help-center/articles/abc123def4-x');
      expect(loaded.fragment, 'steps');

      // Another article, by a link and by the page's own (client-side) navigation; the
      // help center's home and other sites aren't articles.
      expect(await web.tapLink('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other'), isTrue);
      web.pushUrl('https://akmi.agent44.ai/help-center/articles/qqq111www2');
      web.pushUrl('https://akmi.agent44.ai/help-center');
      web.pushUrl('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other#again');
      await web.goBack();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      final views = api.called('POST', '/v1/help/events').map((c) => c.body).toList();
      expect(views, [
        {'type': 'article_view', 'article_id': 'abc123def4'},
        {'type': 'article_view', 'article_id': 'zzz999yyy8'},
        {'type': 'article_view', 'article_id': 'qqq111www2'},
      ], reason: 'each article once, the first one included only once');
    });

    testWidgets('a contact tap counts against the article on screen', (tester) async {
      final api = FakeApi({
        ...routes,
        'GET /v1/help': {...routes['GET /v1/help']! as Map<String, Object?>, 'contact_url': 'https://acme.com/contact'},
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        harness(
          client!,
          const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-x'),
          onContactTeam: (_) {},
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final web = fakeWebViews.last;
      web.pushUrl('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other');
      expect(await web.tapLink('https://acme.com/contact'), isFalse);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final clicks = api.called('POST', '/v1/help/events').map((c) => c.body).where((b) => (b! as Map)['type'] == 'contact_click');
      expect(clicks, [
        {'type': 'contact_click', 'article_id': 'zzz999yyy8'},
      ]);
    });

    testWidgets('an article given by id looks up its web page first', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ArticleScreen(articleId: 'abc123def4')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('GET', '/v1/help/articles/abc123def4'), hasLength(1));
      expect(fakeWebViews.last.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund?a44_embed=sdk');
      expect(find.text('Get a refund'), findsOneWidget, reason: 'the looked-up title heads the screen');
    });

    testWidgets('the help center\'s links stay in the web view, others open in the browser, and back retraces them', (tester) async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final launched = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') launched.add((call.arguments as Map)['url']);
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(harness(client!, const Text('App'), navigatorKey: navigatorKey));
      unawaited(
        Agent44Scope(client: client, child: const SizedBox()).push<void>(
          navigatorKey.currentContext!,
          const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-x'),
        ),
      );
      await tester.pumpAndSettle();
      final web = fakeWebViews.last;

      expect(await web.tapLink('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other'), isTrue);
      expect(await web.tapLink('https://www.youtube.com/embed/abc', mainFrame: false), isTrue, reason: 'embeds load in the page');
      expect(await web.tapLink('https://example.com/pricing'), isFalse);
      await tester.pumpAndSettle();
      expect(launched, ['https://example.com/pricing']);

      // Back goes to the first article, then leaves the screen.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(web.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-x?a44_embed=sdk');
      expect(find.byType(ArticleScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ArticleScreen), findsNothing);
      expect(find.text('App'), findsOneWidget);
    });

    group('an article\'s redirects and http links', () {
      late List<Object?> launched;
      late FakeApi api;

      Future<FakeWebViewController> openArticle(WidgetTester tester, String url, {bool finish = true}) async {
        launched = [];
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'launch') launched.add((call.arguments as Map)['url']);
          return true;
        });
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
        api = FakeApi(routes);
        final client = await tester.runAsync(api.createClient);
        // Pages don't finish loading by themselves, so a test can redirect the first one
        // (and an https:// page loaded for an http:// link can redirect back).
        fakeWebViews.autoFinish = false;
        addTearDown(() => fakeWebViews.autoFinish = true);
        final controllers = fakeWebViews.controllers.length;
        await tester.pumpWidget(harness(client!, ArticleScreen(articleId: 'abc123def4', url: url)));
        await tester.pump();
        final web = fakeWebViews.controllers.sublist(controllers).single;
        if (finish) web.finish();
        await tester.pump();
        return web;
      }

      testWidgets('the first load follows a redirect to another host, which is then the help center\'s', (tester) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/help-center/articles/abc123def4-x', finish: false);
        expect(await web.tapLink('https://help.akmi.com/articles/abc123def4-x'), isTrue, reason: 'the redirect stays in the view');
        await tester.pumpAndSettle();
        expect(find.byType(ErrorView), findsNothing);
        expect(launched, isEmpty, reason: 'the browser doesn\'t open');
        expect(web.current.toString(), 'https://help.akmi.com/articles/abc123def4-x');

        expect(await web.tapLink('https://help.akmi.com/articles/zzz999yyy8-other'), isTrue, reason: 'the final host is the help center');
        expect(
          await web.tapLink('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other'),
          isTrue,
          reason: 'and so is the article\'s',
        );
        expect(await web.tapLink('https://example.com/pricing'), isFalse, reason: 'a later tap on another site');
        await tester.pumpAndSettle();
        expect(launched, ['https://example.com/pricing']);
      });

      testWidgets('articles on either of the help center\'s hosts count once, and an http:// one loads with the embed marker', (
        tester,
      ) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/help-center/articles/abc123def4-x', finish: false);
        expect(await web.tapLink('https://help.akmi.com/articles/abc123def4-x'), isTrue, reason: 'the first load\'s redirect');
        expect(await web.tapLink('https://help.akmi.com/articles/zzz999yyy8-other'), isTrue);
        expect(await web.tapLink('http://help.akmi.com/help-center/articles/qqq111www2-third'), isFalse, reason: 'not over http://');
        expect(web.current.toString(), 'https://help.akmi.com/help-center/articles/qqq111www2-third?a44_embed=sdk');
        web.finish();
        expect(await web.tapLink('https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other'), isTrue);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        expect(launched, isEmpty);
        expect(api.called('POST', '/v1/help/events').map((c) => c.body), [
          {'type': 'article_view', 'article_id': 'abc123def4'},
          {'type': 'article_view', 'article_id': 'zzz999yyy8'},
          {'type': 'article_view', 'article_id': 'qqq111www2'},
        ]);
      });

      testWidgets('after the first load, a link to another host opens in the browser', (tester) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/help-center/articles/abc123def4-x');
        expect(await web.tapLink('https://help.akmi.com/articles/abc123def4-x'), isFalse);
        expect(await web.tapLink('http://example.com/a'), isFalse, reason: 'http:// elsewhere goes to the browser too');
        await tester.pumpAndSettle();
        expect(launched, ['https://help.akmi.com/articles/abc123def4-x', 'http://example.com/a']);
        expect(web.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-x?a44_embed=sdk');
      });

      testWidgets('an http:// article loads over https://', (tester) async {
        final web = await openArticle(tester, 'http://akmi.agent44.ai:80/help-center/articles/abc123def4-x?lang=fr');
        expect(web.history.map((u) => '$u'), ['https://akmi.agent44.ai/help-center/articles/abc123def4-x?lang=fr&a44_embed=sdk']);
        expect(launched, isEmpty);
      });

      testWidgets('an http:// link to the help center loads its https:// version', (tester) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/help-center/articles/abc123def4-x');
        expect(
          await web.tapLink('http://akmi.agent44.ai/help-center/articles/zzz999yyy8-other#steps'),
          isFalse,
          reason: 'not over http://',
        );
        web.finish();
        await tester.pumpAndSettle();
        expect(
          web.current.toString(),
          'https://akmi.agent44.ai/help-center/articles/zzz999yyy8-other?a44_embed=sdk#steps',
          reason: 'with the embed marker',
        );
        expect(launched, isEmpty);
      });

      testWidgets('a page that sends https:// back to http:// isn\'t loaded over http://', (tester) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/help-center/articles/abc123def4-x');
        expect(await web.tapLink('http://akmi.agent44.ai/b'), isFalse);
        expect(web.current.toString(), 'https://akmi.agent44.ai/b?a44_embed=sdk');
        expect(await web.tapLink('http://akmi.agent44.ai/b'), isFalse, reason: 'its https:// page redirected back');
        await tester.pump(); // Still loading, so it doesn't settle.
        expect(web.history.map((u) => '$u'), [
          'https://akmi.agent44.ai/help-center/articles/abc123def4-x?a44_embed=sdk',
          'https://akmi.agent44.ai/b?a44_embed=sdk',
        ]);
        expect(launched, ['http://akmi.agent44.ai/b'], reason: 'left to the browser');
      });

      testWidgets('during the first load, an http:// redirect loads over https://, and a loop back to http:// fails', (tester) async {
        final web = await openArticle(tester, 'https://akmi.agent44.ai/a', finish: false);
        expect(await web.tapLink('http://help.akmi.com/a'), isFalse);
        expect(web.current.toString(), 'https://help.akmi.com/a', reason: 'the redirect is followed over https://');
        expect(await web.tapLink('http://help.akmi.com/a'), isFalse);
        await tester.pumpAndSettle();
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(launched, isEmpty);
      });
    });

    group('an article\'s way to the team', () {
      late List<Object?> launched;

      setUp(() => launched = []);

      Future<FakeWebViewController> openArticle(WidgetTester tester, FakeApi api, {void Function(BuildContext)? onContactTeam}) async {
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'launch') launched.add((call.arguments as Map)['url']);
          return true;
        });
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
        final client = await tester.runAsync(api.createClient);
        await tester.pumpWidget(
          harness(
            client!,
            const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/help-center/articles/abc123def4-x'),
            onContactTeam: onContactTeam,
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        return fakeWebViews.last;
      }

      FakeApi withContactUrl(String? url) => FakeApi({
        ...routes,
        'GET /v1/help': {...routes['GET /v1/help']! as Map<String, Object?>, 'contact_url': url},
      });

      List<Object?> contactClicks(FakeApi api) =>
          api.called('POST', '/v1/help/events').map((c) => c.body).where((b) => (b! as Map)['type'] == 'contact_click').toList();

      testWidgets('the help center\'s contact link opens the chat instead of the web page', (tester) async {
        final api = withContactUrl('https://acme.com/contact');
        var contacted = 0;
        final web = await openArticle(tester, api, onContactTeam: (_) => contacted++);

        expect(await web.tapLink('https://ACME.com/contact/#form'), isFalse, reason: 'prevented: the chat opens instead');
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        expect(contacted, 1);
        expect(launched, isEmpty, reason: 'neither the browser nor the web view opens it');
        expect(web.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-x?a44_embed=sdk');
        expect(contactClicks(api), [
          {'type': 'contact_click', 'article_id': 'abc123def4'},
        ]);

        expect(await web.tapLink('https://acme.com/pricing'), isFalse);
        await tester.pumpAndSettle();
        expect(launched, ['https://acme.com/pricing'], reason: 'other links on the same site still open in the browser');
        expect(contacted, 1);
      });

      testWidgets('a mailto contact link opens the chat too', (tester) async {
        final api = withContactUrl('mailto:Support@acme.com');
        var contacted = 0;
        final web = await openArticle(tester, api, onContactTeam: (_) => contacted++);
        expect(await web.tapLink('mailto:support@acme.com'), isFalse);
        await tester.pumpAndSettle();
        expect(contacted, 1);
        expect(launched, isEmpty);
      });

      testWidgets('"Talk to the team" under the article opens the chat', (tester) async {
        final api = withContactUrl(null);
        var contacted = 0;
        await openArticle(tester, api, onContactTeam: (_) => contacted++);
        await tester.tap(find.text('Talk to the team'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        expect(contacted, 1);
        expect(contactClicks(api), [
          {'type': 'contact_click', 'article_id': 'abc123def4'},
        ]);
      });

      testWidgets('without a contact action there\'s no button, and the contact link opens as it is', (tester) async {
        final api = withContactUrl('https://acme.com/contact');
        final web = await openArticle(tester, api);
        expect(find.text('Talk to the team'), findsNothing);
        expect(await web.tapLink('https://acme.com/contact'), isFalse);
        await tester.pumpAndSettle();
        expect(launched, ['https://acme.com/contact']);
      });

      testWidgets('without a contact action, a contact link tap still counts, once, and the link opens', (tester) async {
        final api = withContactUrl('https://acme.com/contact');
        final web = await openArticle(tester, api);
        expect(await web.tapLink('https://acme.com/contact'), isFalse);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        expect(launched, ['https://acme.com/contact'], reason: 'it opens as it did before');
        expect(web.current.toString(), 'https://akmi.agent44.ai/help-center/articles/abc123def4-x?a44_embed=sdk');
        expect(contactClicks(api), [
          {'type': 'contact_click', 'article_id': 'abc123def4'},
        ]);

        expect(await web.tapLink('https://acme.com/pricing'), isFalse);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        expect(contactClicks(api), hasLength(1), reason: 'other links don\'t count');
      });

      testWidgets('links the SDK doesn\'t open do nothing', (tester) async {
        final api = withContactUrl(null);
        final web = await openArticle(tester, api, onContactTeam: (_) {});
        for (final link in ['intent://scan#Intent;scheme=zxing;end', 'javascript:alert(1)', 'file:///etc/hosts', 'otherapp://x']) {
          expect(await web.tapLink(link), isFalse, reason: link);
        }
        await tester.pumpAndSettle();
        expect(launched, isEmpty);
      });
    });

    testWidgets('an article that can\'t load offline says so, and tries again', (tester) async {
      final api = FakeApi(routes);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ArticleScreen(articleId: 'abc123def4', url: 'https://akmi.agent44.ai/a')));
      await tester.pumpAndSettle();
      final web = fakeWebViews.last;
      web.fail(WebResourceErrorType.hostLookup);
      await tester.pumpAndSettle();
      expect(find.text('You\'re offline. Check your connection and try again.'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(web.history, hasLength(2), reason: 'the page loads again');
      expect(find.byType(ErrorView), findsNothing);

      web.fail(WebResourceErrorType.unknown, mainFrame: false);
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsNothing, reason: 'a failed image or script leaves the page');
      web.fail(WebResourceErrorType.badUrl);
      await tester.pumpAndSettle();
      expect(find.text('Something went wrong'), findsOneWidget, reason: 'not the browser\'s own message');
    });

    testWidgets('Ask AI streams an answer with its sources', (tester) async {
      final api = FakeApi({
        'POST /v1/help/ask': [
          {
            'sources': [
              {
                'n': 1,
                'articleId': 'u1',
                'publicId': 'abc123def4',
                'title': 'Get a refund',
                'href': 'https://x/help-center/articles/abc123def4-get-a-refund',
                'heading': null,
              },
            ],
          },
          {'delta': 'Open **Settings** '},
          {'delta': 'and tap Refund [1].'},
          {'done': true, 'answerId': 'a1', 'answered': true},
        ],
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const AskAiScreen()));
      await tester.enterText(find.byType(TextField), 'How do I get a refund?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.textContaining('and tap Refund', findRichText: true), findsOneWidget);
      expect(find.text('Sources'), findsOneWidget);
      expect(find.text('Get a refund'), findsOneWidget);
      expect((api.called('POST', '/v1/help/ask').single.body! as Map)['question'], 'How do I get a refund?');
    });

    testWidgets('Ask AI without an answer offers the team', (tester) async {
      var contacted = false;
      final api = FakeApi({
        'POST /v1/help/ask': [
          {'sources': <Object>[]},
          {'done': true, 'answerId': null, 'answered': false},
        ],
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const AskAiScreen(), onContactTeam: (_) => contacted = true));
      await tester.enterText(find.byType(TextField), 'Something unknown');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('We couldn\'t find an answer in our help articles.'), findsOneWidget);
      await tester.tap(find.text('Talk to the team'));
      expect(contacted, isTrue);
    });

    Future<void> ask(WidgetTester tester, String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('Ask AI cut off by a dropped connection fails and asks again', (tester) async {
      var calls = 0;
      final api = FakeApi({
        'POST /v1/help/ask': (Call _) => ++calls == 1
            ? ndjsonThen([
                {'sources': <Object>[]},
                {'delta': 'Open Settings'},
              ], error: http.ClientException('Connection reset by peer'))
            : ndjsonThen([
                {'sources': <Object>[]},
                {'delta': 'Open Settings and tap Refund.'},
                {'done': true, 'answerId': 'a1', 'answered': true},
              ]),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const AskAiScreen(), onContactTeam: (_) {}));
      await ask(tester, 'How do I get a refund?');
      // The unfinished answer stays, with the error and a way to ask again. An uncaught
      // error would fail the test by itself.
      expect(find.textContaining('Open Settings', findRichText: true), findsOneWidget);
      expect(find.text('You\'re offline. Check your connection and try again.'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Talk to the team'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('POST', '/v1/help/ask'), hasLength(2));
      expect((api.called('POST', '/v1/help/ask').last.body! as Map)['question'], 'How do I get a refund?');
      expect(find.textContaining('and tap Refund', findRichText: true), findsOneWidget);
      expect(find.text('You\'re offline. Check your connection and try again.'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('Ask AI that the server closes mid-answer fails, in the app\'s strings', (tester) async {
      final api = FakeApi({
        'POST /v1/help/ask': (Call _) => ndjsonThen([
          {'status': 'thinking'},
          {'sources': <Object>[]},
          {'delta': 'Open Settings'},
        ]),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        MaterialApp(
          home: Agent44Scope(
            client: client!,
            strings: const Agent44Strings(askAiInterrupted: 'Réponse interrompue.', retry: 'Réessayer'),
            child: const AskAiScreen(),
          ),
        ),
      );
      await ask(tester, 'How do I get a refund?');
      expect(find.text('Réponse interrompue.'), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('Ask AI over the limit shows the server\'s message and no retry', (tester) async {
      final api = FakeApi({'POST /v1/help/ask': http.Response('{"error":"You\'ve asked a lot of questions. Try again later."}', 429)});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const AskAiScreen(), onContactTeam: (_) {}));
      await ask(tester, 'How do I get a refund?');
      expect(find.text('You\'ve asked a lot of questions. Try again later.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Talk to the team'), findsOneWidget);
    });
  });

  group('Messenger', () {
    Map<String, Object?> homeRoutes({Map<String, Object?> messenger = messengerJson, List<Object>? changelog}) => {
      'GET /v1/messenger': messenger,
      'GET /v1/conversations': {
        'conversations': [conversationJson(unread: true)],
      },
      'GET /v1/posts': {'posts': <Object>[], 'media_base': null, 'media_prefix': null},
      'GET /v1/changelog': {
        'entries':
            changelog ??
            [
              {'id': 'e1', 'title': 'Dark mode is here', 'published_at': '2026-11-17T10:00:00Z', 'labels': <Object>[]},
            ],
        'next_before': null,
      },
      'GET /v1/help': {'name': 'Akmi Help', 'search_placeholder': 'Search for help', 'ai_answers': false, 'tabs': <Object>[]},
      'GET /v1/help/collections': {
        'collections': [
          {'id': 'col1', 'parent_id': null, 'name': 'Billing', 'description': 'Plans and refunds', 'article_count': 3},
        ],
      },
      'GET /v1/help/articles': (Call call) => {
        'articles': [
          if (call.query['featured'] == '1')
            {'id': 'abc123def4', 'title': 'Get a refund', 'collection_id': 'col1', 'featured': true, 'url': 'https://x'},
        ],
      },
    };

    Future<void> pumpHome(
      WidgetTester tester,
      FakeApi api, {
      Size size = const Size(390, 844),
      MessengerScreen screen = const MessengerScreen(),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(const SizedBox()); // a fresh messenger, also when called again
      await tester.pumpWidget(harness(client!, screen));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    Future<void> openTab(WidgetTester tester, String label) async {
      await tester.tap(find.descendant(of: find.byType(Semantics), matching: find.text(label)).last);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('home shows the greeting, availability, the latest conversation, popular articles and the newest update', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api, size: const Size(390, 1400));
      expect(find.textContaining('Hi there!'), findsOneWidget);
      expect(find.text('Hi there 👋'), findsNothing, reason: 'emoji don\'t draw on every device');
      expect(find.text('How can we help?'), findsOneWidget, reason: 'under the greeting');
      expect(find.text('Ask us anything.'), findsNothing, reason: 'the workspace\'s intro isn\'t on the home');
      expect(find.text('Akmi'), findsOneWidget, reason: 'the workspace\'s name, by its logo');
      expect(find.text('Usually replies in a few minutes'), findsOneWidget);
      expect(find.text('Recent message'), findsOneWidget);
      expect(find.text('How can I help?'), findsOneWidget);
      expect(find.text('Popular articles'), findsOneWidget);
      expect(find.text('Get a refund'), findsOneWidget);
      expect(find.text('Latest updates'), findsOneWidget);
      expect(find.text('Dark mode is here'), findsOneWidget);
      expect(find.text('Powered by'), findsOneWidget);
      for (final tab in ['Home', 'Messages', 'Help', 'Updates']) {
        expect(find.text(tab), findsOneWidget, reason: 'the $tab tab');
      }
    });

    testWidgets('without a greeting or intro, the home says "Hi there!" and "How can we help?"', (tester) async {
      final api = FakeApi(
        homeRoutes(
          messenger: {
            ...messengerJson,
            'messenger': {'greeting': '', 'intro': '', 'position': 'right', 'show_help': true},
          },
        ),
      );
      await pumpHome(tester, api);
      expect(find.textContaining('Hi there!'), findsOneWidget);
      expect(find.text('How can we help?'), findsOneWidget);
    });

    testWidgets('the home\'s button opens a new conversation', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      await tester.tap(find.widgetWithText(FilledButton, 'Send us a message'));
      await tester.pumpAndSettle();
      expect(find.byType(ConversationScreen), findsOneWidget);
    });

    testWidgets('the home shows the reply time, whatever the intro says', (tester) async {
      final api = FakeApi(
        homeRoutes(
          messenger: {
            ...messengerJson,
            'messenger': {'greeting': 'Hi', 'intro': 'We usually reply in a few minutes.', 'position': 'right', 'show_help': true},
          },
        ),
      );
      await pumpHome(tester, api);
      expect(find.text('Hi!'), findsOneWidget);
      expect(find.text('We usually reply in a few minutes.'), findsNothing);
      expect(find.text('Usually replies in a few minutes'), findsOneWidget);
    });

    testWidgets('the messages tab lists conversations and starts new ones', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      await openTab(tester, 'Messages');
      expect(find.text('Akmi support'), findsOneWidget, reason: 'a conversation without a subject is the workspace\'s');
      expect(find.text('How can I help?'), findsOneWidget);
      await tester.tap(find.text('Ask a question'));
      await tester.pumpAndSettle();
      expect(find.byType(ConversationScreen), findsOneWidget);
    });

    testWidgets('the help tab shows the help center, and its search opens the search screen', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      await openTab(tester, 'Help');
      expect(find.text('Billing'), findsOneWidget);
      expect(find.text('3 articles'), findsOneWidget);
      expect(find.text('Popular articles'), findsNothing, reason: 'the home shows them');
      await tester.tap(find.text('Search for help'));
      await tester.pumpAndSettle();
      expect(find.byType(HelpSearchScreen), findsOneWidget);
    });

    testWidgets('the updates tab shows the changelog', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      await openTab(tester, 'Updates');
      expect(find.text('Latest updates'), findsOneWidget);
      expect(find.text('Dark mode is here'), findsOneWidget);
    });

    testWidgets('without a help center or updates, those tabs are left out', (tester) async {
      final api = FakeApi(
        homeRoutes(
          messenger: {
            ...messengerJson,
            'messenger': {'greeting': 'Hi', 'intro': '', 'position': 'right', 'show_help': false},
          },
          changelog: const [],
        ),
      );
      await pumpHome(tester, api);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Help'), findsNothing);
      expect(find.text('Updates'), findsNothing);
      expect(find.text('Popular articles'), findsNothing);
      expect(find.text('Latest updates'), findsNothing);
    });

    testWidgets('with the Updates tab switched off, the newest update stays on the home', (tester) async {
      final api = FakeApi(
        homeRoutes(
          messenger: {
            ...messengerJson,
            'messenger': {'greeting': 'Hi', 'intro': '', 'position': 'right', 'show_help': true, 'show_updates': false},
          },
        ),
      );
      await pumpHome(tester, api);
      expect(find.text('Updates'), findsNothing);
      expect(find.text('Latest updates'), findsOneWidget);
      expect(find.text('Dark mode is here'), findsOneWidget);
    });

    testWidgets('a messenger that can\'t load offline shows Try again, and reports no uncaught error', (tester) async {
      // Settings fails first; the conversations fail after it, when nothing may be listening any more.
      final conversations = Completer<Object?>();
      final api = FakeApi({
        ...homeRoutes(),
        'GET /v1/messenger': (Call _) => throw http.ClientException('offline'),
        'GET /v1/conversations': (Call _) => conversations.future,
      });
      await pumpHome(tester, api);
      await tester.pump(const Duration(seconds: 2)); // settings' retries give up
      expect(find.text('Try again'), findsOneWidget);
      // flutter_test fails the test on an error that reaches the zone uncaught, as a crash reporter would see it.
      conversations.completeError(http.ClientException('offline'));
      await tester.pump(const Duration(seconds: 2)); // and so do the conversations'
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('on a tablet the tabs are on a rail at the side, and the home has two columns', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api, size: const Size(834, 1112));
      final home = tester.getRect(find.text('Home'));
      final greeting = tester.getRect(find.textContaining('Hi there!'));
      expect(home.right, lessThan(greeting.left), reason: 'the rail is at the start');
      expect(tester.getTopLeft(find.text('Messages')).dy, greaterThan(home.bottom), reason: 'the tabs stack down the rail');
      expect(find.text('Akmi'), findsOneWidget, reason: 'the name over the greeting');
      final recent = tester.getRect(find.text('Recent message'));
      final articles = tester.getRect(find.text('Popular articles'));
      expect(recent.top, articles.top, reason: 'conversations and help side by side');
      expect(articles.left, greaterThan(recent.right));
      expect(tester.getRect(find.text('Latest updates')).left, articles.left, reason: 'updates under the articles');
      final button = tester.getRect(find.widgetWithText(FilledButton, 'Send us a message'));
      expect(button.right, lessThan(articles.left), reason: 'the button is as wide as the first column');

      await openTab(tester, 'Messages');
      expect(find.text('Akmi support'), findsOneWidget);
      expect(
        tester.getRect(find.text('Ask a question')).bottom,
        lessThan(tester.getRect(find.text('Powered by')).top),
        reason: 'the button sits over the footer',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a phone the tabs are along the bottom', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      final home = tester.getRect(find.text('Home'));
      expect(home.top, greaterThan(700));
      expect(tester.getCenter(find.text('Messages')).dy, moreOrLessEquals(home.center.dy, epsilon: 1));
    });

    testWidgets('a reload that fails keeps the home and its tabs, and offers Try again in a snack bar', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      api.offline = true;
      await openTab(tester, 'Messages');
      await openTab(tester, 'Home'); // back home, it reloads
      await tester.pump(const Duration(seconds: 2)); // settings' retries give up
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorView), findsNothing, reason: 'nothing replaces the messenger once it has loaded');
      expect(find.textContaining('Hi there!'), findsOneWidget);
      for (final tab in ['Home', 'Messages', 'Help', 'Updates']) {
        expect(find.text(tab), findsOneWidget, reason: 'the $tab tab stays');
      }
      expect(find.widgetWithText(SnackBar, 'You\'re offline. Check your connection and try again.'), findsOneWidget);

      api.offline = false;
      final loads = api.called('GET', '/v1/messenger').length;
      await tester.tap(find.widgetWithText(SnackBarAction, 'Try again'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('GET', '/v1/messenger').length, greaterThan(loads), reason: 'Try again loads the home again');
      expect(find.textContaining('Hi there!'), findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
    });

    testWidgets('tapping Home again while it reloads joins that reload', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      final held = Completer<Object?>();
      api.routes['GET /v1/posts'] = (Call _) => held.future;
      final before = api.called('GET', '/v1/posts').length;
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Messages'));
        await tester.pump();
        await tester.tap(find.text('Home'));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(api.called('GET', '/v1/posts').length, before + 1, reason: 'one reload, not one per tap');
      held.complete({'posts': <Object>[], 'media_base': null, 'media_prefix': null});
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hi there!'), findsOneWidget);
    });

    testWidgets('a changelog that fails to reload keeps the updates tab', (tester) async {
      final api = FakeApi(homeRoutes());
      await pumpHome(tester, api);
      expect(find.text('Updates'), findsOneWidget);
      api.routes['GET /v1/changelog'] = (Call _) => throw http.ClientException('offline');
      await openTab(tester, 'Messages');
      await openTab(tester, 'Home');
      await tester.pump(const Duration(seconds: 2)); // the changelog's retries give up
      await tester.pumpAndSettle();
      expect(api.called('GET', '/v1/changelog').length, greaterThan(1), reason: 'the reload asked for it');
      expect(find.text('Updates'), findsOneWidget, reason: 'a flaky request doesn\'t take the tab away');
      expect(find.text('Dark mode is here'), findsOneWidget, reason: 'the newest update stays on the home');
    });

    testWidgets('the messages tab has a badge with the unread conversations, on the bar and on the rail', (tester) async {
      final api = FakeApi({
        ...homeRoutes(),
        'GET /v1/conversations': {
          'conversations': [conversationJson(id: 'c1', unread: true), conversationJson(id: 'c2', unread: true), conversationJson(id: 'c3')],
        },
      });
      await pumpHome(tester, api);
      expect(find.descendant(of: find.byType(Badge), matching: find.text('2')), findsOneWidget);
      expect(find.bySemanticsLabel('Messages, 2 unread'), findsOneWidget);
      expect(find.bySemanticsLabel('Home'), findsOneWidget, reason: 'only the messages tab counts');

      api.routes['GET /v1/conversations'] = {
        'conversations': [conversationJson(id: 'c1'), conversationJson(id: 'c2')],
      };
      await openTab(tester, 'Messages');
      await openTab(tester, 'Home');
      expect(find.text('2'), findsNothing, reason: 'read, the badge goes');
      expect(find.bySemanticsLabel('Messages'), findsOneWidget);

      api.routes['GET /v1/conversations'] = {
        'conversations': [for (var i = 0; i < 12; i++) conversationJson(id: 'c$i', unread: true)],
      };
      await pumpHome(tester, api, size: const Size(834, 1112));
      expect(
        find.descendant(of: find.byType(Badge), matching: find.text('9+')),
        findsOneWidget,
        reason: 'the rail has it too',
      );
      expect(find.bySemanticsLabel('Messages, 12 unread'), findsOneWidget);
    });

    testWidgets('the home shows the newest unread conversation over newer read ones', (tester) async {
      final api = FakeApi({
        ...homeRoutes(),
        'GET /v1/conversations': {
          'conversations': [
            conversationJson(id: 'c1'),
            {
              ...conversationJson(id: 'c2', unread: true),
              'last_message_at': '2026-11-18T09:00:00.000000+00:00',
              'last_message_preview': 'Your refund is on its way',
            },
          ],
        },
      });
      await pumpHome(tester, api);
      expect(find.text('Your refund is on its way'), findsOneWidget);
      expect(find.text('How can I help?'), findsNothing, reason: 'the newer conversation is read');
    });

    testWidgets('opened on a tab it doesn\'t have, the home shows and is kept like any tab', (tester) async {
      final api = FakeApi(homeRoutes(changelog: const []));
      await pumpHome(tester, api, screen: const MessengerScreen(initialTab: MessengerTab.updates));
      expect(find.textContaining('Hi there!'), findsOneWidget);
      expect(find.text('Updates'), findsNothing);
      await openTab(tester, 'Messages');
      expect(find.text('Akmi support'), findsOneWidget);
      expect(find.textContaining('Hi there!', skipOffstage: false), findsOneWidget, reason: 'the home stays built behind the messages tab');
    });

    testWidgets('on a tablet, the home\'s footer clears the bottom inset; on a phone, the bar takes it', (tester) async {
      final api = FakeApi(homeRoutes());
      tester.view.padding = const FakeViewPadding(bottom: 34);
      await pumpHome(tester, api, size: const Size(834, 1112));
      expect(tester.getRect(find.byType(PoweredByAgent44)).bottom, moreOrLessEquals(1112 - 34 - 12, epsilon: 1));

      // Above the bar on phones, the same with an inset as without one.
      double gap() => tester.getRect(find.text('Home')).top - tester.getRect(find.byType(PoweredByAgent44)).bottom;
      await pumpHome(tester, api, size: const Size(390, 1400));
      final withInset = gap();
      tester.view.resetPadding();
      await pumpHome(tester, api, size: const Size(390, 1400));
      expect(withInset, moreOrLessEquals(gap(), epsilon: 1));
    });

    testWidgets('screens opened on their own end their lists clear of the bottom inset', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);
      final api = FakeApi({
        ...homeRoutes(),
        'GET /v1/help/search': {
          'results': [
            {'id': 'a1', 'title': 'Get a refund', 'excerpt': 'How refunds work'},
          ],
        },
      });
      final client = (await tester.runAsync(api.createClient))!;
      double bottom() => tester.widget<ListView>(find.byType(ListView)).padding!.resolve(TextDirection.ltr).bottom;
      Future<void> show(Widget screen) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(harness(client, screen));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }

      await show(const ChangelogScreen());
      expect(bottom(), 24 + 34, reason: 'the changelog');
      await show(const HelpCenterScreen());
      expect(bottom(), 24 + 34, reason: 'the help center');
      await tester.tap(find.text('Billing'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListView>(find.byType(ListView).last).padding!.resolve(TextDirection.ltr).bottom,
        32 + 34,
        reason: 'a collection',
      );
      await show(const HelpSearchScreen(initialQuery: 'refund'));
      expect(find.text('Get a refund'), findsOneWidget);
      expect(bottom(), 24 + 34, reason: 'the search');
    });

    testWidgets('the first message opens a conversation', (tester) async {
      final api = FakeApi({
        'POST /v1/conversations': (Call call) => {
          'conversation': conversationJson(),
          'messages': [messageJson('m1', 'user', (call.body! as Map)['body'] as String)],
        },
        'GET /v1/conversations/c1': {'conversation': conversationJson(), 'messages': <Object>[]},
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
      await tester.enterText(find.byType(TextField), 'My purchase failed');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('POST', '/v1/conversations').single.body, sentBody({'body': 'My purchase failed'}));
      expect(find.text('My purchase failed'), findsOneWidget);
      expect(ConversationScreen.isOpen('c1'), isTrue);
    });

    testWidgets('an open conversation loads, polls with since, and marks read', (tester) async {
      var polls = 0;
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) {
          if (call.query['since'] == null) {
            return {
              'conversation': conversationJson(unread: true),
              'messages': [
                messageJson('m1', 'user', 'Hello'),
                messageJson(
                  'm2',
                  'agent',
                  'Try restarting [1]',
                  at: '2026-11-19T10:01:00.654321+00:00',
                  sources: [
                    {'n': 1, 'title': 'Restarting', 'url': 'https://x/help-center/articles/abc123def4-restart'},
                  ],
                ),
              ],
            };
          }
          polls++;
          expect(call.query['since'], '2026-11-19T10:01:00.654321+00:00');
          return {
            'conversation': conversationJson(),
            'messages': [messageJson('m3', 'teammate', 'Priya here, looking now', at: '2026-11-19T10:02:00.000001+00:00')],
          };
        },
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Try restarting [1]'), findsOneWidget);
      expect(find.text('Restarting'), findsOneWidget);
      expect(find.text('Ava'), findsOneWidget);
      expect(find.text('AI'), findsOneWidget, reason: 'the AI agent gets a pill next to its name');
      expect(api.called('POST', '/v1/conversations/c1/read'), isNotEmpty);

      await tester.pump(const Duration(seconds: 4));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(polls, 1);
      expect(find.text('Priya here, looking now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a closed conversation asks for a rating', (tester) async {
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) => {
          'conversation': conversationJson(status: 'closed', ratingRequested: api0.called('POST', '/v1/conversations/c1/rating').isEmpty),
          'messages': [messageJson('m1', 'teammate', 'All sorted!')],
        },
        'POST /v1/conversations/c1/rating': null,
      });
      api0 = api;
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('How did we do?'), findsOneWidget);
      expect(find.text('This conversation is closed. Write to reopen it.'), findsOneWidget);
      await tester.tap(find.byTooltip('5 of 5'));
      await tester.pump();
      await tester.tap(find.text('Send rating'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(api.called('POST', '/v1/conversations/c1/rating').single.body, {'rating': 5});
      expect(find.text('How did we do?'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refused send stays in the thread as not sent, with the server\'s reason', (tester) async {
      final api = FakeApi({
        'GET /v1/conversations/c1': {'conversation': conversationJson(), 'messages': <Object>[]},
        'POST /v1/conversations/c1/messages': http.Response('{"error":"You\'re sending messages too fast. Wait a moment."}', 429),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hello?');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.pump();
      // In the thread at once, and the box is free for the next message.
      expect(find.text('Hello?'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Hello?'), findsNothing);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('You\'re sending messages too fast. Wait a moment.'), findsOneWidget);
      expect(find.text('Hello?'), findsOneWidget, reason: 'nothing the user wrote is lost');
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1), reason: 'a refusal isn\'t retried by itself');
      await tester.pumpWidget(const SizedBox());
    });
  });
}

late FakeApi api0;
