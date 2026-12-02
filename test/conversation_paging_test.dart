import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/core/http.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

/// Lets the fake API answer, then draws one frame (a spinner never settles).
Future<void> flush(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
}

/// Message [n] of a long conversation, ten minutes apart (so no two group), with
/// microseconds the client must send back as they are.
Map<String, Object?> numbered(int n) {
  final at = DateTime.utc(2026, 11, 18, 6).add(Duration(minutes: 10 * n)).toIso8601String().replaceFirst('.000Z', '');
  return messageJson('m$n', n.isEven ? 'user' : 'teammate', 'Message $n', at: '$at.${(123400 + n).toString()}+00:00');
}

String rawAt(int n) => numbered(n)['created_at']! as String;

List<Map<String, Object?>> range(int from, int to) => [for (var n = from; n <= to; n++) numbered(n)];

Map<String, Object?> page(List<Map<String, Object?>> messages, {bool? hasMore, String status = 'open'}) => {
  'conversation': conversationJson(status: status),
  'messages': messages,
  'has_more': ?hasMore,
};

Iterable<Call> olderCalls(FakeApi api) => api.called('GET', '/v1/conversations/c1').where((c) => c.query.containsKey('before'));

/// A screen tall enough to show a short thread whole.
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Scrolls the thread towards its oldest end until [done] or the end.
Future<void> scrollToTop(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 20 && !done(); i++) {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await tester.pump();
  }
}

