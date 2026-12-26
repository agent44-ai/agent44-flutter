import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 50));
}

const _t0 = '2026-11-19T10:00:00.000000+00:00';

void main() {
  test('a conversation reads ask_email, false from a server that does not say', () {
    expect(Conversation.fromJson(conversationJson())!.askEmail, isFalse);
    expect(Conversation.fromJson({...conversationJson(), 'ask_email': true})!.askEmail, isTrue);
    expect(Conversation.fromJson({...conversationJson(), 'ask_email': 'yes'})!.askEmail, isFalse);
  });

  test('a field keeps format email only', () {
    final email = MessageContent.fromJson({'type': 'field', 'id': 'email', 'text': 'Your email?', 'format': 'email'}) as FieldContent;
    expect(email.isEmail, isTrue);
    expect(email.toJson()['format'], 'email');
    expect(email.answered('sam@example.com').isEmail, isTrue, reason: 'answering keeps the format');
    final other = MessageContent.fromJson({'type': 'field', 'id': 'x', 'text': 'Order?', 'format': 'phone'}) as FieldContent;
    expect(other.isEmail, isFalse);
    expect(other.toJson().containsKey('format'), isFalse);
  });

  testWidgets('the card saves an address and then says where replies go', (tester) async {
    Object? sent;
    final api = FakeApi({
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': {...conversationJson(), 'ask_email': sent == null},
        'messages': call.query['since'] != null ? <Object>[] : [messageJson('m1', 'user', 'Is anyone there?', at: _t0)],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/email': (Call call) {
        sent = call.body;
        return {'email': 'sam@example.com', 'confirmed': false};
      },
    });
    final client = (await tester.runAsync(api.createClient))!;
    await tester.pumpWidget(harness(client, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);

    expect(find.text('Get the reply by email'), findsOneWidget);
    final field = find.descendant(of: find.byKey(const ValueKey('email-c1')), matching: find.byType(TextField));
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.emailAddress);

    await tester.enterText(field, 'not an address');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text("That doesn't look like an email address."), findsOneWidget);
    expect(sent, isNull, reason: 'nothing is sent for an address that is not one');

    await tester.enterText(field, ' sam@example.com ');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent, {'email': 'sam@example.com'});
    expect(find.text("We'll email replies to sam@example.com. Check your inbox to confirm it's yours."), findsOneWidget);
    expect(find.text('Get the reply by email'), findsNothing);
  });

  testWidgets('No thanks hides the card in that conversation', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations/c2': (Call call) => {
        'conversation': {...conversationJson(id: 'c2'), 'ask_email': true},
        'messages': call.query['since'] != null ? <Object>[] : [messageJson('m1', 'user', 'Hello', at: _t0)],
      },
      'POST /v1/conversations/c2/read': null,
    });
    final client = (await tester.runAsync(api.createClient))!;
    await tester.pumpWidget(harness(client, const ConversationScreen(conversationId: 'c2', pollInterval: Duration(hours: 1))));
    await settle(tester);
    await tester.tap(find.byTooltip('No thanks'));
    await tester.pump();
    expect(find.text('Get the reply by email'), findsNothing);
  });

  testWidgets('a workflow Email question draws an email keyboard', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations/c3': (Call call) => {
        'conversation': conversationJson(id: 'c3'),
        'messages': call.query['since'] != null
            ? <Object>[]
            : [
                messageJson(
                  'm1',
                  'agent',
                  "What's your email?",
                  at: _t0,
                  content: {
                    'type': 'field',
                    'id': 'email',
                    'text': "What's your email?",
                    'explain': '',
                    'required': true,
                    'format': 'email',
                  },
                ),
              ],
      },
      'POST /v1/conversations/c3/read': null,
    });
    final client = (await tester.runAsync(api.createClient))!;
    await tester.pumpWidget(harness(client, const ConversationScreen(conversationId: 'c3', pollInterval: Duration(hours: 1))));
    await settle(tester);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).where((f) => f.keyboardType == TextInputType.emailAddress);
    expect(fields, hasLength(1));
    expect(fields.single.autofillHints, [AutofillHints.email]);
    expect(fields.single.decoration?.hintText, 'you@example.com');
  });
}
