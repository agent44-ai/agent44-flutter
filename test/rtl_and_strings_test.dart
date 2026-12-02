import 'dart:convert';
import 'dart:io';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show shortTime;
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart' show MessageBubble;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

/// [child] as an SDK screen in a MaterialApp laid out in [direction] (every route,
/// not only the first).
Widget directed(
  Agent44Client client,
  Widget child, {
  TextDirection direction = TextDirection.rtl,
  Agent44Strings strings = const Agent44Strings(),
}) => MaterialApp(
  builder: (context, navigator) => Directionality(textDirection: direction, child: navigator!),
  home: Agent44Scope(client: client, strings: strings, child: child),
);

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

String _ago(Duration ago) {
  final t = DateTime.now().toUtc().subtract(ago).toIso8601String();
  return t.endsWith('Z') ? '${t.substring(0, t.length - 1)}+00:00' : t;
}

/// The decoration of the bubble that holds [text].
BoxDecoration bubbleOf(WidgetTester tester, String text) =>
    tester
            .widget<Container>(
              find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null)).first,
            )
            .decoration!
        as BoxDecoration;

const french = Agent44Strings(
  justNow: 'maintenant',
  minutesAgo: '{n} min',
  hoursAgo: '{n} h',
  yesterday: 'Hier',
  monthsShort: ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'],
  dayMonthYear: '{day} {month} {year}',
  ratingStar: '{n} sur {total}',
  playVideo: 'Lire la vidéo {provider}',
  gif: 'Image animée',
  citation: 'source {n}',
  citationWithTitle: 'Source {n} : {title}',
);

