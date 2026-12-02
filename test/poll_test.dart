import 'dart:async';
import 'dart:convert';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

// H3: the chat polls at the rate agent44 suggests (X-A44-Poll-After), never runs two checks at
// once, and backs off while checks fail. M6: a conversation counts as open only while it's visible.

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

String _now([Duration ago = Duration.zero]) {
  final t = DateTime.now().toUtc().subtract(ago).toIso8601String();
  return t.endsWith('Z') ? '${t.substring(0, t.length - 1)}+00:00' : t;
}

/// A conversation answer, with the poll hint when [pollAfter] is given.
http.Response thread(Call call, {String? pollAfter}) => http.Response(
  jsonEncode({
    'conversation': conversationJson(),
    'messages': [if (call.query['since'] == null) messageJson('m1', 'user', 'Hi', at: _now(const Duration(minutes: 1)))],
  }),
  200,
  headers: {'content-type': 'application/json', 'x-a44-poll-after': ?pollAfter},
);

int polls(FakeApi api) => api.called('GET', '/v1/conversations/c1').where((c) => c.query['since'] != null).length;

Future<void> wait(WidgetTester tester, Duration duration) async {
  await tester.pump(duration);
  await settle(tester);
}

void main() {
  group('ConversationsApi.pollAfterHeader', () {
    test('reads whole seconds and ignores anything else', () {
      expect(ConversationsApi.pollAfterHeader('15'), const Duration(seconds: 15));
      expect(ConversationsApi.pollAfterHeader(' 2 '), const Duration(seconds: 2));
      for (final bad in [null, '', '0', '-4', '1.5', 'soon', '3601']) {
        expect(ConversationsApi.pollAfterHeader(bad), isNull, reason: '"$bad"');
      }
    });

    test('ConversationsApi.get passes it on, from a 304 too', () async {
      var calls = 0;
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) => ++calls == 1
            ? http.Response(
                jsonEncode({'conversation': conversationJson(), 'messages': <Object>[]}),
                200,
                headers: {'etag': 'W/"a"', 'x-a44-poll-after': '8'},
              )
            : http.Response('', 304, headers: {'etag': 'W/"a"', 'x-a44-poll-after': '15'}),
      });
      final client = await api.createClient();
      expect((await client.conversations.get('c1')).pollAfter, const Duration(seconds: 8));
      final unchanged = await client.conversations.get('c1');
      expect(unchanged.pollAfter, const Duration(seconds: 15));
      expect(unchanged.conversation.id, 'c1', reason: 'the remembered body');
    });
  });

  testWidgets('the chat waits as long as agent44 says before polling again', (tester) async {
    final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call, pollAfter: '15'), 'POST /v1/conversations/c1/read': null});
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    await wait(tester, const Duration(seconds: 8));
    expect(polls(api), 0, reason: 'not at the 4-second default');
    await wait(tester, const Duration(seconds: 7));
    expect(polls(api), 1, reason: 'after the 15 seconds agent44 asked for');
    await wait(tester, const Duration(seconds: 15));
    expect(polls(api), 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the suggestion is kept between 2 and 60 seconds', (tester) async {
    var hint = '1';
    final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call, pollAfter: hint), 'POST /v1/conversations/c1/read': null});
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    await wait(tester, const Duration(seconds: 1));
    expect(polls(api), 0, reason: 'never faster than every 2 seconds');
    hint = '600';
    await wait(tester, const Duration(seconds: 1));
    expect(polls(api), 1);
    await wait(tester, const Duration(seconds: 59));
    expect(polls(api), 1);
    await wait(tester, const Duration(seconds: 1));
    expect(polls(api), 2, reason: 'never slower than every 60 seconds');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a suggestion it polls every pollInterval', (tester) async {
    final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call), 'POST /v1/conversations/c1/read': null});
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    await wait(tester, const Duration(seconds: 4));
    expect(polls(api), 1);
    await wait(tester, const Duration(seconds: 4));
    expect(polls(api), 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('checks never overlap: those asked for meanwhile run once, after', (tester) async {
    Completer<http.Response>? slow;
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) {
        if (call.query['since'] == null) return thread(call, pollAfter: '4');
        slow = Completer<http.Response>();
        return slow!.future;
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    await wait(tester, const Duration(seconds: 4));
    expect(polls(api), 1, reason: 'a poll is under way and hangs');

    // Pushes arrive and time passes: nothing piles up behind the slow request.
    for (var i = 0; i < 3; i++) {
      client.notifyConversationActivity('c1');
      await wait(tester, const Duration(seconds: 4));
    }
    expect(polls(api), 1, reason: 'no second request while the first is open');

    final first = slow!;
    first.complete(thread(Call('GET', '', {'since': 'x'}, null), pollAfter: '4'));
    await settle(tester);
    expect(polls(api), 2, reason: 'what was asked for meanwhile runs once');
    slow!.complete(thread(Call('GET', '', {'since': 'x'}, null), pollAfter: '4'));
    await settle(tester);
    expect(polls(api), 2, reason: 'and only once');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed checks back off, up to a minute, and recover', (tester) async {
    var failing = false;
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => failing ? http.Response('{"error":"Not now"}', 400) : thread(call, pollAfter: '4'),
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
    await settle(tester);
    int attempts() => api.called('GET', '/v1/conversations/c1').length;
    final loaded = attempts();
    // A refusal, which the client doesn't retry, so each check is one request.
    failing = true;
    await wait(tester, const Duration(seconds: 4));
    expect(attempts(), loaded + 1, reason: 'the first failure');
    await wait(tester, const Duration(seconds: 7));
    expect(attempts(), loaded + 1, reason: 'waits 8 seconds after one failure');
    await wait(tester, const Duration(seconds: 1));
    expect(attempts(), loaded + 2);
    await wait(tester, const Duration(seconds: 16));
    expect(attempts(), loaded + 3, reason: '16 seconds after two');
    for (final _ in [32, 60, 60]) {
      await wait(tester, const Duration(seconds: 60));
    }
    expect(attempts(), loaded + 6, reason: 'never more than a minute apart');

    failing = false;
    await wait(tester, const Duration(seconds: 60));
    final recovered = attempts();
    await wait(tester, const Duration(seconds: 4));
    expect(attempts(), recovered + 1, reason: 'back to the usual rate once a check works');
    await tester.pumpWidget(const SizedBox());
  });

  group('ConversationScreen.isOpen (M6)', () {
    testWidgets('is false while another screen covers the chat', (tester) async {
      final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call), 'POST /v1/conversations/c1/read': null});
      final client = await tester.runAsync(api.createClient);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1'), navigatorKey: navigator));
      await settle(tester);
      expect(ConversationScreen.isOpen('c1'), isTrue);

      unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Covering')))));
      await tester.pumpAndSettle();
      expect(ConversationScreen.isOpen('c1'), isFalse, reason: 'a reply now needs its notification');

      navigator.currentState!.pop();
      await settle(tester);
      expect(ConversationScreen.isOpen('c1'), isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(ConversationScreen.isOpen('c1'), isFalse);
    });

    testWidgets('is false while the app is in the background', (tester) async {
      final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call), 'POST /v1/conversations/c1/read': null});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1')));
      await settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(ConversationScreen.isOpen('c1'), isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(ConversationScreen.isOpen('c1'), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('in a hidden IndexedStack tab it is false and does not poll', (tester) async {
      final api = FakeApi({'GET /v1/conversations/c1': (Call call) => thread(call), 'POST /v1/conversations/c1/read': null});
      final client = await tester.runAsync(api.createClient);
      Widget tabs(int index) => harness(
        client!,
        Agent44Scope(
          client: client,
          child: IndexedStack(
            index: index,
            children: const [
              ConversationScreen(conversationId: 'c1'),
              Text('Other tab'),
            ],
          ),
        ),
      );
      await tester.pumpWidget(tabs(0));
      await settle(tester);
      expect(ConversationScreen.isOpen('c1'), isTrue);

      await tester.pumpWidget(tabs(1));
      await tester.pump();
      expect(ConversationScreen.isOpen('c1'), isFalse);
      final before = polls(api);
      for (var i = 0; i < 4; i++) {
        await wait(tester, const Duration(seconds: 4));
      }
      expect(polls(api), before, reason: 'a tab nobody sees costs nothing');

      await tester.pumpWidget(tabs(0));
      await settle(tester);
      expect(ConversationScreen.isOpen('c1'), isTrue);
      expect(polls(api), before + 1, reason: 'checks once when its tab is shown');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
