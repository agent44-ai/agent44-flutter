import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/horizon.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

/// Lets the fake API answer, then draws. Never pumpAndSettle here: the typing dots don't settle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 50));
}

const _t0 = '2026-11-19T10:00:00.000000+00:00';
const _typing = {'author': 'agent', 'name': 'Ava'};

void main() {
  test('a conversation reads who is typing', () {
    Conversation read(Object? typing) => Conversation.fromJson({...conversationJson(), 'typing': ?typing})!;
    expect(read(null).typing, isNull, reason: 'an older server doesn\'t say');
    final agent = read(_typing).typing!;
    expect(agent.name, 'Ava');
    expect(agent.isAgent, isTrue);
    final person = read({'author': 'teammate', 'name': 'Priya'}).typing!;
    expect(person.isAgent, isFalse);
    // An author this SDK doesn't know is shown by name, as a person.
    expect(read({'author': 'someone-new', 'name': 'Sam'}).typing!.isAgent, isFalse);
    for (final nobody in [
      <String, Object?>{},
      {'author': 'agent'},
      {'author': 'agent', 'name': '  '},
      'yes',
      7,
    ]) {
      expect(read(nobody).typing, isNull, reason: '$nobody');
    }
  });

  testWidgets('while the AI agent is answering, its name, the AI label and the dots show under the thread', (tester) async {
    var answered = false;
    final api = FakeApi({
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': {...conversationJson(), 'typing': answered ? null : _typing},
        'messages': call.query['since'] != null
            ? (answered
                  ? [messageJson('m2', 'agent', 'Open Settings, then Restore purchases.', at: '2026-11-19T10:00:05.000000+00:00')]
                  : <Object>[])
            : [messageJson('m1', 'user', 'How do I restore my purchase?', at: _t0)],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = (await tester.runAsync(api.createClient))!;
    await tester.pumpWidget(harness(client, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);

    expect(find.byType(TypingBubble), findsOneWidget);
    final typing = find.byType(TypingBubble);
    expect(find.descendant(of: typing, matching: find.text('Ava')), findsOneWidget);
    expect(
      find.descendant(of: typing, matching: find.text('AI')),
      findsOneWidget,
      reason: 'people are always told it is an AI',
    );
    expect(find.bySemanticsLabel('Ava (AI) is typing…'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('first-reply')),
      findsNothing,
      reason: 'no "we will get back to you" while an answer is being written',
    );
    // Under the user's message.
    expect(tester.getTopLeft(typing).dy, greaterThan(tester.getTopLeft(find.text('How do I restore my purchase?')).dy));
    // The AI agent's eyes scan (horizon.dart) instead of the dots.
    final eyes = find.descendant(of: typing, matching: find.byType(HorizonAvatar));
    expect(eyes, findsNWidgets(2), reason: 'its face by the name, and its scanning eyes in the bubble');
    expect(tester.widget<HorizonAvatar>(eyes.last).expression, HorizonExpression.scan);

    // The answer arrives: the indicator goes.
    answered = true;
    client.notifyConversationActivity('c1');
    await settle(tester);
    expect(find.byType(TypingBubble), findsNothing);
    expect(find.text('Open Settings, then Restore purchases.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the dots stand still when the device asks for less motion', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': {...conversationJson(), 'typing': _typing},
        'messages': [messageJson('m1', 'user', 'Hello', at: _t0)],
      },
    });
    final client = (await tester.runAsync(api.createClient))!;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: harness(client, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))),
      ),
    );
    await settle(tester);
    final typing = find.byType(TypingBubble);
    expect(typing, findsOneWidget);
    final before = tester.widgetList<Opacity>(find.descendant(of: typing, matching: find.byType(Opacity))).map((o) => o.opacity).toList();
    await tester.pump(const Duration(milliseconds: 300));
    final after = tester.widgetList<Opacity>(find.descendant(of: typing, matching: find.byType(Opacity))).map((o) => o.opacity).toList();
    expect(after, before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('after a send the chat checks again a second later, so typing shows right after the message', (tester) async {
    var sent = false;
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': {...conversationJson(), 'typing': sent ? _typing : null},
        'messages': <Object>[],
      },
      'POST /v1/conversations/c1/messages': (Call call) {
        sent = true;
        return {
          'message': {...messageJson('m1', 'user', 'Hello', at: _t0), 'client_id': (call.body! as Map)['client_id']},
        };
      },
    });
    final client = (await tester.runAsync(api.createClient))!;
    // The default pace: a check every 4 seconds when agent44 doesn't say.
    await tester.pumpWidget(harness(client, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    final checksBefore = api.called('GET', '/v1/conversations/c1').length;
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await settle(tester);
    expect(find.byType(TypingBubble), findsNothing);
    expect(api.called('GET', '/v1/conversations/c1'), hasLength(checksBefore), reason: 'not yet');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(api.called('GET', '/v1/conversations/c1'), hasLength(checksBefore + 1));
    expect(find.byType(TypingBubble), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