void main() {
  group('Strings', () {
    final now = DateTime(2026, 11, 21, 12);

    test('shortTime keeps its English output by default', () {
      const en = Agent44Strings();
      expect(shortTime(DateTime(2026, 11, 21, 11, 59, 30), en, now: now), 'now');
      expect(shortTime(DateTime(2026, 11, 21, 11, 55), en, now: now), '5m');
      expect(shortTime(DateTime(2026, 11, 21, 9), en, now: now), '3h');
      expect(shortTime(DateTime(2026, 11, 20, 20), en, now: now), 'Yesterday');
      expect(shortTime(DateTime(2026, 3, 12), en, now: now), '12 Mar');
      expect(shortTime(DateTime(2025, 12, 1), en, now: now), '1 Dec 2025');
    });

    test('shortTime uses the app\'s strings', () {
      expect(shortTime(DateTime(2026, 11, 21, 11, 59, 30), french, now: now), 'maintenant');
      expect(shortTime(DateTime(2026, 11, 21, 11, 55), french, now: now), '5 min');
      expect(shortTime(DateTime(2026, 11, 21, 9), french, now: now), '3 h');
      expect(shortTime(DateTime(2026, 11, 20, 20), french, now: now), 'Hier');
      expect(shortTime(DateTime(2026, 2, 3), french, now: now), '3 févr.');
      expect(shortTime(DateTime(2025, 8, 15), french, now: now), '15 août 2025');
    });

    test('the labels with values', () {
      const en = Agent44Strings();
      expect(en.ratingStarLabel(3), '3 of 5');
      expect(en.playVideoLabel('Vimeo'), 'Play Vimeo video');
      expect(en.citationLabel(2), 'source 2');
      expect(en.citationLabel(2, title: 'Refunds'), 'Source 2: Refunds');
      expect(french.ratingStarLabel(4), '4 sur 5');
      expect(french.citationLabel(1, title: 'Remboursements'), 'Source 1 : Remboursements');
      // A short months list falls back to English rather than throwing.
      expect(const Agent44Strings(monthsShort: ['a']).monthShort(5), 'May');
    });

    testWidgets('the rating stars, the conversation list and video embeds use the app\'s strings', (tester) async {
      final api = FakeApi({
        'GET /v1/conversations/c1': {
          'conversation': conversationJson(status: 'closed', ratingRequested: true),
          'messages': [messageJson('m1', 'teammate', 'All sorted!')],
        },
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        directed(
          client!,
          const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1)),
          direction: TextDirection.ltr,
          strings: french,
        ),
      );
      await settle(tester);
      expect(find.byTooltip('5 sur 5'), findsOneWidget);
      expect(find.byTooltip('5 of 5'), findsNothing);

      final doc = Doc.fromJson(jsonDecode(File('test/fixtures/every_node.json').readAsStringSync()));
      await tester.pumpWidget(
        directed(
          client,
          Scaffold(
            body: SingleChildScrollView(child: DocView(doc: doc)),
          ),
          direction: TextDirection.ltr,
          strings: french,
        ),
      );
      expect(find.bySemanticsLabel('Lire la vidéo YouTube'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Right to left', () {
    Future<Agent44Client> chat(WidgetTester tester, {TextDirection direction = TextDirection.rtl}) async {
      final api = FakeApi({
        'GET /v1/messenger': messengerJson,
        'GET /v1/conversations/c1': {
          'conversation': conversationJson(),
          'messages': [
            messageJson('m1', 'user', 'Hello', at: _ago(const Duration(minutes: 3))),
            messageJson('m2', 'teammate', 'Hi!', at: _ago(const Duration(minutes: 2))),
            messageJson('m3', 'teammate', 'How can I help?', at: _ago(const Duration(minutes: 1))),
          ],
        },
        'POST /v1/conversations/c1/read': null,
      });
      final client = (await tester.runAsync(api.createClient))!;
      await tester.pumpWidget(
        directed(
          client,
          const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1)),
          direction: direction,
        ),
      );
      await settle(tester);
      return client;
    }

    testWidgets('the user\'s bubbles sit on the left, the team\'s on the right under the speaker\'s face and name', (tester) async {
      await chat(tester);
      final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final mine = tester.getRect(find.text('Hello'));
      final theirs = tester.getRect(find.text('How can I help?'));
      expect(mine.center.dx, lessThan(width / 2), reason: 'the user\'s bubble is at the end, the left');
      expect(theirs.center.dx, greaterThan(width / 2), reason: 'the team\'s bubble is at the start, the right');
      final name = tester.getRect(find.text('Priya'));
      final face = tester.getRect(find.text('P'));
      expect(face.center.dx, greaterThan(name.right), reason: 'the face comes first, on the right');
      expect(face.right, greaterThan(theirs.right), reason: 'in line with the bubble\'s right edge');
      expect(name.bottom, lessThan(theirs.top), reason: 'the name is over the bubbles');

      // The tails are on the speaker's side: the user's bottom left, the team's top right
      // (under the name), and bottom right while the group goes on.
      final userCorners = bubbleOf(tester, 'Hello').borderRadius!.resolve(TextDirection.rtl);
      expect(userCorners.bottomLeft, const Radius.circular(6));
      expect(userCorners.bottomRight, const Radius.circular(20));
      final firstTeam = bubbleOf(tester, 'Hi!').borderRadius!.resolve(TextDirection.rtl);
      expect(firstTeam.topRight, const Radius.circular(6));
      expect(firstTeam.bottomRight, const Radius.circular(6), reason: 'the group goes on');
      final lastTeam = bubbleOf(tester, 'How can I help?').borderRadius!.resolve(TextDirection.rtl);
      expect(lastTeam.topRight, const Radius.circular(6));
      expect(lastTeam.bottomRight, const Radius.circular(20), reason: 'it ends the group');
      expect(lastTeam.topLeft, const Radius.circular(20));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('left to right is unchanged: the user\'s bubbles on the right', (tester) async {
      await chat(tester, direction: TextDirection.ltr);
      final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(tester.getCenter(find.text('Hello')).dx, greaterThan(width / 2));
      expect(tester.getCenter(find.text('How can I help?')).dx, lessThan(width / 2));
      expect(tester.getCenter(find.text('P')).dx, lessThan(tester.getRect(find.text('How can I help?')).left));
      final corners = bubbleOf(tester, 'Hello').borderRadius!.resolve(TextDirection.ltr);
      expect(corners, MessageBubble.radius(mine: true, first: true));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Ask AI puts the question on the left and the sources\' numbers on the right', (tester) async {
      final api = FakeApi({
        'POST /v1/help/ask': [
          {
            'sources': [
              {'n': 1, 'articleId': 'u1', 'publicId': 'abc123def4', 'title': 'Get a refund', 'href': 'https://x/a', 'heading': null},
            ],
          },
          {'delta': 'Open **Settings** and tap Refund [1].'},
          {'done': true, 'answerId': 'a1', 'answered': true},
        ],
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(directed(client!, const AskAiScreen()));
      await tester.enterText(find.byType(TextField), 'How do I get a refund?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final question = tester.getRect(find.text('How do I get a refund?'));
      expect(question.center.dx, lessThan(width / 2), reason: 'the question is at the end, the left');
      expect(question.left, lessThan(48), reason: 'its 48px gap is at the start, the right');
      expect(
        tester.getCenter(find.text('1').last).dx,
        greaterThan(tester.getRect(find.text('Get a refund')).right),
        reason: 'the source\'s number leads, on the right',
      );
      expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Source 1: Get a refund'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Map<String, Object?> homeRoutes() => {
      'GET /v1/messenger': messengerJson,
      'GET /v1/conversations': {
        'conversations': [conversationJson(unread: true)],
      },
      'GET /v1/posts': {'posts': <Object>[], 'media_base': null, 'media_prefix': null},
      'GET /v1/changelog': {
        'entries': [
          {'id': 'e1', 'title': 'Dark mode is here', 'published_at': '2026-11-17T10:00:00Z', 'labels': <Object>[]},
        ],
        'next_before': null,
      },
    };

    Future<void> pumpHome(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = await tester.runAsync(FakeApi(homeRoutes()).createClient);
      await tester.pumpWidget(directed(client!, const MessengerScreen()));
      await settle(tester);
    }

    testWidgets('the phone home mirrors, without overflowing', (tester) async {
      await pumpHome(tester, const Size(390, 1400));
      final greeting = tester.getRect(find.textContaining('Hi there!'));
      final title = tester.getRect(find.text('Latest updates'));
      expect(greeting.right, greaterThan(390 - 40), reason: 'the greeting starts on the right');
      expect(title.right, greaterThan(390 - 40), reason: 'section titles start on the right');
      expect(
        tester.getCenter(find.text('Home')).dx,
        greaterThan(tester.getCenter(find.text('Messages')).dx),
        reason: 'the tabs run right to left',
      );
      // The logo isn't mirrored: the mark stays left of "agent44", after "Powered by".
      final mark = find.byWidgetPredicate((w) => w is CustomPaint && w.size == const Size(16, 16));
      expect(tester.getCenter(mark).dx, lessThan(tester.getRect(find.text('agent44')).left));
      expect(tester.getRect(find.text('agent44')).right, lessThan(tester.getRect(find.text('Powered by')).left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the tablet home mirrors: the rail on the right, the first column on the right', (tester) async {
      await pumpHome(tester, const Size(1024, 768));
      final home = tester.getRect(find.text('Home'));
      final greeting = tester.getRect(find.textContaining('Hi there!'));
      expect(home.left, greaterThan(greeting.right), reason: 'the rail is at the start, the right');
      final recent = tester.getRect(find.text('Recent message'));
      final updates = tester.getRect(find.text('Latest updates'));
      expect(updates.right, lessThan(recent.left), reason: 'the second column is on the left');
      expect(tester.takeException(), isNull);
    });
  });
}
