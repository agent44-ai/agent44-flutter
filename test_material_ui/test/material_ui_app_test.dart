// The SDK's screens in an app built on package:material_ui, without
// MaterialUiCompatibilityBridge: material_ui has its own Theme, MaterialLocalizations,
// Material and ScaffoldMessenger, which the SDK's package:flutter/material widgets
// don't see. A thrown error (a missing MaterialLocalizations, an InkWell without a
// Material) fails the test.
// ignore_for_file: implementation_imports
import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/engagement/in_app_message_coordinator.dart';
import 'package:agent44/src/ui/material.dart' as legacy;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/fake_api.dart';
import '../../test/support/fake_webview.dart';

final _help = <String, Object?>{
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
    ],
  },
  'GET /v1/help/collections': {
    'collections': [
      {'id': 'col1', 'tab_id': 't1', 'parent_id': null, 'name': 'Billing', 'description': 'Plans', 'icon': null, 'article_count': 1},
    ],
  },
  'GET /v1/help/articles': {
    'articles': [
      {
        'id': 'abc123def4',
        'title': 'Get a refund',
        'excerpt': 'How refunds work',
        'tab_id': 't1',
        'collection_id': 'col1',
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
    'media_base': null,
    'media_prefix': null,
    'doc': {
      'type': 'doc',
      'content': [
        {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': 'Open Settings, then '},
            {
              'type': 'text',
              'text': 'Billing',
              'marks': [
                {
                  'type': 'link',
                  'attrs': {'href': 'https://example.com/billing'},
                },
              ],
            },
          ],
        },
      ],
    },
  },
  'POST /v1/help/events': null,
  'POST /v1/help/articles/abc123def4/feedback': null,
  'POST /v1/help/ask': [
    {'sources': <Object>[]},
    {'delta': 'Open Settings.'},
    {'done': true, 'answerId': 'a1', 'answered': true},
  ],
};

final _conversation = <String, Object?>{
  'GET /v1/messenger': messengerJson,
  'GET /v1/conversations': {
    'conversations': [conversationJson(id: 'c1')],
  },
  'GET /v1/conversations/c1': {
    'conversation': conversationJson(id: 'c1'),
    'messages': [messageJson('m1', 'teammate', 'How can I help?')],
  },
  'POST /v1/conversations/c1/read': null,
  'POST /v1/conversations/c1/messages': (Call call) => {
    'message': messageJson('m2', 'user', (call.body! as Map)['body'] as String, at: '2026-11-19T10:06:00.000000+00:00'),
  },
  'POST /v1/identify': null,
  'GET /v1/prompts': {'prompts': <Object>[], 'media_base': null, 'media_prefix': null},
};

Map<String, Object?> _prompt(String id, String kind, {String style = 'sheet', bool dismissible = true, String action = 'dismiss'}) => {
  'id': id,
  'kind': kind,
  'style': style,
  'title': 'Title $id',
  'body': 'Body $id',
  'image_url': null,
  'primary': {'label': 'Go $id', 'action': action, 'url': null},
  'secondary': dismissible ? {'label': 'Later'} : null,
  'dismissible': dismissible,
  'frequency': 'every_launch',
  'latest_version': '5.0',
  'store_url': 'https://apps.apple.com/app/id1',
  'sender': kind == 'chat' ? {'name': 'Priya', 'avatar_url': null} : null,
  'entry': null,
};

/// A material_ui app, in dark mode when the device is.
Widget _app({GlobalKey<NavigatorState>? navigatorKey, Widget? home, Locale? locale}) => MaterialApp(
  navigatorKey: navigatorKey,
  locale: locale,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  supportedLocales: const [Locale('en'), Locale('fr')],
  theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green)),
  darkTheme: ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.green, brightness: Brightness.dark),
  ),
  home: home ?? const Scaffold(body: Text('App')),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

/// The SDK's own (package:flutter/material) theme where [finder] is.
legacy.ThemeData _sdkTheme(WidgetTester tester, Finder finder) => legacy.Theme.of(tester.element(finder.first));

