import 'package:agent44/agent44.dart';
import 'package:agent44/src/engagement/in_app_message_coordinator.dart';
import 'package:agent44/src/ui/engagement/in_app_message_views.dart' show storeReviewLink;
import 'package:agent44/src/ui/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

Map<String, Object?> prompt(
  String id,
  String kind, {
  String style = 'sheet',
  String action = 'dismiss',
  String? url,
  String? trigger,
  Map<String, Object?>? survey,
  String label = 'Send',
}) => {
  'id': id,
  'kind': kind,
  'style': style,
  'title': 'Title $id',
  'body': 'Body $id',
  'image_url': null,
  'primary': {'label': label, 'action': action, 'url': url},
  'secondary': {'label': 'Later'},
  'dismissible': true,
  'frequency': 'once',
  'latest_version': null,
  'store_url': 'https://apps.apple.com/app/id1',
  'sender': null,
  'entry': null,
  'trigger': trigger == null ? null : {'event': trigger},
  'survey': survey,
};

void main() {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');

  List<Object?> fakeLauncher(WidgetTester tester) {
    final launched = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
      launched.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
    return launched;
  }

  Future<(InAppMessageCoordinator, FakeApi)> setUp(
    WidgetTester tester,
    List<Object> prompts, {
    Map<String, Object?> routes = const {},
    Set<String> deepLinkSchemes = const {},
    Future<bool> Function()? requestPushPermission,
  }) async {
    final api = FakeApi({
      'GET /v1/prompts': {'prompts': prompts, 'media_base': null, 'media_prefix': null},
      'POST /v1/prompts/p1/events': null,
      'POST /v1/prompts/p2/events': null,
      'POST /v1/prompts/p1/response': null,
      ...routes,
    });
    final client = (await tester.runAsync(api.createClient))!;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('App')),
      ),
    );
    final scope = Agent44Scope(
      client: client,
      deepLinkSchemes: deepLinkSchemes,
      requestPushPermission: requestPushPermission,
      child: const SizedBox.shrink(),
    );
    return (InAppMessageCoordinator(client: client, scope: () => scope, navigator: () => key.currentState), api);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  List<Object?> events(FakeApi api, [String id = 'p1']) => [
    for (final c in api.called('POST', '/v1/prompts/$id/events')) (c.body! as Map)['type'],
  ];

  group('what the server is told', () {
    test('capabilities go as a sorted list, and push=granted only once it is', () async {
      final api = FakeApi({
        'GET /v1/prompts': {'prompts': <Object>[]},
      });
      final client = await api.createClient();
      await client.engagement.inAppMessages();
      expect(api.calls.last.query.containsKey('caps'), isFalse, reason: 'a headless client declares nothing by itself');
      expect(api.calls.last.query.containsKey('push'), isFalse);

      client.engagement.capabilities = {'triggers', 'survey', 'deep_link'};
      client.engagement.pushGranted = () => true;
      await client.engagement.inAppMessages();
      expect(api.calls.last.query, containsPair('caps', 'deep_link,survey,triggers'));
      expect(api.calls.last.query, containsPair('push', 'granted'));
    });

    test('a survey answer carries what was given and the app version', () async {
      final api = FakeApi({'POST /v1/prompts/p1/response': null});
      final client = await api.createClient();
      await client.engagement.respondToSurvey('p1', score: 9, comment: '  Love it ');
      expect(api.calls.single.body, {'score': 9, 'comment': 'Love it', 'app_version': '4.2.1'});
      await client.engagement.respondToSurvey('p1', choice: 0);
      expect(api.calls.last.body, {'choice': 0, 'app_version': '4.2.1'});
      expect(() => client.engagement.respondToSurvey('p1', comment: '  '), throwsArgumentError);
      expect(api.calls, hasLength(2), reason: 'nothing is sent without an answer');
    });

    test('a device registers with its offset from UTC', () async {
      final api = FakeApi({'POST /v1/push/devices': null});
      final client = await api.createClient();
      await client.devices.register('fcm-token_0123456789abcdef');
      expect(api.calls.single.body, containsPair('utc_offset_minutes', DateTime.now().timeZoneOffset.inMinutes));
    });
  });

  group('parsing', () {
    test('a survey, its trigger and the new button actions are read', () {
      final message = InAppMessage.fromJson(
        prompt(
          'p1',
          'survey',
          trigger: 'Order_Placed',
          survey: {'kind': 'rating', 'options': <Object>[], 'comment': true, 'store_threshold': 4},
        ),
        MediaResolver.none,
      )!;
      expect(message.kind, InAppMessageKind.survey);
      expect(message.triggerEvent, 'Order_Placed');
      expect(message.survey!.kind, InAppSurveyKind.rating);
      expect(message.survey!.comment, isTrue);
      expect(message.survey!.storeThreshold, 4);
      expect(message.survey!.scoreRange, (1, 5));

      expect(
        InAppMessage.fromJson(prompt('p1', 'announcement', action: 'deep_link', url: 'myapp://sale'), MediaResolver.none)!.primary.action,
        InAppMessageAction.deepLink,
      );
      expect(
        InAppMessage.fromJson(prompt('p1', 'announcement', action: 'request_push'), MediaResolver.none)!.primary.action,
        InAppMessageAction.requestPush,
      );
      expect(
        InAppMessage.fromJson(prompt('p1', 'announcement', action: 'open_chat'), MediaResolver.none)!.primary.action,
        InAppMessageAction.openChat,
      );
    });

    test('a survey this version can\'t ask is skipped, never a crash', () {
      expect(InAppMessage.fromJson(prompt('p1', 'survey'), MediaResolver.none), isNull);
      expect(InAppMessage.fromJson(prompt('p1', 'survey', survey: {'kind': 'matrix'}), MediaResolver.none), isNull);
      expect(InAppMessage.fromJson(prompt('p1', 'survey', survey: {'kind': 'choice', 'options': <Object>[]}), MediaResolver.none), isNull);
      // A threshold only means something for stars.
      expect(
        InAppMessage.fromJson(
          prompt('p1', 'survey', survey: {'kind': 'nps', 'store_threshold': 5}),
          MediaResolver.none,
        )!.survey!.storeThreshold,
        isNull,
      );
    });

    test('the App Store page opens on its review form; other stores as they are', () {
      expect(storeReviewLink(Uri.parse('https://apps.apple.com/app/id1')).toString(), 'https://apps.apple.com/app/id1?action=write-review');
      expect(
        storeReviewLink(Uri.parse('https://play.google.com/store/apps/details?id=com.example')).toString(),
        'https://play.google.com/store/apps/details?id=com.example',
      );
    });
  });

  group('event triggers', () {
    testWidgets('a triggered message waits for its event, whatever the case, and shows once', (tester) async {
      final (coordinator, api) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal', trigger: 'Order_Placed', label: 'OK')]);
      expect(await tester.runAsync(coordinator.check), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing, reason: 'not at launch');
      expect(events(api), isEmpty);

      expect(await tester.runAsync(() => coordinator.onEvent('something_else')), isNull);
      final shown = await tester.runAsync(() => coordinator.onEvent(' order_placed '));
      await settle(tester);
      expect(shown!.id, 'p1');
      expect(find.text('Title p1'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(events(api), ['shown', 'dismissed']);

      expect(await tester.runAsync(() => coordinator.onEvent('order_placed')), isNull, reason: 'once per launch');
      expect(api.called('GET', '/v1/prompts'), hasLength(1), reason: 'an event asks the server nothing');
    });

    testWidgets('an event while a launch message is up shows its message once that one closes', (tester) async {
      final (coordinator, _) = await setUp(tester, [
        prompt('p1', 'announcement', style: 'modal', trigger: 'paid'),
        prompt('p2', 'announcement', style: 'modal'),
      ]);
      final shown = await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(shown!.id, 'p2');
      // While it's up, the event's message doesn't cover it...
      expect(await tester.runAsync(() => coordinator.onEvent('paid')), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);
      // ...and shows once it closes.
      await tester.tap(find.text('Later'));
      await settle(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
    });

    testWidgets('an event tracked before the launch check lands shows its message when it does', (tester) async {
      final (coordinator, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal', trigger: 'paid')]);
      // Nothing has been fetched yet: the event waits for the check.
      expect(await tester.runAsync(() => coordinator.onEvent('Paid')), isNull);
      final shown = await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(shown!.id, 'p1');
      expect(find.text('Title p1'), findsOneWidget);
    });

    testWidgets('an event that waited longer than a minute is forgotten', (tester) async {
      final (coordinator, _) = await setUp(tester, [prompt('p1', 'announcement', style: 'modal', trigger: 'paid')]);
      var clock = DateTime(2026, 11, 30, 9);
      coordinator.now = () => clock;
      expect(await tester.runAsync(() => coordinator.onEvent('paid')), isNull);
      clock = clock.add(InAppMessageCoordinator.pendingEventAge + const Duration(seconds: 1));
      expect(await tester.runAsync(coordinator.check), isNull);
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);
    });
  });

  group('buttons', () {
    testWidgets('a deep link opens only with one of the app\'s own schemes', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, api) = await setUp(
        tester,
        [prompt('p1', 'announcement', style: 'modal', action: 'deep_link', url: 'myapp://sale/42', label: 'See the sale')],
        deepLinkSchemes: {'myapp'},
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('See the sale'));
      await settle(tester);
      expect(launched, ['myapp://sale/42']);
      expect(events(api), ['shown', 'clicked']);
      expect(find.text('Title p1'), findsNothing);
    });

    testWidgets('a deep link with a scheme the app didn\'t name opens nothing', (tester) async {
      final launched = fakeLauncher(tester);
      final (coordinator, _) = await setUp(
        tester,
        [prompt('p1', 'announcement', style: 'modal', action: 'deep_link', url: 'otherapp://x', label: 'Open')],
        deepLinkSchemes: {'myapp'},
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Open'));
      await settle(tester);
      expect(launched, isEmpty);
    });

    testWidgets('"Turn on notifications" asks through the app\'s callback', (tester) async {
      var asked = 0;
      final (coordinator, api) = await setUp(
        tester,
        [prompt('p1', 'announcement', style: 'modal', action: 'request_push', label: 'Turn on notifications')],
        requestPushPermission: () async {
          asked++;
          return true;
        },
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Turn on notifications'));
      await settle(tester);
      expect(asked, 1);
      expect(events(api), ['shown', 'clicked']);
      expect(find.text('Title p1'), findsNothing);
    });
  });

  group('surveys', () {
    testWidgets('an NPS answer is sent with its comment, and isn\'t tracked as a click twice', (tester) async {
      final (coordinator, api) = await setUp(tester, [
        prompt('p1', 'survey', survey: {'kind': 'nps', 'options': <Object>[], 'comment': true, 'store_threshold': null}),
      ]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);

      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(api.called('POST', '/v1/prompts/p1/response'), isEmpty, reason: 'nothing to send yet');

      await tester.tap(find.text('9'));
      await tester.enterText(find.byType(TextField), 'Fast replies');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(api.called('POST', '/v1/prompts/p1/response').single.body, {'score': 9, 'comment': 'Fast replies', 'app_version': '4.2.1'});
      expect(events(api), ['shown'], reason: 'the server records the click with the answer');
      expect(find.text('Title p1'), findsNothing);
    });

    testWidgets('a choice sends the option\'s index', (tester) async {
      final (coordinator, api) = await setUp(tester, [
        prompt(
          'p1',
          'survey',
          survey: {
            'kind': 'choice',
            'options': ['Price', 'Speed'],
            'comment': false,
            'store_threshold': null,
          },
        ),
      ]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Speed'));
      await tester.pump();
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(api.called('POST', '/v1/prompts/p1/response').single.body, {'choice': 1, 'app_version': '4.2.1'});
    });

    testWidgets('a high rating is offered the store\'s review page; a low one isn\'t', (tester) async {
      final launched = fakeLauncher(tester);
      final survey = {'kind': 'rating', 'options': <Object>[], 'comment': false, 'store_threshold': 4};
      final (coordinator, api) = await setUp(tester, [prompt('p1', 'survey', survey: survey)]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.byTooltip(const Agent44Strings().ratingStarLabel(5)));
      await tester.pump();
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(api.called('POST', '/v1/prompts/p1/response').single.body, containsPair('score', 5));
      expect(find.text(const Agent44Strings().surveyStoreTitle), findsOneWidget);
      await tester.tap(find.text(const Agent44Strings().surveyRateOnStore));
      await settle(tester);
      expect(launched, ['https://apps.apple.com/app/id1?action=write-review']);
      expect(find.text(const Agent44Strings().surveyStoreTitle), findsNothing);

      final (low, lowApi) = await setUp(tester, [prompt('p1', 'survey', survey: survey)]);
      await tester.runAsync(low.check);
      await settle(tester);
      await tester.tap(find.byTooltip(const Agent44Strings().ratingStarLabel(2)));
      await tester.pump();
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(lowApi.called('POST', '/v1/prompts/p1/response').single.body, containsPair('score', 2));
      expect(find.text(const Agent44Strings().surveyStoreTitle), findsNothing);
      expect(launched, hasLength(1));
    });

    testWidgets('an answer that fails stays on the card to try again', (tester) async {
      var fail = true;
      final (coordinator, api) = await setUp(
        tester,
        [
          prompt('p1', 'survey', survey: {'kind': 'text', 'options': <Object>[], 'comment': false, 'store_threshold': null}),
        ],
        routes: {'POST /v1/prompts/p1/response': (Call _) => fail ? http.Response('{"error":"Try again"}', 500) : null},
      );
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'More themes please');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(find.text('Title p1'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Send'));
      await settle(tester);
      expect(find.text('Title p1'), findsNothing);
      expect(api.called('POST', '/v1/prompts/p1/response'), hasLength(2));
    });

    testWidgets('"Later" dismisses it without an answer', (tester) async {
      final (coordinator, api) = await setUp(tester, [
        prompt('p1', 'survey', survey: {'kind': 'nps', 'options': <Object>[], 'comment': false, 'store_threshold': null}),
      ]);
      await tester.runAsync(coordinator.check);
      await settle(tester);
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(events(api), ['shown', 'dismissed']);
      expect(api.called('POST', '/v1/prompts/p1/response'), isEmpty);
    });
  });
}
