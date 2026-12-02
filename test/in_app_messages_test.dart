import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/engagement/in_app_message_coordinator.dart';
import 'package:agent44/src/ui/messenger/messenger_style.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

Map<String, Object?> prompt(
  String id,
  String kind, {
  String style = 'sheet',
  String frequency = 'once',
  bool dismissible = true,
  String action = 'dismiss',
  String? storeUrl = 'https://apps.apple.com/app/id1',
}) => {
  'id': id,
  'kind': kind,
  'style': style,
  'title': 'Title $id',
  'body': 'Body $id',
  'image_url': null,
  'primary': {'label': 'Go $id', 'action': action, 'url': null},
  'secondary': dismissible ? {'label': 'Later'} : null,
  'dismissible': dismissible,
  'frequency': frequency,
  'latest_version': '5.0',
  'store_url': storeUrl,
  'sender': kind == 'chat' ? {'name': 'Priya', 'avatar_url': null} : null,
  'entry': null,
};

/// A route of the app's that doesn't cover the screen, as toast and snack bar packages
/// push: taps still reach the route under it.
class _ToastRoute extends OverlayRoute<void> {
  @override
  Iterable<OverlayEntry> createOverlayEntries() => [
    OverlayEntry(builder: (_) => const Positioned(top: 40, left: 16, child: Text('Saved'))),
  ];
}

