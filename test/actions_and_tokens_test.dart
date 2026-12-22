import 'dart:convert';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

String _now([Duration ago = Duration.zero]) {
  final t = DateTime.now().toUtc().subtract(ago).toIso8601String();
  return t.endsWith('Z') ? '${t.substring(0, t.length - 1)}+00:00' : t;
}

http.Response _expired() => http.Response(
  jsonEncode({'error': "This user couldn't be verified", 'code': 'identity_token_expired'}),
  401,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _card({String status = 'waiting', Duration expiresIn = const Duration(minutes: 10)}) => {
  'type': 'confirm',
  'title': 'Cancel my subscription',
  'body': 'Plan: Pro',
  'confirm_label': 'Confirm',
  'cancel_label': 'Cancel',
  'expires_at': DateTime.now().toUtc().add(expiresIn).toIso8601String(),
  'status': status,
};

void main() {
  group('sign-in tokens', () {
    test('identify sends the token, keeps it, and every request carries it', () async {
      final api = FakeApi({
        'POST /v1/identify': null,
        'GET /v1/conversations': {'conversations': <Object>[]},
      });
      final client = await api.createClient();
      await client.identify(const Agent44User(userId: 'u1', token: ' eyJ.a.b '));
      final identify = api.called('POST', '/v1/identify').single;
      expect(identify.body, containsPair('user_token', 'eyJ.a.b'));
      expect(identify.headers['x-a44-user-token'], 'eyJ.a.b');
      expect(client.identity.userToken, 'eyJ.a.b');

      await client.conversations.list();
      expect(api.called('GET', '/v1/conversations').single.headers['x-a44-user-token'], 'eyJ.a.b');

      await client.updateUserToken('eyJ.c.d');
      await client.conversations.list();
      expect(api.called('GET', '/v1/conversations').last.headers['x-a44-user-token'], 'eyJ.c.d');
    });

    test('anonymous requests never carry a token, and logout forgets it', () async {
      final api = FakeApi({
        'POST /v1/identify': null,
        'GET /v1/conversations': {'conversations': <Object>[]},
      });
      final client = await api.createClient();
      await client.updateUserToken('eyJ.a.b');
      expect(client.identity.userToken, isNull, reason: 'nobody is signed in');
      await client.identify(const Agent44User(userId: 'u1', token: 'eyJ.a.b'));
      await client.logout();
      expect(client.identity.userToken, isNull);
      await client.conversations.list();
      expect(api.called('GET', '/v1/conversations').last.headers.containsKey('x-a44-user-token'), isFalse);
    });

    test('an expired token asks the app once, then sends the request again with the new one', () async {
      var asked = 0;
      final api = FakeApi({
        'POST /v1/identify': null,
        'POST /v1/conversations/c1/messages': (Call call) =>
            call.headers['x-a44-user-token'] == 'fresh' ? {'message': messageJson('m1', 'user', 'Hi', at: _now())} : _expired(),
      });
      final client = await api.createClient();
      await client.identify(const Agent44User(userId: 'u1', token: 'old'));
      client.onTokenExpired = () async {
        asked++;
        return 'fresh';
      };
      final message = await client.conversations.send('c1', body: 'Hi', clientId: 'id-1');
      expect(message.id, 'm1');
      expect(asked, 1);
      final sends = api.called('POST', '/v1/conversations/c1/messages').toList();
      expect(sends, hasLength(2));
      expect([for (final s in sends) (s.body! as Map)['client_id']], ['id-1', 'id-1'], reason: 'the same message');
      expect(client.identity.userToken, 'fresh');
    });

    test('the launch ping recovers from an expired stored token', () async {
      // The server reads identify's body before the header, so a stale token left in the
      // body would refuse the retry too (Lingoroo's 401s on 1.1.0).
      var asked = 0;
      var signedIn = false;
      final api = FakeApi({
        'POST /v1/identify': (Call call) {
          if (!signedIn) {
            signedIn = true;
            return null;
          }
          final body = call.body! as Map;
          final token = body['user_token'] ?? call.headers['x-a44-user-token'];
          return token == 'fresh' ? null : _expired();
        },
      });
      final client = await api.createClient();
      await client.identify(const Agent44User(userId: 'u1', token: 'old'));
      client.onTokenExpired = () async {
        asked++;
        return 'fresh';
      };
      await client.ping();
      expect(asked, 1);
      final pings = api.called('POST', '/v1/identify').skip(1).toList();
      expect(pings, hasLength(2));
      for (final p in pings) {
        expect((p.body! as Map).containsKey('user_token'), isFalse, reason: 'the stored token travels in the header only');
      }
      expect(pings.last.headers['x-a44-user-token'], 'fresh');
    });

    test('concurrent refusals share one refresh, and a second refusal is final', () async {
      var asked = 0;
      final api = FakeApi({'POST /v1/identify': null, 'GET /v1/conversations': (Call call) => _expired()});
      final client = await api.createClient();
      await client.identify(const Agent44User(userId: 'u1', token: 'old'));
      client.onTokenExpired = () async {
        asked++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 'still-expired';
      };
      final results = await Future.wait([
        client.conversations.list().then<Object?>((v) => v, onError: (Object e) => e),
        client.conversations.list().then<Object?>((v) => v, onError: (Object e) => e),
      ]);
      expect(asked, 1);
      for (final r in results) {
        expect(r, isA<Agent44Exception>().having((e) => e.isTokenExpired, 'isTokenExpired', isTrue));
      }
      expect(api.called('GET', '/v1/conversations'), hasLength(4), reason: 'each request once more, never a third time');
    });

    test('no callback, a null token, or a throwing callback leaves the request refused', () async {
      final api = FakeApi({'POST /v1/identify': null, 'GET /v1/conversations': (Call call) => _expired()});
      final client = await api.createClient();
      await client.identify(const Agent44User(userId: 'u1', token: 'old'));
      await expectLater(client.conversations.list(), throwsA(isA<Agent44Exception>()));
      client.onTokenExpired = () async => null;
      await expectLater(client.conversations.list(), throwsA(isA<Agent44Exception>()));
      client.onTokenExpired = () async => throw StateError('signed out');
      await expectLater(client.conversations.list(), throwsA(isA<Agent44Exception>()));
      expect(api.called('GET', '/v1/conversations'), hasLength(3));
      expect(client.identity.userToken, 'old');
    });
  });

  group('confirm cards', () {
    test('parse, unknown statuses read as expired, and the card hides when malformed', () {
      final card = MessageContent.fromJson(_card())! as ConfirmContent;
      expect(card.title, 'Cancel my subscription');
      expect(card.isOpen(), isTrue);
      expect((MessageContent.fromJson(_card(status: 'exploded'))! as ConfirmContent).status, ConfirmStatus.expired);
      expect((MessageContent.fromJson(_card(expiresIn: const Duration(minutes: -1)))! as ConfirmContent).isOpen(), isFalse);
      expect(MessageContent.fromJson({'type': 'confirm'}), isNull);
      expect(ConfirmContent.fromJson(card.toJson() as Map<String, dynamic>)!.status, ConfirmStatus.waiting);
    });

    test('messages declare the capability only when it is set', () async {
      final api = FakeApi({
        'POST /v1/conversations/c1/messages': (Call call) => {'message': messageJson('m1', 'user', 'Hi', at: _now())},
      });
      final client = await api.createClient();
      await client.conversations.send('c1', body: 'Hi');
      expect((api.calls.last.body! as Map).containsKey('capabilities'), isFalse);
      client.conversations.capabilities = {'confirm_card'};
      await client.conversations.send('c1', body: 'Hi');
      expect((api.calls.last.body! as Map)['capabilities'], ['confirm_card']);
    });

    test('confirm posts the decision; a 409 hands back the card as it stands', () async {
      final api = FakeApi({
        'POST /v1/conversations/c1/messages/m2/confirm': (Call call) => (call.body! as Map)['decision'] == 'confirm'
            ? {'message': messageJson('m2', 'agent', 'x', content: _card(status: 'confirmed'))}
            : http.Response(
                jsonEncode({
                  'error': 'This request expired.',
                  'message': messageJson('m2', 'agent', 'x', content: _card(status: 'expired')),
                }),
                409,
              ),
      });
      final client = await api.createClient();
      final done = await client.conversations.confirm('c1', 'm2', confirm: true);
      expect((done.content! as ConfirmContent).status, ConfirmStatus.confirmed);
      try {
        await client.conversations.confirm('c1', 'm2', confirm: false);
        fail('should throw');
      } catch (e) {
        expect((e as Agent44Exception).statusCode, 409);
        expect((ConversationsApi.confirmRefusal(e)!.content! as ConfirmContent).status, ConfirmStatus.expired);
      }
      expect(ConversationsApi.confirmRefusal(const Agent44Exception('x', statusCode: 404)), isNull);
    });

    testWidgets('the chat draws the card, sends a tap once and shows how it went', (tester) async {
      var confirmed = false;
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) => {
          'conversation': conversationJson(),
          'messages': [
            messageJson('m1', 'user', 'Cancel my plan', at: _now(const Duration(minutes: 1))),
            messageJson(
              'm2',
              'agent',
              'Cancel my subscription\nPlan: Pro',
              senderKind: 'ai_agent',
              at: _now(const Duration(seconds: 30)),
              content: _card(status: confirmed ? 'confirmed' : 'waiting'),
            ),
          ],
        },
        'POST /v1/conversations/c1/read': null,
        'POST /v1/conversations/c1/messages/m2/confirm': (Call call) {
          confirmed = true;
          return {
            'message': messageJson(
              'm2',
              'agent',
              'x',
              senderKind: 'ai_agent',
              at: _now(const Duration(seconds: 30)),
              content: _card(status: 'confirmed'),
            ),
          };
        },
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await settle(tester);

      expect(find.text('Cancel my subscription'), findsOneWidget, reason: 'the card, not the body text as well');
      expect(find.text('Plan: Pro'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await settle(tester);

      expect(api.called('POST', '/v1/conversations/c1/messages/m2/confirm').single.body, {'decision': 'confirm'});
      expect(find.text('Confirmed. Working on it…'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an expired card has no buttons', (tester) async {
      final api = FakeApi({
        'GET /v1/conversations/c1': {
          'conversation': conversationJson(),
          'messages': [
            messageJson(
              'm2',
              'agent',
              'Cancel my subscription',
              at: _now(const Duration(minutes: 20)),
              content: _card(expiresIn: const Duration(minutes: -10)),
            ),
          ],
        },
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await settle(tester);
      expect(find.text('This request expired.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Cancel'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
