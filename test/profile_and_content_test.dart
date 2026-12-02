import 'package:agent44/agent44.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

const _hash = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';

void main() {
  group('Profile and identity verification', () {
    test('identify sends the whole profile and the signature', () async {
      final api = FakeApi({
        'POST /v1/identify': null,
        'GET /v1/conversations': {'conversations': <Object>[]},
      });
      final client = await api.createClient();
      await client.identify(
        const Agent44User(
          userId: 'u_1',
          email: ' ada@example.test ',
          name: 'Ada',
          phone: '+44 20 7946 0000',
          avatarUrl: 'https://example.test/ada.png',
          signature: _hash,
          company: Agent44Company(
            name: 'Acme',
            url: 'https://acme.test',
            description: 'Rockets',
            employment: Agent44Employment(title: 'CTO', role: 'Engineering'),
            geolocation: Agent44Geolocation(city: 'London', country: 'GB'),
          ),
          attributes: {'plan': 'pro'},
        ),
      );
      final body = api.called('POST', '/v1/identify').single.body! as Map<String, dynamic>;
      expect(body['external_user_id'], 'u_1');
      expect(body['user_hash'], _hash);
      expect(body['email'], 'ada@example.test');
      expect(body['phone'], '+44 20 7946 0000');
      expect(body['avatar_url'], 'https://example.test/ada.png');
      expect(body['company'], {
        'name': 'Acme',
        'url': 'https://acme.test',
        'description': 'Rockets',
        'employment': {'title': 'CTO', 'role': 'Engineering'},
        'geolocation': {'city': 'London', 'country': 'GB'},
      });
      expect((body['attributes'] as Map)['plan'], 'pro');

      expect(client.http.headers()['X-A44-User-Hash'], _hash, reason: 'every request carries the signature');
      await client.logout();
      expect(client.http.headers().containsKey('X-A44-User-Hash'), isFalse);
      expect(client.http.headers().containsKey('X-A44-User-Id'), isFalse);
    });

    test('the signature survives a restart, and an identify without one clears it', () async {
      final storage = MemoryStorage();
      final api = FakeApi({'POST /v1/identify': null});
      Future<Agent44Client> create() =>
          Agent44Client.create(publicKey: testKey, storage: storage, device: testDevice, httpClient: api.client);
      await (await create()).identify(const Agent44User(userId: 'u_1', signature: _hash));
      final again = await create();
      expect(again.identity.userHash, _hash);
      await again.identify(const Agent44User(userId: 'u_2'));
      expect(again.http.headers().containsKey('X-A44-User-Hash'), isFalse);
    });

    test('a malformed profile throws before anything is sent', () async {
      final api = FakeApi({'POST /v1/identify': null});
      final client = await api.createClient();
      for (final user in [
        const Agent44User(userId: ' '),
        const Agent44User(userId: 'u', email: 'not-an-email'),
        const Agent44User(userId: 'u', avatarUrl: 'ftp://x/y.png'),
        const Agent44User(userId: 'u', signature: 'abc'),
        const Agent44User(
          userId: 'u',
          company: Agent44Company(url: 'acme'),
        ),
      ]) {
        await expectLater(client.identify(user), throwsArgumentError);
      }
      expect(api.calls, isEmpty);
    });
  });

  group('Segments and timeline events', () {
    test('setSegments sends cleaned segments; bad ones throw', () async {
      final api = FakeApi({'POST /v1/segments': null});
      final client = await api.createClient();
      await client.users.setSegments([' VIP ', 'beta', 'vip']);
      await client.users.setSegments(const [], overwrite: true);
      final calls = api.called('POST', '/v1/segments').toList();
      expect(calls[0].body, {
        'segments': ['vip', 'beta'],
        'overwrite': false,
      });
      expect(calls[1].body, {'segments': <Object>[], 'overwrite': true});
      expect(() => client.users.setSegments(['has space']), throwsArgumentError);
    });

    test('trackEvent sends name, colour and data, and never throws on failure', () async {
      final api = FakeApi({'POST /v1/events': http.Response('{"error":"boom"}', 500)});
      final client = await api.createClient();
      await client.users.trackEvent('Checkout failed', data: {'cart': 3}, color: Agent44EventColor.red);
      final body = api.called('POST', '/v1/events').single.body! as Map<String, dynamic>;
      expect(body['name'], 'Checkout failed');
      expect(body['color'], 'red');
      expect(body['data'], {'cart': 3});
      expect(DateTime.tryParse(body['occurred_at'] as String), isNotNull);
      expect(() => client.users.trackEvent(''), throwsArgumentError);
    });
  });

  group('Rich content', () {
    const all = <MessageContent>[
      TextContent('Hi'),
      FileContent(name: 'invoice.pdf', url: 'https://x/i.pdf', mimeType: 'application/pdf'),
      AnimationContent(url: 'https://x/a.gif'),
      AudioContent(url: 'https://x/a.mp3', mimeType: 'audio/mpeg', duration: 75),
      PickerContent(
        id: 'topic',
        text: 'What is it about?',
        choices: [
          PickerChoice(value: 'billing', label: 'Billing', icon: '💳'),
          PickerChoice(value: 'bug', label: 'A bug', selected: true),
        ],
      ),
      FieldContent(id: 'email', text: 'Your email?', explain: 'you@example.com', required: true),
      CarouselContent(
        text: 'Plans',
        targets: [
          CarouselTarget(
            title: 'Pro',
            description: 'For teams',
            image: 'https://x/p.png',
            actions: [CarouselAction(label: 'See', url: 'https://x/pro')],
          ),
        ],
      ),
    ];

    test('every type survives JSON', () {
      for (final content in all) {
        final back = MessageContent.fromJson(content.toJson().cast<String, dynamic>());
        expect(back, isNotNull, reason: content.type);
        expect(back!.toJson(), content.toJson());
      }
      expect((MessageContent.fromJson(all[4].toJson().cast()) as PickerContent).selected?.value, 'bug');
    });

    test('unknown or malformed content is ignored', () {
      expect(MessageContent.fromJson({'type': 'hologram'}), isNull);
      expect(MessageContent.fromJson({'type': 'picker', 'id': 'p', 'choices': <Object>[]}), isNull);
      final message = Message.fromJson(messageJson('m1', 'agent', 'Hi').cast()..['content'] = {'type': 'nope'});
      expect(message!.content, isNull);
    });

    test('an answer is sent with reply_to and the choice', () async {
      final api = FakeApi({
        'POST /v1/conversations/c1/messages': {'message': messageJson('m2', 'user', 'Billing')},
      });
      final client = await api.createClient();
      await client.conversations.send(
        'c1',
        body: 'Billing',
        answer: const ContentAnswer(id: 'topic', value: 'billing', messageId: 'm1'),
      );
      expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {
        'body': 'Billing',
        'reply_to': 'm1',
        'choice': {'id': 'topic', 'value': 'billing'},
      });
    });

    test('a workflow returns its conversation with rich content', () async {
      final api = FakeApi({
        'POST /v1/workflows/onboarding/run': {
          'conversation': conversationJson(id: 'c9'),
          'messages': [
            messageJson(
              'm1',
              'agent',
              'What brings you here?',
              content: {
                'type': 'picker',
                'id': 'goal',
                'text': 'What brings you here?',
                'choices': [
                  {'value': 'try', 'label': 'Just trying'},
                ],
              },
            ),
          ],
        },
      });
      final client = await api.createClient();
      final activity = <String>[];
      client.conversationActivity.listen(activity.add);
      final thread = await client.runWorkflow('onboarding');
      expect(thread.conversation.id, 'c9');
      expect(thread.messages.single.content, isA<PickerContent>());
      expect(api.called('POST', '/v1/workflows/onboarding/run').single.body, <String, Object?>{});
      await Future<void>.delayed(Duration.zero);
      expect(activity, ['c9']);
      await client.runWorkflow('onboarding', conversationId: 'c9');
      expect(api.called('POST', '/v1/workflows/onboarding/run').last.body, {'conversation_id': 'c9'});
      expect(() => client.runWorkflow(' '), throwsArgumentError);
    });

    test('local messages are kept, updated and cleared on logout', () async {
      final api = FakeApi({'POST /v1/identify': null});
      final client = await api.createClient();
      final shown = client.showMessage(const TextContent('Hello from the app'));
      client.updateLocalMessage(shown.id, const TextContent('Edited'));
      expect((client.localMessages.single.content as TextContent).text, 'Edited');
      expect(api.calls, isEmpty, reason: 'local messages never reach agent44');
      await client.logout();
      expect(client.localMessages, isEmpty);
    });
  });

  test('messenger settings read the team and the launcher position', () {
    final settings = MessengerSettings.fromJson({
      ...messengerJson,
      'team': {
        'online': true,
        'avatars': [
          for (final n in ['A', 'B', 'C', 'D']) {'name': n, 'avatar_url': null},
        ],
      },
      'messenger': {'position': 'left'},
    });
    expect(settings.team.map((m) => m.name), ['A', 'B', 'C']);
    expect(settings.position, LauncherPosition.left);
    expect(MessengerSettings.fromJson(messengerJson).position, LauncherPosition.right);
  });
}
