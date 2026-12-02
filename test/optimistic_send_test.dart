import 'dart:async';
import 'dart:convert';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

/// Lets the fake API answer, then draws.
Future<void> settle(WidgetTester tester) async {
  // A queued message is posted once the one before it is answered: a few turns each.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> write(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Send'));
  await tester.pump();
}

String draft(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

/// The texts of the user's and team's bubbles, top to bottom.
List<String> bubbles(WidgetTester tester) {
  final found = find.byType(MessageBubble).evaluate().map((e) => e.widget as MessageBubble).toList()
    ..sort((a, b) => tester.getTopLeft(find.byWidget(a)).dy.compareTo(tester.getTopLeft(find.byWidget(b)).dy));
  return [for (final b in found) b.entry.body];
}

const _t0 = '2026-11-19T10:00:00.000000+00:00';
const _t1 = '2026-11-19T10:01:00.000000+00:00';
const _t2 = '2026-11-19T10:02:00.000000+00:00';

void main() {
  /// The message a POST stores: the body and client id it was sent with.
  Map<String, Object?> storedAs(Call call, String id, {String at = _t2}) => {
    ...messageJson(id, 'user', (call.body! as Map)['body'] as String, at: at),
    'client_id': (call.body! as Map)['client_id'],
  };

  Future<Agent44Client> open(WidgetTester tester, FakeApi api, {String? conversationId = 'c1', MemoryStorage? storage}) async {
    final client = (await tester.runAsync(
      () => Agent44Client.create(publicKey: testKey, storage: storage ?? MemoryStorage(), device: testDevice, httpClient: api.client),
    ))!;
    await tester.pumpWidget(harness(client, ConversationScreen(conversationId: conversationId, pollInterval: const Duration(hours: 1))));
    await settle(tester);
    return client;
  }

  testWidgets('a message is in the thread the moment Send is pressed, then says Sent', (tester) async {
    final answer = Completer<void>();
    var stored = 0;
    final api = FakeApi({
      'GET /v1/conversations/c1': {'conversation': conversationJson(), 'messages': <Object>[]},
      'POST /v1/conversations/c1/messages': (Call call) {
        final n = ++stored;
        return answer.future.then((_) => {'message': storedAs(call, 'm$n', at: '2026-11-19T10:0$n:00.000000+00:00')});
      },
    });
    await open(tester, api);
    await write(tester, 'Hello');
    expect(bubbles(tester), ['Hello']);
    expect(draft(tester), isEmpty, reason: 'the box is free for the next message');
    expect(find.text('Sending…'), findsOneWidget);
    expect(find.textContaining('Sent ·'), findsNothing);

    // A second one while the first is on its way: shown too, sent after it.
    await write(tester, 'Are you there?');
    await settle(tester);
    expect(bubbles(tester), ['Hello', 'Are you there?']);
    expect(find.text('Sending…'), findsOneWidget, reason: 'said once, under the last');
    expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1));

    answer.complete();
    await settle(tester);
    await settle(tester);
    expect(api.called('POST', '/v1/conversations/c1/messages').map((c) => (c.body! as Map)['body']), ['Hello', 'Are you there?']);
    expect(find.text('Sending…'), findsNothing);
    expect(find.textContaining('Sent ·'), findsOneWidget);
    expect(bubbles(tester), ['Hello', 'Are you there?']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('offline: tried again by itself, then Not sent with Try again, and nothing is sent twice', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': {...messengerJson, 'idempotent_sends': true},
      'GET /v1/conversations/c1': {'conversation': conversationJson(), 'messages': <Object>[]},
      'POST /v1/conversations/c1/messages': (Call call) => {'message': storedAs(call, 'm1')},
    });
    final client = await open(tester, api);
    api.offline = true;
    await write(tester, 'Hello');
    // Two automatic retries, a second and then three seconds later.
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.text('Sending…'), findsOneWidget, reason: 'still trying');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    final attempts = api.called('POST', '/v1/conversations/c1/messages').toList();
    expect(attempts, hasLength(3));
    expect({for (final a in attempts) (a.body! as Map)['client_id']}, hasLength(1), reason: 'every attempt is the same message');
    expect(find.text('Not sent. Check your connection.'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
    expect(client.outbox.items('c1').single.isFailed, isTrue);

    api.offline = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Not sent. Check your connection.'), findsNothing);
    expect(find.textContaining('Sent ·'), findsOneWidget);
    expect(bubbles(tester), ['Hello']);
    expect(client.outbox.items('c1'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Delete removes a message that couldn\'t be sent', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {'conversation': conversationJson(), 'messages': <Object>[]},
      'POST /v1/conversations/c1/messages': http.Response('{"error":"An attachment wasn\'t found. Upload it again."}', 400),
    });
    final client = await open(tester, api);
    await write(tester, 'Hello');
    await settle(tester);
    expect(find.text('An attachment wasn\'t found. Upload it again.'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Hello'), findsNothing);
    expect(client.outbox.items('c1'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reply stored just before the send isn\'t skipped by the next check', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': call.query['since'] == null
            ? [messageJson('m1', 'user', 'First', at: _t0)]
            // What's newer than the last check: the reply, then the message sent after it.
            : [
                messageJson('m2', 'teammate', 'On it', at: _t1),
                {...messageJson('m3', 'user', 'Thanks', at: _t2), 'client_id': 'not-the-one-sent'},
              ],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => {'message': storedAs(call, 'm3')},
    });
    final client = await open(tester, api);
    await write(tester, 'Thanks');
    await settle(tester);
    expect(bubbles(tester), ['First', 'Thanks']);
    // The next check asks for news since the last check's newest message, not since the one just sent.
    client.notifyConversationActivity('c1');
    await settle(tester);
    await settle(tester);
    expect(api.called('GET', '/v1/conversations/c1').last.query['since'], _t0);
    expect(bubbles(tester), ['First', 'On it', 'Thanks'], reason: 'the reply is there, in order, and the sent message once');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a check that returns the message before the send\'s answer shows it once', (tester) async {
    final answer = Completer<void>();
    String? clientId;
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': clientId == null
            ? <Object>[]
            : [
                {...messageJson('m1', 'user', 'Hello', at: _t2), 'client_id': clientId},
              ],
      },
      'POST /v1/conversations/c1/messages': (Call call) {
        clientId = (call.body! as Map)['client_id'] as String;
        return answer.future.then((_) => {'message': storedAs(call, 'm1')});
      },
    });
    final client = await open(tester, api);
    await write(tester, 'Hello');
    await settle(tester);
    client.notifyConversationActivity('c1');
    await settle(tester);
    await settle(tester);
    expect(bubbles(tester), ['Hello']);
    expect(find.text('Sending…'), findsNothing, reason: 'the server has it');
    expect(client.outbox.items('c1'), isEmpty);
    answer.complete();
    await settle(tester);
    expect(bubbles(tester), ['Hello']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new chat shows the first message at once and becomes the conversation it opens', (tester) async {
    final answer = Completer<void>();
    final api = FakeApi({
      'POST /v1/conversations': (Call call) => answer.future.then(
        (_) => {
          'conversation': conversationJson(id: 'c7'),
          'messages': [storedAs(call, 'm1')],
        },
      ),
      'POST /v1/conversations/c7/messages': (Call call) => {'message': storedAs(call, 'm2', at: '2026-11-19T10:03:00.000000+00:00')},
      'GET /v1/conversations/c7': {'conversation': conversationJson(id: 'c7'), 'messages': <Object>[]},
    });
    final events = <Agent44Event>[];
    final client = await open(tester, api, conversationId: null);
    final sub = client.events.listen(events.add);
    await write(tester, 'My purchase failed');
    expect(bubbles(tester), ['My purchase failed']);
    expect(find.text('Sending…'), findsOneWidget);
    await write(tester, 'It was the yearly plan');
    answer.complete();
    await settle(tester);
    await settle(tester);
    expect(api.called('POST', '/v1/conversations'), hasLength(1));
    expect(api.called('POST', '/v1/conversations/c7/messages').single.body, containsPair('body', 'It was the yearly plan'));
    expect(bubbles(tester), ['My purchase failed', 'It was the yearly plan']);
    expect(ConversationScreen.isOpen('c7'), isTrue);
    expect(events.whereType<MessageSent>().map((e) => (e.conversationId, e.message.body)), [
      ('c7', 'My purchase failed'),
      ('c7', 'It was the yearly plan'),
    ]);
    await tester.runAsync(sub.cancel);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a message left unsent by the last run is still in its chat, and goes out when it opens', (tester) async {
    final storage = MemoryStorage({
      MessageOutbox.storageKey: jsonEncode({
        'v': 1,
        'threads': {
          'c1': [
            {'client_id': '3f9c0a7e-5b1d-4c2a-9e8f-1a2b3c4d5e6f', 'body': 'Written on the train', 'created_at': '2026-11-19T09:59:00.000Z'},
          ],
        },
      }),
    });
    final answer = Completer<void>();
    final api = FakeApi({
      'GET /v1/messenger': {...messengerJson, 'idempotent_sends': true},
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'teammate', 'Hi, how can we help?', at: _t0)],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => answer.future.then((_) => {'message': storedAs(call, 'm2')}),
    });
    await open(tester, api, storage: storage);
    expect(bubbles(tester), ['Hi, how can we help?', 'Written on the train']);
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {
      'body': 'Written on the train',
      'client_id': '3f9c0a7e-5b1d-4c2a-9e8f-1a2b3c4d5e6f',
    });
    answer.complete();
    await settle(tester);
    await settle(tester);
    expect(find.textContaining('Sent ·'), findsOneWidget);
    expect(storage.values.containsKey(MessageOutbox.storageKey), isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
