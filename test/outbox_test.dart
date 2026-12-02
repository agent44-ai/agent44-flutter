import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent44/agent44.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

/// Lets queued sends run (the fake API answers within a few event-loop turns).
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

String statuses(MessageOutbox outbox, String thread) => outbox.items(thread).map((i) => '${i.body}:${i.status.name}').join(', ');

void main() {
  late FakeApi api;
  late Agent44Client client;
  late MemoryStorage storage;
  var seq = 0;

  Map<String, Object?> stored(Call call) => {
    'message': {...messageJson('m${++seq}', 'user', (call.body! as Map)['body'] as String), 'client_id': (call.body! as Map)['client_id']},
  };

  Map<String, Object?> opened(Call call) => {
    'conversation': conversationJson(id: 'c9'),
    'messages': [
      {...messageJson('m${++seq}', 'user', (call.body! as Map)['body'] as String), 'client_id': (call.body! as Map)['client_id']},
    ],
  };

  Future<MessageOutbox> start(Map<String, Object?> routes, {List<Duration> retryDelays = const []}) async {
    seq = 0;
    api = FakeApi(routes);
    storage = MemoryStorage();
    client = await Agent44Client.create(publicKey: testKey, storage: storage, device: testDevice, httpClient: api.client);
    // As when agent44 has said it stores client ids (the tests of that are at the end).
    return MessageOutbox(api: client.conversations, read: storage.read, write: storage.write, retryDelays: retryDelays)
      ..serverDedupes = true;
  }

  test('a message is in the thread at once as sending, and leaves when it is stored', () async {
    final outbox = await start({'POST /v1/conversations/c1/messages': stored});
    final sent = <OutboxSent>[];
    outbox.sent.listen(sent.add);
    final item = outbox.add('c1', body: 'Hello');
    expect(statuses(outbox, 'c1'), 'Hello:sending');
    await settle();
    expect(outbox.items('c1'), isEmpty);
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {'body': 'Hello', 'client_id': item.clientId});
    expect(sent.single.message!.clientId, item.clientId);
    expect(sent.single.thread, 'c1');
    expect(sent.single.started, isFalse);
  });

  test('a thread sends one message at a time, in the order written', () async {
    final first = Completer<Object?>();
    var calls = 0;
    final outbox = await start({
      'POST /v1/conversations/c1/messages': (Call call) => ++calls == 1 ? first.future.then((_) => stored(call)) : stored(call),
    });
    outbox.add('c1', body: 'One');
    outbox.add('c1', body: 'Two');
    await settle();
    expect(api.called('POST', '/v1/conversations/c1/messages').map((c) => (c.body! as Map)['body']), ['One']);
    first.complete(null);
    await settle();
    expect(api.called('POST', '/v1/conversations/c1/messages').map((c) => (c.body! as Map)['body']), ['One', 'Two']);
    expect(outbox.items('c1'), isEmpty);
  });

  test('no answer: tried again by itself with the same id, then kept as not sent', () async {
    final outbox = await start({'POST /v1/conversations/c1/messages': stored}, retryDelays: const [Duration.zero, Duration.zero]);
    api.offline = true;
    final item = outbox.add('c1', body: 'Hello');
    await settle();
    final attempts = api.called('POST', '/v1/conversations/c1/messages').toList();
    expect(attempts, hasLength(3));
    expect({for (final a in attempts) (a.body! as Map)['client_id']}, {item.clientId});
    final failed = outbox.items('c1').single;
    expect(failed.isFailed, isTrue);
    expect(failed.retryable, isTrue);
    expect((failed.error! as Agent44Exception).isNetworkError, isTrue);

    // "Try again", once the connection is back.
    api.offline = false;
    outbox.retry('c1', item.clientId);
    expect(statuses(outbox, 'c1'), 'Hello:sending');
    await settle();
    expect(outbox.items('c1'), isEmpty);
    expect((api.calls.last.body! as Map)['client_id'], item.clientId);
  });

  test('a refusal is kept with its reason and not retried by itself; the next message still goes', () async {
    var calls = 0;
    final outbox = await start(
      {
        'POST /v1/conversations/c1/messages': (Call call) =>
            ++calls == 1 ? http.Response('{"error":"You\'re sending messages too fast. Wait a moment."}', 429) : stored(call),
      },
      retryDelays: const [Duration.zero, Duration.zero],
    );
    outbox.add('c1', body: 'One');
    outbox.add('c1', body: 'Two');
    await settle();
    expect(statuses(outbox, 'c1'), 'One:failed');
    final failed = outbox.items('c1').single;
    expect(failed.retryable, isFalse);
    expect((failed.error! as Agent44Exception).message, 'You\'re sending messages too fast. Wait a moment.');
    expect(calls, 2);
    // retryFailed only retries what may have passed.
    outbox.retryFailed();
    await settle();
    expect(calls, 2);
  });

  test('a server error is retried like a lost connection', () async {
    var calls = 0;
    final outbox = await start(
      {
        'POST /v1/conversations/c1/messages': (Call call) =>
            ++calls == 1 ? http.Response('{"error":"Could not send the message"}', 500) : stored(call),
      },
      retryDelays: const [Duration.zero],
    );
    outbox.add('c1', body: 'Hello');
    await settle();
    expect(calls, 2);
    expect(outbox.items('c1'), isEmpty);
  });

  test('a new chat: the first message opens the conversation and the rest go into it', () async {
    final outbox = await start({'POST /v1/conversations': opened, 'POST /v1/conversations/c9/messages': stored});
    final sent = <OutboxSent>[];
    outbox.sent.listen(sent.add);
    final thread = outbox.newThread;
    expect(MessageOutbox.isNewThread(thread), isTrue);
    outbox.add(thread, body: 'First');
    outbox.add(thread, body: 'Second');
    await settle();
    expect(api.called('POST', '/v1/conversations'), hasLength(1));
    expect(api.called('POST', '/v1/conversations/c9/messages').single.body, containsPair('body', 'Second'));
    expect(sent.first.started, isTrue);
    expect(sent.first.from, thread);
    expect(sent.first.thread, 'c9');
    expect(sent.first.opened!.conversation.id, 'c9');
    expect(sent.last.started, isFalse);
    // The old name leads to the conversation; the next new chat has another.
    expect(outbox.resolve(thread), 'c9');
    expect(outbox.newThread, isNot(thread));
    outbox.add(thread, body: 'Third');
    await settle();
    expect(api.called('POST', '/v1/conversations/c9/messages'), hasLength(2));
  });

  test('held messages wait, then go to the conversation the chat turned out to be', () async {
    final outbox = await start({'POST /v1/conversations': opened, 'POST /v1/conversations/c1/messages': stored});
    final thread = outbox.newThread;
    outbox.hold(thread);
    outbox.add(thread, body: 'Me again');
    await settle();
    expect(api.calls, isEmpty);
    expect(statuses(outbox, thread), 'Me again:sending');
    outbox.release(thread, into: 'c1');
    await settle();
    expect(api.called('POST', '/v1/conversations'), isEmpty, reason: 'no new conversation');
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, containsPair('body', 'Me again'));
    expect(outbox.resolve(thread), 'c1');
    expect(outbox.newThread, isNot(thread));
  });

  test('released with nowhere to go, held messages open a new conversation', () async {
    final outbox = await start({'POST /v1/conversations': opened});
    final thread = outbox.newThread;
    outbox.hold(thread);
    outbox.add(thread, body: 'Hello');
    outbox.release(thread);
    await settle();
    expect(api.called('POST', '/v1/conversations').single.body, containsPair('body', 'Hello'));
  });

  test('a message the server already has is dropped, and not posted again', () async {
    final outbox = await start({'POST /v1/conversations/c1/messages': stored}, retryDelays: const [Duration(milliseconds: 5)]);
    api.offline = true;
    final item = outbox.add('c1', body: 'Hello');
    // The answer was lost, but a poll returned the message before the retry.
    outbox.settle('c1', [item.clientId]);
    expect(outbox.items('c1'), isEmpty);
    await settle();
    expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1));
  });

  test('deleting an unsent message removes it', () async {
    final outbox = await start({'POST /v1/conversations/c1/messages': http.Response('{"error":"No"}', 422)});
    final item = outbox.add('c1', body: 'Hello');
    await settle();
    outbox.discard('c1', item.clientId);
    expect(outbox.items('c1'), isEmpty);
  });

  group('on the device', () {
    test('unsent messages are saved, without picture bytes, and removed once sent', () async {
      final outbox = await start({'POST /v1/conversations/c1/messages': stored});
      api.offline = true;
      final item = outbox.add(
        'c1',
        body: 'With a photo',
        attachments: [
          OutgoingAttachment(id: 'att1', name: 'a.png', type: 'image/png', size: 3, bytes: Uint8List.fromList([1, 2, 3])),
        ],
      );
      await settle();
      await outbox.saved;
      final saved = jsonDecode(storage.values[MessageOutbox.storageKey]!) as Map<String, Object?>;
      expect(saved['v'], 1);
      expect((saved['threads']! as Map)['c1'], [
        {
          'client_id': item.clientId,
          'body': 'With a photo',
          'created_at': item.createdAt.toUtc().toIso8601String(),
          'attachments': [
            {'id': 'att1', 'name': 'a.png', 'type': 'image/png', 'size': 3},
          ],
        },
      ]);

      api.offline = false;
      outbox.retryFailed();
      await settle();
      await outbox.saved;
      expect(storage.values.containsKey(MessageOutbox.storageKey), isFalse);
    });

    test('a restart brings them back as not sent, and they go out under the same id', () async {
      final outbox = await start({'POST /v1/conversations/c1/messages': stored, 'POST /v1/conversations': opened});
      api.offline = true;
      final kept = outbox.add('c1', body: 'From before');
      final fresh = outbox.add(outbox.newThread, body: 'Never opened');
      await settle();
      await outbox.saved;

      // The app starts again with the same storage.
      final again = MessageOutbox(api: client.conversations, read: storage.read, write: storage.write, retryDelays: const []);
      await again.restore();
      again.serverDedupes = true;
      await settle();
      api.calls.clear();
      expect(statuses(again, 'c1'), 'From before:failed');
      expect(again.items('c1').single.retryable, isTrue);
      expect(
        statuses(again, again.newThread),
        'Never opened:failed',
        reason: 'a chat that never got its conversation is the next new chat',
      );
      api.offline = false;
      again.retryFailed();
      await settle();
      expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {'body': 'From before', 'client_id': kept.clientId});
      expect(api.called('POST', '/v1/conversations').single.body, {'body': 'Never opened', 'client_id': fresh.clientId});
      expect(again.isEmpty, isTrue);
    });

    test('what is stored can be anything: bad data is ignored', () async {
      for (final raw in [
        'not json',
        '[]',
        '{"v":2,"threads":{"c1":[{"client_id":"x","body":"y"}]}}',
        '{"v":1,"threads":{"c1":[{"body":"no id"}, 7]}}',
      ]) {
        final outbox = await start({});
        storage.values[MessageOutbox.storageKey] = raw;
        await outbox.restore();
        expect(outbox.isEmpty, isTrue, reason: raw);
      }
    });

    test('signing out forgets them, so the next person never sends them', () async {
      api = FakeApi({'POST /v1/conversations/c1/messages': stored, 'POST /v1/identify': null});
      storage = MemoryStorage();
      client = await Agent44Client.create(publicKey: testKey, storage: storage, device: testDevice, httpClient: api.client);
      api.offline = true;
      client.outbox.add('c1', body: 'Mine');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await client.outbox.saved;
      expect(storage.values.containsKey(MessageOutbox.storageKey), isTrue);
      await client.logout();
      expect(client.outbox.isEmpty, isTrue);
      expect(storage.values.containsKey(MessageOutbox.storageKey), isFalse);
    });

    test('a new client reads what the last run left unsent, without sending anything', () async {
      final outbox = await start({'POST /v1/conversations/c1/messages': stored});
      api.offline = true;
      outbox.add('c1', body: 'Left behind');
      await settle();
      await outbox.saved;
      api.offline = false;
      api.calls.clear();
      final next = await Agent44Client.create(publicKey: testKey, storage: storage, device: testDevice, httpClient: api.client);
      expect(statuses(next.outbox, 'c1'), 'Left behind:failed');
      expect(api.calls, isEmpty, reason: 'create() never uses the network');
    });
  });

  group('before agent44 says it stores client ids', () {
    test('nothing is sent again unasked: no automatic retry, and retryFailed does nothing', () async {
      final outbox = await start({'POST /v1/conversations/c1/messages': stored}, retryDelays: const [Duration.zero, Duration.zero]);
      outbox.serverDedupes = false;
      api.offline = true;
      final item = outbox.add('c1', body: 'Hello');
      await settle();
      expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1), reason: 'a repeat could send it twice');
      expect(statuses(outbox, 'c1'), 'Hello:failed');
      api.offline = false;
      outbox.retryFailed();
      await settle();
      expect(api.called('POST', '/v1/conversations/c1/messages'), hasLength(1));
      // The user's own "Try again" still sends it.
      outbox.retry('c1', item.clientId);
      await settle();
      expect(outbox.items('c1'), isEmpty);
    });

    test('once it says so, what was waiting goes out', () async {
      final outbox = await start({'POST /v1/conversations/c1/messages': stored});
      outbox.serverDedupes = false;
      api.offline = true;
      outbox.add('c1', body: 'Hello');
      await settle();
      api.offline = false;
      outbox.serverDedupes = true;
      await settle();
      expect(outbox.items('c1'), isEmpty);
    });

    test('the client learns it from the messenger settings', () async {
      api = FakeApi({
        'GET /v1/messenger': {...messengerJson, 'idempotent_sends': true},
      });
      client = await api.createClient();
      expect(client.outbox.serverDedupes, isFalse);
      final settings = await client.conversations.settings();
      expect(settings.idempotentSends, isTrue);
      expect(client.outbox.serverDedupes, isTrue);
      expect(MessengerSettings.fromJson(messengerJson).idempotentSends, isFalse, reason: 'an older server doesn\'t say');
    });
  });

  test('client ids are random version 4 UUIDs', () {
    final ids = {for (var i = 0; i < 50; i++) ConversationsApi.newClientId()};
    expect(ids, hasLength(50));
    for (final id in ids) {
      expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    }
  });

  test('a message reads its client id, in lowercase', () {
    final message = Message.fromJson({...messageJson('m1', 'user', 'Hi'), 'client_id': '3F9C0A7E-5B1D-4C2A-9E8F-1A2B3C4D5E6F'})!;
    expect(message.clientId, '3f9c0a7e-5b1d-4c2a-9e8f-1a2b3c4d5e6f');
    expect(Message.fromJson(messageJson('m2', 'user', 'Hi'))!.clientId, isNull);
    expect(Message.fromJson(messageJson('m2', 'user', 'Hi'))!.withClientId('abc').clientId, 'abc');
    expect(message.withClientId('abc').clientId, '3f9c0a7e-5b1d-4c2a-9e8f-1a2b3c4d5e6f', reason: 'the server\'s word wins');
  });
}