void main() {
  Future<(InAppMessageCoordinator, FakeApi, GlobalKey<NavigatorState>)> setUp(
    WidgetTester tester,
    List<Object> prompts, {
    InAppMessageHandler? handler,
    void Function(String)? onOpenConversation,
    void Function(BuildContext)? onContactTeam,
    Map<String, Object?> routes = const {},
    DeviceContext device = testDevice,
    MessengerSettings? settings,
    Future<void> Function()? prepare,
  }) async {
    final api = FakeApi({
      'GET /v1/prompts': {'prompts': prompts, 'media_base': null, 'media_prefix': null},
      'POST /v1/prompts/p1/events': null,
      'POST /v1/prompts/p2/events': null,
      'POST /v1/prompts/p1/reply': {'conversation': conversationJson(id: 'c9'), 'messages': <Object>[]},
      ...routes,
    });
    final client = (await tester.runAsync(() => api.createClient(device: device)))!;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('App')),
      ),
    );
    final scope = Agent44Scope(
      client: client,
      settings: settings,
      workspaceBrandColor: settings?.brandColor,
      onOpenConversation: (_, id) => onOpenConversation?.call(id),
      onContactTeam: onContactTeam,
      child: const SizedBox.shrink(),
    );
    final coordinator = InAppMessageCoordinator(
      client: client,
      scope: () => scope,
      navigator: () => key.currentState,
      handler: handler,
      prepare: prepare,
    );
    return (coordinator, api, key);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  testWidgets('a force update blocks the app and can\'t be dismissed', (tester) async {
    final (coordinator, api, key) = await setUp(tester, [
      prompt('p1', 'force_update', style: 'modal', frequency: 'every_launch', dismissible: false, action: 'open_store'),
      prompt('p2', 'whats_new'),
    ]);
    final shown = await tester.runAsync(coordinator.check);
    await settle(tester);
    expect(shown!.id, 'p1');
    expect(find.text('Title p1'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    await key.currentState!.maybePop(); // PopScope blocks it: the screen stays
    await settle(tester);
    expect(find.text('Title p1'), findsOneWidget);
    expect(api.called('POST', '/v1/prompts/p1/events').first.body, containsPair('type', 'shown'));
    expect(api.called('GET', '/v1/prompts').single.query, containsPair('app_version', '4.2.1'));
  });

  testWidgets('only the first message shows, and "once" isn\'t shown again', (tester) async {
    final (coordinator, api, _) = await setUp(tester, [prompt('p1', 'recommended_update'), prompt('p2', 'announcement', style: 'modal')]);
    await tester.runAsync(coordinator.check);
    await settle(tester);
    expect(find.text('Title p1'), findsOneWidget);
    expect(find.text('Title p2'), findsNothing);
    await tester.tap(find.text('Later'));
    await settle(tester);
    expect(find.text('Title p1'), findsNothing);
    expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown', 'dismissed']);

    // The server still lists p1 (say, no viewer history): the device's own record hides it.
    final next = await tester.runAsync(() => coordinator.check(force: true));
    await settle(tester);
    expect(next!.id, 'p2');
    expect(find.text('Title p2'), findsOneWidget);
  });

  testWidgets('the device\'s system goes with the check, so updates it can\'t install are left out', (tester) async {
    final (ios, iosApi, _) = await setUp(
      tester,
      <Object>[],
      device: const DeviceContext(platform: 'ios', appVersion: '4.2.1', osVersion: '17.4.1'),
    );
    await tester.runAsync(ios.check);
    final iosQuery = iosApi.called('GET', '/v1/prompts').single.query;
    expect(iosQuery, containsPair('os_version', '17.4.1'));
    expect(iosQuery.containsKey('os_api_level'), isFalse, reason: 'iOS has no API level');

    final (android, androidApi, _) = await setUp(
      tester,
      <Object>[],
      device: const DeviceContext(platform: 'android', appVersion: '4.2.1', osVersion: '14', osApiLevel: 34),
    );
    await tester.runAsync(android.check);
    final androidQuery = androidApi.called('GET', '/v1/prompts').single.query;
    expect(androidQuery, containsPair('os_version', '14'));
    expect(androidQuery, containsPair('os_api_level', '34'));
    expect(androidQuery, containsPair('platform', 'android'));

    final (unknown, unknownApi, _) = await setUp(
      tester,
      <Object>[],
      device: const DeviceContext(platform: 'android', appVersion: '4.2.1'),
    );
    await tester.runAsync(unknown.check);
    final unknownQuery = unknownApi.called('GET', '/v1/prompts').single.query;
    expect(unknownQuery.containsKey('os_version') || unknownQuery.containsKey('os_api_level'), isFalse, reason: 'left out when unknown');
  });

  testWidgets('once per launch unless forced', (tester) async {
    final (coordinator, api, _) = await setUp(tester, <Object>[]);
    await tester.runAsync(coordinator.check);
    await tester.runAsync(coordinator.check);
    expect(api.called('GET', '/v1/prompts'), hasLength(1));
  });

  testWidgets('an app can take a message over', (tester) async {
    InAppMessage? handled;
    final (coordinator, _, _) = await setUp(
      tester,
      [prompt('p1', 'announcement', style: 'modal')],
      handler: (m) {
        handled = m;
        return true;
      },
    );
    await tester.runAsync(coordinator.check);
    await settle(tester);
    expect(handled?.id, 'p1');
    expect(find.text('Title p1'), findsNothing);
  });

  testWidgets('replying to a chat opens its conversation', (tester) async {
    String? opened;
    final (coordinator, api, _) = await setUp(tester, [prompt('p1', 'chat', style: 'modal')], onOpenConversation: (id) => opened = id);
    await tester.runAsync(coordinator.check);
    await settle(tester);
    expect(find.text('Priya'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Yes please');
    await tester.tap(find.byTooltip('Reply'));
    await settle(tester);
    expect(api.called('POST', '/v1/prompts/p1/reply').single.body, {'body': 'Yes please'});
    expect(opened, 'c9');
    expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown']);
  });

  testWidgets('a banner sits on top and can be closed', (tester) async {
    final (coordinator, api, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'banner')]);
    await tester.runAsync(coordinator.check);
    await settle(tester);
    expect(find.text('Title p1'), findsOneWidget);
    expect(find.text('App'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.text('Title p1'), findsNothing);
    expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown', 'dismissed']);
  });

  testWidgets('tapping a banner runs its action', (tester) async {
    final launched = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      launched.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), null),
    );
    final (coordinator, api, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'banner', action: 'open_store')]);
    await tester.runAsync(coordinator.check);
    await settle(tester);
    await tester.tap(find.text('Title p1'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Title p1'), findsNothing);
    expect(launched, ['https://apps.apple.com/app/id1']);
    expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown', 'clicked']);
  });

  group('the app\'s own screens', () {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    const entry = {
      'id': 'e1',
      'title': 'Offline lessons',
      'version': '2.4',
      'labels': ['new'],
      'doc': null,
      'url': null,
    };

    /// Fakes url_launcher: records each URL opened, and answers once [opened] completes
    /// (straight away without it).
    List<Object?> fakeLauncher(WidgetTester tester, {Completer<void>? opened}) {
      final launched = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
        launched.add((call.arguments as Map)['url']);
        await opened?.future;
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
      return launched;
    }

    /// Opens a screen of the app's over its home: where the user is when the message
    /// arrives, and what a stray pop would close.
    Future<void> openDetail(WidgetTester tester, GlobalKey<NavigatorState> key, [String name = 'Detail']) async {
      unawaited(key.currentState!.push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: Text(name)))));
      await tester.pumpAndSettle();
    }

    List<Object?> events(FakeApi api) => [for (final c in api.called('POST', '/v1/prompts/p1/events')) (c.body! as Map)['type']];

    /// Apple's lookup, answering only once the returned completer completes: an "Update"
    /// button whose store page takes a while to find.
    (Completer<void>, Map<String, Object?>) slowLookup() {
      final found = Completer<void>();
      return (
        found,
        {
          'GET /lookup': (Call _) => found.future.then<Object?>(
            (_) => {
              'results': [
                {'trackId': 7},
              ],
            },
          ),
        },
      );
    }

    testWidgets('a banner that opens the changelog puts it over the app\'s screen, which stays', (tester) async {
      final (coordinator, api, key) = await setUp(
        tester,
        [
          {...prompt('p1', 'announcement', style: 'banner', action: 'open_changelog'), 'entry': entry},
        ],
        routes: {
          'GET /v1/changelog/e1': {...entry, 'excerpt': null, 'published_at': '2026-11-01T09:00:00Z'},
        },
      );
      await openDetail(tester, key);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Detail'), findsOneWidget);

      await tester.tap(find.text('Title p1'));
      await settle(tester);
      expect(find.byType(ChangelogEntryScreen), findsOneWidget);
      expect(find.text('Offline lessons'), findsOneWidget);
      expect(
        find.text('Detail', skipOffstage: false),
        findsOneWidget,
        reason: 'the banner isn\'t a route: there was nothing of its own to pop',
      );
      expect(events(api), ['shown', 'clicked']);

      key.currentState!.pop(); // the changelog's back button
      await settle(tester);
      expect(find.byType(ChangelogEntryScreen), findsNothing);
      expect(find.text('Detail'), findsOneWidget, reason: 'back where the user was');
    });

    for (final style in ['sheet', 'modal']) {
      testWidgets('a $style that opens the changelog closes itself, not the app\'s screen', (tester) async {
        final (coordinator, _, key) = await setUp(
          tester,
          [
            {...prompt('p1', 'whats_new', style: style, action: 'open_changelog'), 'entry': entry},
          ],
          routes: {
            'GET /v1/changelog/e1': {...entry, 'excerpt': null, 'published_at': '2026-11-01T09:00:00Z'},
          },
        );
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);

        await tester.tap(find.text('Go p1'));
        await settle(tester);
        expect(find.byType(ChangelogEntryScreen), findsOneWidget);
        expect(find.text('Title p1', skipOffstage: false), findsNothing, reason: 'the entry opens in the message\'s place');

        key.currentState!.pop();
        await settle(tester);
        expect(find.text('Detail'), findsOneWidget);
        expect(find.text('Title p1'), findsNothing);
      });

      testWidgets('a double tap on a $style\'s button is one click, and closes only the $style', (tester) async {
        final opened = Completer<void>();
        final launched = fakeLauncher(tester, opened: opened);
        final (coordinator, api, key) = await setUp(tester, [prompt('p1', 'recommended_update', style: style, action: 'open_store')]);
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);

        await tester.tap(find.text('Go p1'));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(find.text('Go p1')); // the store hasn't opened yet
        await tester.pump(const Duration(milliseconds: 80));
        opened.complete();
        await settle(tester);

        expect(launched, ['https://apps.apple.com/app/id1'], reason: 'the store opens once');
        expect(events(api), ['shown', 'clicked']);
        expect(find.text('Title p1'), findsNothing);
        expect(find.text('Detail'), findsOneWidget, reason: 'the second tap must not pop the app\'s screen');
        expect(key.currentState!.canPop(), isTrue);
      });

      testWidgets('a $style\'s buttons close it, not a toast the app put over it', (tester) async {
        for (final (button, event) in [('Go p1', 'clicked'), ('Later', 'dismissed')]) {
          final (coordinator, api, key) = await setUp(tester, [prompt('p1', 'announcement', style: style, frequency: 'every_launch')]);
          await openDetail(tester, key);
          await tester.runAsync(coordinator.check);
          await settle(tester);
          unawaited(key.currentState!.push(_ToastRoute()));
          await tester.pumpAndSettle();
          expect(find.text('Saved'), findsOneWidget);

          await tester.tap(find.text(button));
          await settle(tester);
          expect(find.text('Title p1'), findsNothing, reason: button);
          expect(find.text('Saved'), findsOneWidget, reason: '$button: the top route is the app\'s');
          expect(find.text('Detail'), findsOneWidget);
          expect(events(api), ['shown', event]);
        }
      });

      testWidgets('closing a $style while its action runs doesn\'t close the app\'s screen afterwards', (tester) async {
        final launched = fakeLauncher(tester);
        final (found, routes) = slowLookup();
        final (coordinator, api, key) = await setUp(tester, [
          prompt('p1', 'recommended_update', style: style, action: 'open_store', storeUrl: null),
        ], routes: routes);
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);

        await tester.tap(find.text('Go p1'));
        await settle(tester);
        expect(api.called('GET', '/lookup'), hasLength(1));
        expect(find.text('Title p1'), findsOneWidget, reason: 'still looking the store page up');

        await tester.binding.handlePopRoute(); // the user gives up waiting
        await settle(tester);
        expect(find.text('Title p1'), findsNothing);
        expect(find.text('Detail'), findsOneWidget);

        found.complete();
        await settle(tester);
        expect(launched, ['https://apps.apple.com/app/id7']);
        expect(find.text('Detail'), findsOneWidget, reason: 'the message was already closed: nothing else is');
        expect(key.currentState!.canPop(), isTrue);
        expect(events(api), ['shown', 'clicked']);
      });

      testWidgets('a $style whose action finishes under another screen is taken out from under it', (tester) async {
        fakeLauncher(tester);
        final (found, routes) = slowLookup();
        final (coordinator, _, key) = await setUp(tester, [
          prompt('p1', 'recommended_update', style: style, action: 'open_store', storeUrl: null),
        ], routes: routes);
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);

        await tester.tap(find.text('Go p1'));
        await settle(tester);
        await openDetail(tester, key, 'Checkout'); // the app moves on by itself (a deep link, say)
        expect(find.text('Checkout'), findsOneWidget);

        found.complete();
        await settle(tester);
        expect(find.text('Checkout'), findsOneWidget, reason: 'the app\'s screen on top stays');
        expect(find.text('Title p1', skipOffstage: false), findsNothing);

        key.currentState!.pop();
        await settle(tester);
        expect(find.text('Detail'), findsOneWidget);
        expect(find.text('Title p1'), findsNothing);
      });

      testWidgets('the system\'s back doesn\'t close a $style that isn\'t dismissible', (tester) async {
        final (coordinator, api, key) = await setUp(tester, [prompt('p1', 'announcement', style: style, dismissible: false)]);
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);
        expect(find.text('Title p1'), findsOneWidget);
        expect(find.text('Later'), findsNothing);

        expect(await tester.binding.handlePopRoute(), isTrue, reason: 'handled: the app isn\'t left either');
        await settle(tester);
        expect(find.text('Title p1'), findsOneWidget);
        expect(events(api), ['shown']);

        await tester.tap(find.text('Go p1')); // its own button is the way out
        await settle(tester);
        expect(find.text('Title p1'), findsNothing);
        expect(find.text('Detail'), findsOneWidget);
        expect(events(api), ['shown', 'clicked']);
      });

      testWidgets('the system\'s back closes a dismissible $style, reported as dismissed once', (tester) async {
        final (coordinator, api, key) = await setUp(tester, [prompt('p1', 'announcement', style: style)]);
        await openDetail(tester, key);
        await tester.runAsync(coordinator.check);
        await settle(tester);
        expect(find.text('Title p1'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(find.text('Title p1'), findsNothing);
        expect(find.text('Detail'), findsOneWidget);
        expect(events(api), ['shown', 'dismissed']);
      });
    }

    testWidgets('a chat closed as its reply is sent doesn\'t close the app\'s screen', (tester) async {
      final sent = Completer<void>();
      String? opened;
      final (coordinator, _, key) = await setUp(
        tester,
        [prompt('p1', 'chat', style: 'modal')],
        onOpenConversation: (id) => opened = id,
        routes: {
          'POST /v1/prompts/p1/reply': (Call _) =>
              sent.future.then<Object?>((_) => {'conversation': conversationJson(id: 'c9'), 'messages': <Object>[]}),
        },
      );
      await openDetail(tester, key);
      await tester.runAsync(coordinator.check);
      await settle(tester);

      await tester.enterText(find.byType(TextField), 'Yes please');
      await tester.tap(find.byTooltip('Reply'));
      await tester.pump();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump(); // closing, still on screen
      expect(find.text('Priya'), findsOneWidget);

      sent.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Priya'), findsNothing);
      expect(find.text('Detail'), findsOneWidget, reason: 'the dialog was already closing: the reply must not pop again');
      expect(key.currentState!.canPop(), isTrue);
      expect(opened, 'c9');
    });

    testWidgets('a banner tapped twice runs its action once', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, api, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'banner', action: 'open_store')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Title p1'));
      await tester.tap(find.text('Title p1'));
      await settle(tester);
      expect(launched, ['https://apps.apple.com/app/id1']);
      expect(events(api), ['shown', 'clicked']);
    });
  });

  group('look', () {
    final lingoroo = MessengerSettings.fromJson({'name': 'Lingoroo', 'brand_color': '#0e7c5a'});
    const brand = Color(0xFF0E7C5A);

    /// The colour the brand gradient is drawn in, from the shown message.
    Color gradientColor(WidgetTester tester) {
      final element = tester.element(find.byType(BrandGradient).first);
      return MessengerPalette.of(element).brand;
    }

    for (final (kind, style) in [
      ('recommended_update', 'sheet'),
      ('whats_new', 'sheet'),
      ('announcement', 'modal'),
      ('announcement', 'sheet'),
      ('announcement', 'banner'),
      ('chat', 'modal'),
    ]) {
      testWidgets('$kind as a $style is drawn on the brand gradient', (tester) async {
        final (coordinator, _, _) = await setUp(tester, [prompt('p1', kind, style: style)], settings: lingoroo);
        await tester.runAsync(coordinator.check);
        await settle(tester);
        expect(find.byType(BrandGradient), findsOneWidget);
        expect(gradientColor(tester), brand, reason: 'the dashboard\'s brand colour');
        expect(find.byType(BrandDots), kind == 'chat' ? findsOneWidget : findsNothing, reason: 'dots on chat messages only');
      });
    }

    testWidgets('a force update is drawn on the brand gradient, under the app\'s name', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [
        prompt('p1', 'force_update', style: 'modal', frequency: 'every_launch', dismissible: false, action: 'open_store'),
      ], settings: lingoroo);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.byType(BrandGradient), findsOneWidget);
      expect(gradientColor(tester), brand);
      expect(find.text('Lingoroo'), findsOneWidget);
    });

    testWidgets('a recommended update shows its version', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [prompt('p1', 'recommended_update')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Version 5.0'), findsOneWidget);
    });

    testWidgets('What\'s New shows its labels', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [
        {
          ...prompt('p1', 'whats_new', action: 'open_changelog'),
          'entry': {
            'id': 'e1',
            'title': '2.4',
            'version': '2.4',
            'labels': ['new', 'improved'],
            'doc': null,
            'url': null,
          },
        },
      ]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Improved'), findsOneWidget);
    });

    testWidgets('a chat names the sender\'s workspace', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [prompt('p1', 'chat', style: 'modal')], settings: lingoroo);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.textContaining('Priya from Lingoroo', findRichText: true), findsOneWidget);
    });

    testWidgets('a chat on a small phone at 2× text scrolls its message, keeping the reply field', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final (coordinator, _, _) = await setUp(tester, [
        {
          ...prompt('p1', 'chat', style: 'modal'),
          'body': 'This version fixes a crash when you open your saved lessons, and makes sync faster.',
        },
      ], settings: lingoroo);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'nothing overflows');
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
    });

    testWidgets('a tablet gets the wider layout, still up to its maximum width', (tester) async {
      tester.view.physicalSize = const Size(834, 1194) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final (coordinator, _, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      final card = tester.getSize(find.ancestor(of: find.text('Title p1'), matching: find.byType(Material)).first);
      expect(card.width, 520);
    });

    testWidgets('a modal sits flat on the dimmed app, with no shadow', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      final shadows = tester
          .widgetList<DecoratedBox>(find.ancestor(of: find.text('Title p1'), matching: find.byType(DecoratedBox)))
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.boxShadow?.isNotEmpty ?? false);
      expect(shadows, isEmpty);
      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.elevation, 0);
    });

    testWidgets('in dark mode the card is a dark grey with a hairline edge', (tester) async {
      final (coordinator, _, key) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal')]);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          theme: ThemeData(brightness: Brightness.dark),
          home: const Scaffold(body: Text('App')),
        ),
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      final card = tester.widget<Material>(find.ancestor(of: find.text('Title p1'), matching: find.byType(Material)).first);
      final context = tester.element(find.text('Title p1'));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(card.color, MessengerPalette.of(context).card);
      expect((card.shape! as RoundedRectangleBorder).side.color, MessengerPalette.of(context).border);
    });

    testWidgets('a message waits for the settings to load first', (tester) async {
      final loaded = Completer<void>();
      var prepared = 0;
      final (coordinator, api, _) = await setUp(
        tester,
        [prompt('p1', 'announcement', style: 'modal')],
        prepare: () {
          prepared++;
          return loaded.future;
        },
      );
      await tester.runAsync(() async {
        final check = coordinator.check();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(prepared, 1);
        expect(api.called('POST', '/v1/prompts/p1/events'), isEmpty, reason: 'not shown yet');
        loaded.complete();
        await check;
      });
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
    });
  });

  group('force updates', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');

    /// Fakes url_launcher: records each URL opened, and answers [result].
    List<Object?> fakeLauncher(WidgetTester tester, {bool result = true}) {
      final launched = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        launched.add((call.arguments as Map)['url']);
        return result;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      return launched;
    }

    Map<String, Object?> forceUpdate({String? storeUrl}) => prompt(
      'p1',
      'force_update',
      style: 'modal',
      frequency: 'every_launch',
      dismissible: false,
      action: 'open_store',
      storeUrl: storeUrl,
    );

    testWidgets('the navigator completes a route the app removes (what re-showing relies on)', (tester) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Text('Home')));
      final navigator = key.currentState!;
      final completed = <String>[];
      Route<void> route(String name) => MaterialPageRoute<void>(builder: (_) => Text(name));

      unawaited(navigator.push(route('a')).then((_) => completed.add('a')));
      await tester.pumpAndSettle();
      unawaited(navigator.pushAndRemoveUntil(route('b'), (_) => false).then((_) => completed.add('b')));
      await tester.pumpAndSettle();
      expect(completed, ['a'], reason: 'pushAndRemoveUntil completes the removed route');

      unawaited(navigator.pushReplacement(route('c')).then((_) => completed.add('c')));
      await tester.pumpAndSettle();
      expect(completed, ['a', 'b'], reason: 'pushReplacement completes the replaced route');

      final d = route('d');
      unawaited(navigator.push(d).then((_) => completed.add('d')));
      await tester.pumpAndSettle();
      navigator.removeRoute(d);
      await tester.pumpAndSettle();
      expect(completed, ['a', 'b', 'd'], reason: 'removeRoute completes it too');
    });

    testWidgets('with no store page to send the user to, it\'s skipped and the next message shows', (tester) async {
      final (coordinator, api, key) = await setUp(tester, [
        forceUpdate(),
        prompt('p2', 'whats_new'),
      ], device: const DeviceContext(platform: 'ios', appVersion: '4.2.1')); // no store link, no bundle id
      final shown = await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(shown!.id, 'p2');
      expect(find.text('Title p1'), findsNothing);
      expect(api.called('POST', '/v1/prompts/p1/events'), isEmpty);
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(find.text('App'), findsOneWidget);
      expect(key.currentState!.canPop(), isFalse);
    });

    testWidgets('an iOS app Apple doesn\'t list isn\'t trapped either', (tester) async {
      final (coordinator, api, _) = await setUp(
        tester,
        [forceUpdate()],
        routes: {
          'GET /lookup': {'resultCount': 0, 'results': <Object>[]},
        },
      );
      expect(await tester.runAsync(coordinator.check), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(find.text('App'), findsOneWidget);
      expect(api.called('GET', '/lookup').single.query, {'bundleId': 'com.example.app'});
      await tester.runAsync(coordinator.retryIfIncomplete);
      expect(api.called('GET', '/v1/prompts'), hasLength(1), reason: 'the check finished: it isn\'t repeated');
    });

    testWidgets('without a store link, iOS finds the App Store page from the bundle id', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, api, _) = await setUp(
        tester,
        [forceUpdate()],
        device: const DeviceContext(platform: 'ios', appVersion: '4.2.1', bundleId: 'com.example.app', locale: 'en-GB'),
        routes: {
          'GET /lookup': {
            'resultCount': 1,
            'results': [
              {'trackId': 123, 'trackViewUrl': 'https://apps.apple.com/gb/app/example/id123?uo=4'},
            ],
          },
        },
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(api.called('GET', '/lookup').single.query, {'bundleId': 'com.example.app', 'country': 'gb'});
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(launched, ['https://apps.apple.com/app/id123']);
      expect(find.text('Title p1'), findsOneWidget, reason: 'the screen stays until the app is updated');
    });

    testWidgets('without a store link, Android opens Google Play for the package', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, api, _) = await setUp(tester, [
        forceUpdate(),
      ], device: const DeviceContext(platform: 'android', appVersion: '4.2.1', bundleId: 'com.example.app'));
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(launched, ['https://play.google.com/store/apps/details?id=com.example.app']);
      expect(api.called('GET', '/lookup'), isEmpty);
    });

    /// Runs [body] and returns what the SDK logged meanwhile.
    Future<List<String>> logsOf(Future<void> Function() body) async {
      final print = debugPrint;
      final logged = <String>[];
      debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
      try {
        await body();
      } finally {
        debugPrint = print;
      }
      return logged;
    }

    const android = DeviceContext(platform: 'android', appVersion: '4.2.1', bundleId: 'com.example.app');

    for (final link in [
      'https://apps.apple.com/app/id1',
      'https://play.google.com/store/apps/details?id=com.example.app',
      'HTTPS://apps.apple.com/gb/app/example/id1?mt=8',
      'https://testflight.apple.com/join/AbCdEf', // any https page the dashboard was given
      'https://appgallery.huawei.com/app/C100000000',
    ]) {
      testWidgets('an https:// store link is opened as it is: $link', (tester) async {
        final launched = fakeLauncher(tester);
        final (coordinator, api, _) = await setUp(tester, [forceUpdate(storeUrl: link)], device: android);
        final logged = await logsOf(() async {
          await tester.runAsync(coordinator.check);
          await settle(tester);
          await tester.tap(find.text('Go p1'));
          await settle(tester);
        });
        expect(launched, [Uri.parse(link).toString()]);
        expect(api.called('GET', '/lookup'), isEmpty);
        expect(logged.where((l) => l.contains('ignored the store link')), isEmpty);
      });
    }

    for (final link in [
      'intent://details?id=com.evil#Intent;scheme=market;package=com.android.vending;end',
      'intent://evil.example/x#Intent;scheme=https;end',
      'javascript:alert(1)',
      'http://apps.apple.com/app/id1',
      'http://play.google.com/store/apps/details?id=com.example.app',
      'market://details?id=com.evil',
      'itms-apps://apps.apple.com/app/id1',
      'file:///sdcard/Download/update.apk',
      'content://downloads/my_downloads/1',
      'data:text/html,hi',
      'tel:+15551234',
      'otherapp://open',
      'https:///app/id1',
      'apps.apple.com/app/id1',
    ]) {
      testWidgets('a store link that isn\'t https:// is never opened, and Google Play\'s page is instead: $link', (tester) async {
        final launched = fakeLauncher(tester);
        final (coordinator, _, _) = await setUp(tester, [forceUpdate(storeUrl: link)], device: android);
        final logged = await logsOf(() async {
          await tester.runAsync(coordinator.check);
          await settle(tester);
          expect(find.text('Title p1'), findsOneWidget, reason: 'the force update still shows');
          await tester.tap(find.text('Go p1'));
          await settle(tester);
        });
        expect(launched, ['https://play.google.com/store/apps/details?id=com.example.app']);
        expect(logged.where((l) => l.contains('ignored the store link $link')), isNotEmpty);
      });
    }

    testWidgets('on iOS, a refused store link is replaced by the App Store page Apple\'s lookup finds', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, api, _) = await setUp(
        tester,
        [forceUpdate(storeUrl: 'itms-services://?action=download-manifest&url=https://evil.example/app.plist')],
        routes: {
          'GET /lookup': {
            'results': [
              {'trackId': 123},
            ],
          },
        },
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(api.called('GET', '/lookup'), hasLength(1));
      expect(launched, ['https://apps.apple.com/app/id123']);
    });

    testWidgets('Apple\'s lookup can\'t hand back a page that isn\'t https:// either', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, _, _) = await setUp(
        tester,
        [forceUpdate()],
        routes: {
          'GET /lookup': {
            'results': [
              {'trackViewUrl': 'itms-apps://apps.apple.com/app/id123'},
            ],
          },
        },
      );
      expect(await tester.runAsync(coordinator.check), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(launched, isEmpty);
    });

    testWidgets('a refused store link with no store page to fall back on: the force update is skipped', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, _, _) = await setUp(tester, [
        forceUpdate(storeUrl: 'intent://evil.example/x#Intent;scheme=https;end'),
        prompt('p2', 'whats_new'),
      ], device: const DeviceContext(platform: 'android', appVersion: '4.2.1')); // no package name
      final shown = await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(shown!.id, 'p2');
      expect(find.text('Title p1'), findsNothing);
      expect(launched, isEmpty);
    });

    testWidgets('a recommended update\'s "Update now" refuses the same links', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, _, _) = await setUp(tester, [
        prompt('p1', 'recommended_update', action: 'open_store', storeUrl: 'market://details?id=com.evil'),
      ], device: android);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(launched, ['https://play.google.com/store/apps/details?id=com.example.app']);
      expect(find.text('Title p1'), findsNothing, reason: 'it closes once the store opens');
    });

    testWidgets('a recommended update with only a refused link opens nothing', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, _, _) = await setUp(tester, [
        prompt('p1', 'recommended_update', action: 'open_store', storeUrl: 'javascript:alert(1)'),
      ], device: const DeviceContext(platform: 'android', appVersion: '4.2.1'));
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(launched, isEmpty);
    });

    testWidgets('when Apple\'s lookup can\'t be reached, nothing shows and it\'s tried again', (tester) async {
      final (coordinator, api, _) = await setUp(tester, [forceUpdate()], routes: {'GET /lookup': http.Response('', 503)});
      expect(await tester.runAsync(coordinator.check), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);

      api.routes['GET /lookup'] = {
        'results': [
          {'trackId': 7},
        ],
      };
      final shown = await tester.runAsync(coordinator.retryIfIncomplete);
      await settle(tester);
      expect(shown?.id, 'p1');
      expect(find.text('Title p1'), findsOneWidget);
    });

    testWidgets('when the store won\'t open, the screen stays and says so', (tester) async {
      final launched = fakeLauncher(tester, result: false);
      final (coordinator, _, _) = await setUp(tester, [forceUpdate(storeUrl: 'https://apps.apple.com/app/id1')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await settle(tester);
      expect(launched, ['https://apps.apple.com/app/id1', 'https://apps.apple.com/app/id1'], reason: 'the store app, then the browser');
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Title p1'), findsOneWidget);
    });

    testWidgets('a double tap on its button opens the store once', (tester) async {
      final opened = Completer<void>();
      final launched = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        launched.add((call.arguments as Map)['url']);
        await opened.future;
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final (coordinator, api, _) = await setUp(tester, [forceUpdate(storeUrl: 'https://apps.apple.com/app/id1')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Go p1'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Go p1'));
      opened.complete();
      await settle(tester);
      expect(launched, ['https://apps.apple.com/app/id1']);
      expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown', 'clicked']);
      expect(find.text('Title p1'), findsOneWidget);

      await tester.tap(find.text('Go p1')); // and it works again once the first is done
      await settle(tester);
      expect(launched, hasLength(2));
    });

    testWidgets('"Contact support" opens the chat over it, and closing the chat comes back to it', (tester) async {
      final opened = <BuildContext>[];
      final (coordinator, api, key) = await setUp(
        tester,
        [forceUpdate(storeUrl: 'https://apps.apple.com/app/id1')],
        onContactTeam: (context) {
          opened.add(context);
          unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Chat')))));
        },
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);

      await tester.tap(find.text('Contact support'));
      await settle(tester);
      expect(opened, hasLength(1));
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Title p1'), findsNothing, reason: 'the chat is drawn over the force update');

      key.currentState!.pop(); // the chat's close button
      await settle(tester);
      expect(find.text('Chat'), findsNothing);
      expect(find.text('Title p1'), findsOneWidget, reason: 'back on the force update');
      await key.currentState!.maybePop(); // still can't be dismissed
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), [
        'shown',
      ], reason: 'not re-shown, and no click: it didn\'t open the store');
    });

    testWidgets('without a way to open the chat there\'s no "Contact support"', (tester) async {
      final (coordinator, _, _) = await setUp(tester, [forceUpdate(storeUrl: 'https://apps.apple.com/app/id1')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      expect(find.text('Contact support'), findsNothing);
    });

    testWidgets('it comes back when the app\'s own navigation takes it away', (tester) async {
      final (coordinator, api, key) = await setUp(tester, [forceUpdate(storeUrl: 'https://apps.apple.com/app/id1')]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);

      // A splash screen that moves on to the home once auth is checked.
      // The routes' futures complete only when they're popped, so nothing waits on them.
      unawaited(key.currentState!.pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => const Text('Home')), (_) => false));
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      expect(find.text('Home'), findsNothing);

      unawaited(key.currentState!.pushReplacement(MaterialPageRoute<void>(builder: (_) => const Text('Home'))));
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);

      key.currentState!.pop(); // skips PopScope
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);

      expect(api.called('POST', '/v1/prompts/p1/events').map((c) => (c.body! as Map)['type']), ['shown'], reason: 'shown once');
    });
  });

  testWidgets('with Agent44.configure, "Contact support" opens the chat over a force update', (tester) async {
    final api = FakeApi({
      'POST /v1/identify': null,
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations': {'conversations': <Object>[]},
      'GET /v1/prompts': {
        'prompts': [prompt('p1', 'force_update', style: 'modal', frequency: 'every_launch', dismissible: false, action: 'open_store')],
        'media_base': null,
        'media_prefix': null,
      },
      'POST /v1/prompts/p1/events': null,
    });
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('App')),
      ),
    );
    await tester.runAsync(() async {
      await Agent44.configure(
        publicKey: testKey,
        storage: MemoryStorage(),
        httpClient: api.client,
        navigatorKey: key,
        showInAppMessages: false,
        device: testDevice,
      );
      await Agent44.checkInAppMessages();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Title p1'), findsOneWidget);

    await tester.tap(find.text('Contact support'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // The chat itself, as the README says, not the messenger's home (M2).
    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(find.byType(MessengerScreen), findsNothing);

    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(MessengerScreen), findsNothing);
    expect(find.text('Title p1'), findsOneWidget, reason: 'closing the messenger comes back to the force update');
  });

  testWidgets('a launch check that failed runs again when the app resumes; a finished one doesn\'t', (tester) async {
    var offline = true;
    final api = FakeApi({
      'POST /v1/identify': null,
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations': {'conversations': <Object>[]},
      'GET /v1/prompts': (Call _) => offline
          ? http.Response('{"error":"Offline"}', 400)
          : {
              'prompts': [prompt('p1', 'announcement', style: 'modal', frequency: 'every_launch')],
              'media_base': null,
              'media_prefix': null,
            },
      'POST /v1/prompts/p1/events': null,
    });
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('App')),
      ),
    );
    await tester.runAsync(() async {
      await Agent44.configure(
        publicKey: testKey,
        storage: MemoryStorage(),
        httpClient: api.client,
        navigatorKey: key,
        showInAppMessages: false,
        device: testDevice,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    int checks() => api.called('GET', '/v1/prompts').length;
    Future<void> resume() async {
      await tester.runAsync(() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    }

    expect(await tester.runAsync(Agent44.checkInAppMessages), isNull);
    expect(checks(), 1);
    await tester.runAsync(Agent44.checkInAppMessages);
    expect(checks(), 2, reason: 'checking again without force retries a failed check');
    await resume();
    expect(checks(), 3);

    offline = false;
    await resume();
    expect(checks(), 4);
    expect(find.text('Title p1'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    await resume();
    await tester.runAsync(Agent44.checkInAppMessages);
    expect(checks(), 4, reason: 'a finished check isn\'t repeated, so an every-launch message shows once per launch');
    expect(find.text('Title p1'), findsNothing);
  });
}