void main() {
  group('ConversationsApi.get paging', () {
    test('sends before and before_id exactly as given, with the limit', () async {
      late http.Request seen;
      final api = ConversationsApi(
        Agent44Http(
          baseUri: Uri.parse('https://api.example.test'),
          publicKey: testKey,
          identityHeaders: () => {},
          client: MockClient((request) async {
            seen = request;
            return http.Response('{"conversation":{"id":"c1"},"messages":[],"has_more":true}', 200);
          }),
        ),
      );
      final thread = await api.get('c1', before: '2026-11-19T10:00:00.123456+00:00', beforeId: 'm1', limit: 50);
      expect(seen.url.path, '/v1/conversations/c1');
      expect(seen.url.query, 'before=2026-11-19T10%3A00%3A00.123456%2B00%3A00&before_id=m1&limit=50');
      expect(thread.hasMore, isTrue);

      await api.get('c1');
      expect(seen.url.query, isEmpty, reason: 'the latest page needs no query');
    });

    test('has_more is read when sent and false when missing; created_at stays raw', () async {
      final fake = FakeApi({
        'GET /v1/conversations/c1': (Call call) => switch (call.query['before']) {
          null => page(range(1, 2)),
          _ => page(range(1, 1), hasMore: false),
        },
        'GET /v1/conversations/c2': {
          'conversation': conversationJson(id: 'c2'),
          'messages': [messageJson('m9', 'user', 'Hi', at: '2026-11-19T10:00:00.987654+00:00')],
          'has_more': true,
        },
      });
      final client = await fake.createClient();
      final old = await client.conversations.get('c1');
      expect(old.hasMore, isFalse, reason: 'a server without paging sends no has_more');
      expect(old.messages.first.createdAtRaw, rawAt(1));
      expect((await client.conversations.get('c1', before: rawAt(2), beforeId: 'm2')).hasMore, isFalse);
      final paged = await client.conversations.get('c2');
      expect(paged.hasMore, isTrue);
      expect(paged.messages.single.createdAtRaw, '2026-11-19T10:00:00.987654+00:00', reason: 'microseconds kept for before');
      final conversation = Conversation.fromJson(conversationJson())!;
      expect(
        ConversationThread(conversation: conversation, messages: const []).hasMore,
        isFalse,
        reason: 'additive: defaults to false',
      );
    });

    test('a bad combination throws ArgumentError before any request', () async {
      final fake = FakeApi({});
      final client = await fake.createClient();
      expect(() => client.conversations.get('c1', since: 'x', before: 'y'), throwsArgumentError);
      expect(() => client.conversations.get('c1', beforeId: 'm1'), throwsArgumentError);
      expect(() => client.conversations.get('c1', limit: 0), throwsArgumentError);
      expect(() => client.conversations.get('c1', limit: 201), throwsArgumentError);
      expect(fake.calls.where((c) => c.path.startsWith('/v1/conversations')), isEmpty);
    });
  });

  group('Older messages in the chat', () {
    testWidgets('scrolling to the top loads the older page above, once, without duplicates', (tester) async {
      final older = Completer<Object?>();
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) {
          if (call.query['before'] == null) return page(range(30, 59), hasMore: true);
          return older.future;
        },
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await settle(tester);
      expect(find.text('Message 59'), findsOneWidget);
      expect(olderCalls(api), isEmpty, reason: 'nothing older until the user scrolls up');

      await scrollToTop(tester, () => olderCalls(api).isNotEmpty);
      // More scrolling while it loads doesn't ask again.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await flush(tester);
      final call = olderCalls(api).single;
      expect(call.query['before'], rawAt(30), reason: 'the oldest message\'s created_at, exactly as received');
      expect(call.query['before_id'], 'm30');
      expect(find.byType(CircularProgressIndicator, skipOffstage: false), findsOneWidget, reason: 'a spinner at the top while it loads');
      // Let the fling finish (the spinner keeps the test from settling).
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final before = tester.getBottomLeft(find.text('Message 30')).dy;

      // The page overlaps by one (m30), which shows once.
      older.complete(page(range(25, 30), hasMore: false));
      await settle(tester);
      expect(find.byType(CircularProgressIndicator, skipOffstage: false), findsNothing);
      expect(tester.getBottomLeft(find.text('Message 30')).dy, before, reason: 'what the user was reading stays put');
      expect(find.text('Message 30'), findsOneWidget);
      await scrollToTop(tester, () => false);
      expect(find.text('Message 25'), findsOneWidget);
      expect(olderCalls(api), hasLength(1), reason: 'has_more false: nothing more to load');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('nothing older is fetched when has_more is false or missing', (tester) async {
      for (final hasMore in [null, false]) {
        final api = FakeApi({
          'GET /v1/conversations/c1': (Call call) => page(range(1, 3), hasMore: hasMore),
          'POST /v1/conversations/c1/read': null,
        });
        final client = await tester.runAsync(api.createClient);
        await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4))));
        await settle(tester);
        await scrollToTop(tester, () => false);
        await tester.pump(const Duration(seconds: 4));
        await settle(tester);
        expect(olderCalls(api), isEmpty, reason: 'has_more $hasMore');
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a server that ignores before (latest page again) is asked once', (tester) async {
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) => page(range(1, 3), hasMore: true),
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      await settle(tester);
      await settle(tester);
      await scrollToTop(tester, () => false);
      await settle(tester);
      expect(olderCalls(api), hasLength(1));
      expect(find.text('Message 1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failed older page shows a retry at the top', (tester) async {
      tall(tester);
      var fail = true;
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) {
          if (call.query['before'] == null) return page(range(5, 7), hasMore: true);
          if (fail) return http.Response('{"error":"Couldn\'t load older messages"}', 400);
          return page(range(3, 4), hasMore: false);
        },
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
      // A thread this short shows its top already, so the older page loads straight away.
      await settle(tester);
      await settle(tester);
      expect(olderCalls(api), hasLength(1));
      expect(find.text('Couldn\'t load older messages'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await scrollToTop(tester, () => false);
      await settle(tester);
      expect(olderCalls(api), hasLength(1), reason: 'no retries on its own');

      fail = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(olderCalls(api), hasLength(2));
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Message 3'), findsOneWidget);
      expect(find.text('Message 7'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('polls and full reloads keep the older messages loaded', (tester) async {
      tall(tester);
      var latest = range(3, 5);
      final api = FakeApi({
        'GET /v1/conversations/c1': (Call call) {
          final q = call.query;
          if (q['before'] != null) return page(range(1, 2), hasMore: false, status: 'closed');
          if (q['since'] != null) return page(q['since'] == rawAt(5) ? range(6, 6) : const [], status: 'closed');
          // The latest page, cut short so the first older page falls off it.
          return page(latest, hasMore: true, status: 'closed');
        },
        'POST /v1/conversations/c1/messages': (Call call) => {'message': numbered(8)},
        'POST /v1/conversations/c1/read': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4))));
      await settle(tester);
      await settle(tester);
      expect(olderCalls(api), hasLength(1));
      expect(find.text('Message 1'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
      expect(find.text('Message 6'), findsOneWidget, reason: 'the poll adds the new message');
      expect(find.text('Message 1'), findsOneWidget, reason: 'and keeps the older ones');
      expect(find.text('Message 2'), findsOneWidget);

      // Sending reopens the closed conversation and reloads the latest page in full.
      latest = range(4, 8);
      await tester.enterText(find.byType(TextField), 'Message 8');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await settle(tester);
      await settle(tester);
      expect(api.called('GET', '/v1/conversations/c1').where((c) => c.query.isEmpty), hasLength(2), reason: 'a full reload');
      for (var n = 1; n <= 8; n++) {
        expect(find.text('Message $n'), findsOneWidget, reason: 'message $n');
      }
      expect(olderCalls(api), hasLength(1), reason: 'the reload doesn\'t offer the pages already loaded again');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