void _darkDevice(WidgetTester tester) {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// Fakes url_launcher: records each URL opened, and answers [result].
List<Object?> _fakeLauncher(WidgetTester tester, {bool result = true}) {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final launched = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    launched.add((call.arguments as Map)['url']);
    return result;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return launched;
}

void main() {
  group('screens pushed onto a material_ui navigator', () {
    Future<(FakeApi, Agent44Scope, GlobalKey<NavigatorState>)> open(
      WidgetTester tester,
      Map<String, Object?> routes,
      Widget screen, {
      Locale? locale,
    }) async {
      final api = FakeApi(routes);
      final client = (await tester.runAsync(api.createClient))!;
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(navigatorKey: key, locale: locale));
      final scope = Agent44Scope(client: client, child: const SizedBox.shrink());
      unawaited(scope.push<void>(key.currentContext!, screen));
      await _settle(tester);
      return (api, scope, key);
    }

    testWidgets('help center, article and Ask AI', (tester) async {
      final (api, scope, key) = await open(tester, _help, const HelpCenterScreen());
      expect(find.text('Search for articles'), findsOneWidget);
      expect(_sdkTheme(tester, find.text('Search for articles')).brightness, Brightness.light);

      await tester.tap(find.text('Get a refund').first);
      await _settle(tester);
      // The article is its web page, in a web view under the SDK's header.
      expect(find.byType(ArticleScreen), findsOneWidget);
      expect(fakeWebViews.last.current.toString(), startsWith('https://'));
      expect(api.called('POST', '/v1/help/events'), isNotEmpty, reason: 'the view is recorded');

      await tester.tap(find.byType(legacy.BackButton));
      await _settle(tester);
      // The help center has no Ask AI row: the app opens it with Agent44.showAskAi.
      expect(find.text('Ask AI'), findsNothing);
      unawaited(scope.push<void>(key.currentContext!, const AskAiScreen()));
      await _settle(tester);
      await tester.enterText(find.byType(legacy.TextField), 'How do I get a refund?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester);
      expect(find.textContaining('Open Settings.', findRichText: true), findsOneWidget);

      key.currentState!.popUntil((route) => route.isFirst);
      await _settle(tester);
      expect(find.text('App'), findsOneWidget);
    });

    testWidgets('dark mode follows the device', (tester) async {
      _darkDevice(tester);
      await open(tester, _help, const HelpCenterScreen());
      expect(_sdkTheme(tester, find.text('Search for articles')).brightness, Brightness.dark);
    });

    testWidgets('a French app gets the fallback localizations too', (tester) async {
      await open(
        tester,
        _conversation,
        const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1)),
        locale: const Locale('fr'),
      );
      expect(find.text('How can I help?'), findsOneWidget);
      expect(legacy.MaterialLocalizations.of(tester.element(find.text('How can I help?'))), isNotNull);
    });

    testWidgets('conversation: send, the attach buttons, the text selection menu', (tester) async {
      final (api, _, _) = await open(
        tester,
        _conversation,
        const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1)),
      );
      expect(find.text('How can I help?'), findsOneWidget);

      await tester.enterText(find.byType(legacy.TextField), 'My purchase failed');
      await tester.pump();
      // Long-press opens the text selection toolbar ("Copy", "Paste"…), in the root overlay.
      await tester.longPress(find.byType(legacy.TextField));
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      // And a message bubble's (SelectableText).
      await tester.longPress(find.text('How can I help?'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(legacy.FilledButton, 'Send'));
      await _settle(tester);
      expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1));
      expect(find.text('My purchase failed'), findsOneWidget);

      // A file and a photo each have their own button (the pickers can't run here).
      expect(find.byTooltip('Attach'), findsOneWidget);
      expect(find.byTooltip('Attach a photo'), findsOneWidget);
    });
  });

  group('in-app messages on a material_ui navigator', () {
    Future<(InAppMessageCoordinator, FakeApi, GlobalKey<NavigatorState>)> setUp(WidgetTester tester, Map<String, Object?> prompt) async {
      final api = FakeApi({
        'GET /v1/prompts': {
          'prompts': [prompt],
          'media_base': null,
          'media_prefix': null,
        },
        'POST /v1/prompts/p1/events': null,
        'POST /v1/prompts/p1/reply': {'conversation': conversationJson(id: 'c9'), 'messages': <Object>[]},
      });
      final client = (await tester.runAsync(api.createClient))!;
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(navigatorKey: key));
      final scope = Agent44Scope(client: client, child: const SizedBox.shrink());
      final coordinator = InAppMessageCoordinator(client: client, scope: () => scope, navigator: () => key.currentState);
      return (coordinator, api, key);
    }

    List<Object?> events(FakeApi api) => api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']).toList();

    testWidgets('a modal', (tester) async {
      final (coordinator, api, _) = await setUp(tester, _prompt('p1', 'announcement', style: 'modal'));
      expect((await tester.runAsync(coordinator.check))?.id, 'p1');
      await _settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await _settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(events(api), ['shown', 'dismissed']);
    });

    testWidgets('a modal closed from its barrier', (tester) async {
      final (coordinator, api, _) = await setUp(tester, _prompt('p1', 'announcement', style: 'modal'));
      await tester.runAsync(coordinator.check);
      await _settle(tester);
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(events(api), ['shown', 'dismissed']);
    });

    testWidgets('a sheet, in dark mode', (tester) async {
      _darkDevice(tester);
      final (coordinator, api, _) = await setUp(tester, _prompt('p1', 'whats_new'));
      await tester.runAsync(coordinator.check);
      await _settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      expect(_sdkTheme(tester, find.text('Title p1')).brightness, Brightness.dark);
      await tester.tap(find.text('Go p1'));
      await _settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(events(api), ['shown', 'clicked']);
    });

    testWidgets('a chat', (tester) async {
      final (coordinator, api, _) = await setUp(tester, _prompt('p1', 'chat', style: 'modal'));
      await tester.runAsync(coordinator.check);
      await _settle(tester);
      expect(find.text('Priya'), findsOneWidget);
      await tester.enterText(find.byType(legacy.TextField), 'Yes please');
      await tester.tap(find.byTooltip('Reply'));
      await _settle(tester);
      expect(api.called('POST', '/v1/prompts/p1/reply').single.body, {'body': 'Yes please'});
      expect(find.text('Priya'), findsNothing);
    });

    testWidgets('a banner', (tester) async {
      final (coordinator, api, _) = await setUp(tester, _prompt('p1', 'announcement', style: 'banner'));
      await tester.runAsync(coordinator.check);
      await _settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      expect(find.text('App'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await _settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(events(api), ['shown', 'dismissed']);
    });

    testWidgets('a force update, whose snackbar shows when the store won\'t open', (tester) async {
      _fakeLauncher(tester, result: false);
      final (coordinator, _, _) = await setUp(
        tester,
        _prompt('p1', 'force_update', style: 'modal', dismissible: false, action: 'open_store'),
      );
      await tester.runAsync(coordinator.check);
      await _settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      await tester.tap(find.text('Go p1'));
      await _settle(tester);
      expect(find.text('Something went wrong'), findsOneWidget);
    });
  });

  group('SDK widgets in the app\'s own material_ui tree', () {
    late FakeApi api;
    late GlobalKey<NavigatorState> key;

    Future<void> configure(WidgetTester tester, Widget home) async {
      api = FakeApi({..._help, ..._conversation});
      key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(navigatorKey: key, home: const SizedBox()));
      await tester.runAsync(() async {
        await Agent44.configure(
          publicKey: testKey,
          storage: MemoryStorage(),
          httpClient: api.client,
          showInAppMessages: false,
          device: testDevice,
          navigatorKey: key,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpWidget(_app(navigatorKey: key, home: home));
      await _settle(tester);
    }

    testWidgets('the launcher, as a material_ui Scaffold\'s button, opens the chat', (tester) async {
      _darkDevice(tester);
      await configure(
        tester,
        Scaffold(
          body: const Text('App'),
          floatingActionButton: const Agent44Launcher(),
          // As the README's quick start: Agent44Launcher.location is flutter/material's type.
          floatingActionButtonLocation: Agent44Launcher.onLeft
              ? FloatingActionButtonLocation.startFloat
              : FloatingActionButtonLocation.endFloat,
        ),
      );
      expect(find.byType(Agent44Launcher), findsOneWidget);
      expect(_sdkTheme(tester, find.byTooltip('Chat with us')).brightness, Brightness.dark);
      await tester.longPress(find.byType(Agent44Launcher)); // its tooltip
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Agent44Launcher));
      await _settle(tester);
      expect(find.text('How can I help?'), findsOneWidget);
      key.currentState!.pop();
      await _settle(tester);
      expect(find.text('App'), findsOneWidget);
    });

    testWidgets('Agent44.embed in a material_ui tab', (tester) async {
      _darkDevice(tester);
      await configure(
        tester,
        Scaffold(
          appBar: AppBar(title: const Text('My app')),
          body: Agent44.embed(const HelpCenterScreen()),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.help), label: 'Help'),
              NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
            ],
          ),
        ),
      );
      expect(find.text('Search for articles'), findsOneWidget);
      expect(_sdkTheme(tester, find.text('Search for articles')).brightness, Brightness.dark);
      await tester.tap(find.text('Get a refund').first);
      await _settle(tester);
      expect(find.byType(ArticleScreen), findsOneWidget);
      expect(fakeWebViews.last.current, isNotNull, reason: 'the article\'s page loads in the web view');
    });

    testWidgets('a DocView placed straight in the app\'s tree', (tester) async {
      final launched = _fakeLauncher(tester);
      final doc = Doc.fromJson((_help['GET /v1/help/articles/abc123def4']! as Map)['doc']);
      await configure(tester, Scaffold(body: DocView(doc: doc)));
      await tester.tap(find.textContaining('Open Settings', findRichText: true));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(launched, hasLength(lessThanOrEqualTo(1)));
    });
  });
}
