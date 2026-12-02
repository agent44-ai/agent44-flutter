import 'package:agent44/agent44.dart';
import 'package:agent44/src/engagement/in_app_message_coordinator.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

// An event tracked early in a session must still show its message (found in the Lingoroo
// app: a survey triggered by `checkout_done` was lost in both of these cases).

Map<String, Object?> prompt(String id, String kind, {String style = 'sheet', String? trigger, Map<String, Object?>? survey}) => {
  'id': id,
  'kind': kind,
  'style': style,
  'title': 'Title $id',
  'body': 'Body $id',
  'image_url': null,
  'primary': {'label': 'Send', 'action': 'dismiss', 'url': null},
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

final survey = prompt(
  'p1',
  'survey',
  trigger: 'checkout_done',
  survey: {'kind': 'rating', 'options': <Object>[], 'comment': false, 'store_threshold': null},
);
final launch = prompt('p2', 'announcement', style: 'modal');

void main() {
  Future<(InAppMessageCoordinator, FakeApi)> setUp(WidgetTester tester, Object? promptsRoute) async {
    final api = FakeApi({
      'GET /v1/prompts': promptsRoute,
      'POST /v1/prompts/p1/events': null,
      'POST /v1/prompts/p2/events': null,
      'POST /v1/prompts/p1/response': null,
    });
    final client = (await tester.runAsync(api.createClient))!;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('App')),
      ),
    );
    final scope = Agent44Scope(client: client, child: const SizedBox.shrink());
    return (InAppMessageCoordinator(client: client, scope: () => scope, navigator: () => key.currentState), api);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  // The delayed answer is made inside the handler: a Completer from the test body lives in
  // the fake-async zone and never resolves inside runAsync.
  Object? slow(Call c) => Future<Object?>.delayed(
    const Duration(milliseconds: 300),
    () => {
      'prompts': [survey],
      'media_base': null,
      'media_prefix': null,
    },
  );

  testWidgets('an event during the launch fetch shows its message when the fetch lands', (tester) async {
    final (coordinator, api) = await setUp(tester, slow);
    await tester.runAsync(() async {
      final checking = coordinator.check();
      for (var i = 0; i < 100 && api.called('GET', '/v1/prompts').isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await coordinator.onEvent('checkout_done'); // fetch in flight
      await checking;
    });
    await settle(tester);
    expect(find.text('Title p1'), findsOneWidget);
  });

  testWidgets('an event while a launch message is up shows its message after it closes', (tester) async {
    final (coordinator, _) = await setUp(tester, {
      'prompts': [survey, launch],
      'media_base': null,
      'media_prefix': null,
    });
    expect((await tester.runAsync(coordinator.check))!.id, 'p2');
    await settle(tester);
    await tester.runAsync(() => coordinator.onEvent('checkout_done'));
    await settle(tester);
    expect(find.text('Title p1'), findsNothing, reason: "it doesn't cover the launch message");
    await tester.tap(find.text('Later'));
    await settle(tester);
    expect(find.text('Title p2'), findsNothing);
    expect(find.text('Title p1'), findsOneWidget);
  });

  testWidgets('an event after the launch message closes shows its message', (tester) async {
    final (coordinator, _) = await setUp(tester, {
      'prompts': [survey, launch],
      'media_base': null,
      'media_prefix': null,
    });
    await tester.runAsync(coordinator.check);
    await settle(tester);
    await tester.tap(find.text('Later'));
    await settle(tester);
    await tester.runAsync(() => coordinator.onEvent('checkout_done'));
    await settle(tester);
    expect(find.text('Title p1'), findsOneWidget);
  });
}
