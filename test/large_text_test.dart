import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/engagement/changelog_screen.dart' show ChangelogCard;
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/content_views.dart' as chat show CarouselView;
import 'package:agent44/src/ui/messenger/chatbox/header.dart' show OnlinePill, TeamCard;
import 'package:agent44/src/ui/messenger/messenger_style.dart' show MessengerTitleBar;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

// Large text sizes: iOS's accessibility sizes start at 1.65×, Android goes to 2×. At
// either, on the smallest phone, nothing may overflow or clip its text.
const _scales = [1.65, 2.0];
const _phone = Size(320, 640);
const _tablet = Size(834, 1112);
const _longVersion = '2026.11.22-beta.3+build.4815162342';

Map<String, Object?> _entry(String id, String title, {String? version, List<String> labels = const ['new', 'improved', 'fixed']}) => {
  'id': id,
  'title': title,
  'excerpt': 'Switch to dark mode in Settings, or follow the system.',
  'labels': labels,
  'version': version,
  'published_at': '2026-11-01T09:00:00Z',
  'url': 'https://akmi.agent44.ai/changelog/$id',
  'doc': null,
};

Map<String, Object?> _routes() => {
  'GET /v1/messenger': {
    ...messengerJson,
    'team': {
      'online': true,
      'reply_time': 'minutes',
      'expected_reply': 'Usually replies in a few minutes',
      'avatars': [
        {'name': 'Priya', 'avatar_url': null},
      ],
    },
  },
  'GET /v1/conversations': {
    'conversations': [conversationJson(unread: true)],
  },
  'GET /v1/posts': {
    'posts': [
      {'id': 'p1', 'title': 'We\'re hiring', 'excerpt': 'Come build agent44 with us.', 'published_at': '2026-11-10T09:00:00Z'},
    ],
    'media_base': null,
    'media_prefix': null,
  },
  'GET /v1/changelog': {
    'entries': [
      _entry('e1', 'Dark mode is here', version: _longVersion),
      _entry('e2', 'Faster search', version: '2.0.9', labels: ['improved']),
    ],
    'next_before': null,
  },
  'GET /v1/help': {
    'name': 'Akmi Help',
    'search_placeholder': 'Search for help',
    'ai_answers': false,
    'tabs': [
      {'id': 't1', 'name': 'Documentation'},
      {'id': 't2', 'name': 'API reference'},
      {'id': 't3', 'name': 'Billing'},
    ],
  },
  'GET /v1/help/collections': {
    'collections': [
      {'id': 'col1', 'tab_id': 't1', 'parent_id': null, 'name': 'Billing', 'description': 'Plans and refunds', 'article_count': 3},
    ],
  },
  'GET /v1/help/articles': (Call call) => {
    'articles': [
      {'id': 'abc123def4', 'title': 'Get a refund', 'tab_id': 't1', 'collection_id': 'col1', 'featured': true, 'url': 'https://x'},
    ],
  },
};

/// A [size] screen at [scale]× text.
void _screen(WidgetTester tester, Size size, double scale) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

/// No overflow was reported, and no text on screen is cut short vertically by a box
/// shorter than its lines.
void _expectFits(WidgetTester tester, String where) {
  expect(tester.takeException(), isNull, reason: '$where: nothing overflows');
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    if (!paragraph.hasSize || !paragraph.attached) continue;
    final needed = paragraph.getMinIntrinsicHeight(paragraph.size.width);
    expect(
      paragraph.size.height,
      greaterThanOrEqualTo(needed - 0.5),
      reason: '$where: "${paragraph.text.toPlainText()}" is ${paragraph.size.height} high but needs $needed',
    );
  }
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(Semantics), matching: find.text(label)).last);
  await _settle(tester);
}

void main() {
  for (final scale in _scales) {
    group('at $scale× text', () {
      testWidgets('the messenger\'s tabs fit a 320pt phone', (tester) async {
        _screen(tester, _phone, scale);
        final client = await tester.runAsync(FakeApi(_routes()).createClient);
        await tester.pumpWidget(harness(client!, const MessengerScreen()));
        await _settle(tester);
        expect(find.textContaining('Hi there!'), findsOneWidget);
        _expectFits(tester, 'Home');
        await tester.scrollUntilVisible(find.text('Latest updates'), 300, scrollable: find.byType(Scrollable).first);
        _expectFits(tester, 'Home, scrolled');

        await _openTab(tester, 'Messages');
        expect(find.text('Akmi support'), findsOneWidget);
        _expectFits(tester, 'Messages');

        await _openTab(tester, 'Help');
        expect(find.text('API reference'), findsOneWidget);
        _expectFits(tester, 'Help');

        await _openTab(tester, 'Updates');
        expect(find.byType(ChangelogCard), findsOneWidget);
        _expectFits(tester, 'Updates');
      });

      testWidgets('the messenger\'s rail fits a tablet', (tester) async {
        _screen(tester, _tablet, scale);
        final client = await tester.runAsync(FakeApi(_routes()).createClient);
        await tester.pumpWidget(harness(client!, const MessengerScreen()));
        await _settle(tester);
        expect(find.byType(NavigationRail), findsNothing, reason: 'the SDK draws its own rail');
        _expectFits(tester, 'tablet home');
        for (final tab in ['Messages', 'Help', 'Updates']) {
          await _openTab(tester, tab);
          _expectFits(tester, 'tablet $tab');
        }
      });

      testWidgets('the chat\'s header fits a 320pt phone', (tester) async {
        _screen(tester, _phone, scale);
        final client = await tester.runAsync(FakeApi(_routes()).createClient);
        await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
        await _settle(tester);
        expect(find.byType(TeamCard), findsOneWidget);
        expect(find.byType(OnlinePill), findsOneWidget);
        _expectFits(tester, 'chat');
      });

      testWidgets('a carousel in the chat fits its cards\' text and buttons', (tester) async {
        _screen(tester, _phone, scale);
        const actions = [
          CarouselAction(label: 'Choose', url: 'https://example.com/a'),
          CarouselAction(label: 'Compare', url: 'https://example.com/b'),
        ];
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: chat.CarouselView(
                carousel: CarouselContent(
                  text: 'Our plans',
                  targets: [
                    CarouselTarget(title: 'Starter', description: 'For one person, with every feature', actions: actions),
                    CarouselTarget(title: 'Pro', description: 'For teams', actions: actions),
                  ],
                ),
              ),
            ),
          ),
        );
        _expectFits(tester, 'carousel');
        expect(find.text('Compare'), findsNWidgets(2));
      });

      testWidgets('the help center fits a 320pt phone', (tester) async {
        _screen(tester, _phone, scale);
        final client = await tester.runAsync(FakeApi(_routes()).createClient);
        await tester.pumpWidget(harness(client!, const HelpCenterScreen()));
        await _settle(tester);
        expect(find.text('Documentation'), findsOneWidget);
        expect(find.byType(MessengerTitleBar), findsOneWidget);
        _expectFits(tester, 'help center');
      });

      testWidgets('the changelog fits a 320pt phone', (tester) async {
        _screen(tester, _phone, scale);
        final client = await tester.runAsync(FakeApi(_routes()).createClient);
        await tester.pumpWidget(harness(client!, const ChangelogScreen()));
        await _settle(tester);
        expect(find.textContaining(_longVersion), findsOneWidget);
        _expectFits(tester, 'changelog');
        await tester.scrollUntilVisible(find.text('Faster search'), 300, scrollable: find.byType(Scrollable).first);
        _expectFits(tester, 'changelog, scrolled');
      });
    });
  }

  testWidgets('a changelog card with a long version wraps it on a 320pt phone', (tester) async {
    _screen(tester, _phone, 1);
    final client = await tester.runAsync(FakeApi(const {}).createClient);
    await tester.pumpWidget(
      harness(
        client!,
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ChangelogCard(
                entry: ChangelogEntry.fromJson(_entry('e1', 'Dark mode is here', version: _longVersion))!,
                media: const MediaResolver(),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining(_longVersion), findsOneWidget);
    _expectFits(tester, 'changelog card');
  });

  testWidgets('the rail\'s tiles grow with the text, past 2×', (tester) async {
    _screen(tester, _tablet, 3);
    final client = await tester.runAsync(FakeApi(_routes()).createClient);
    await tester.pumpWidget(harness(client!, const MessengerScreen()));
    await _settle(tester);
    _expectFits(tester, 'tablet home at 3×');
    final tile = find.ancestor(of: find.text('Messages'), matching: find.byType(InkWell)).first;
    expect(tester.getSize(tile).height, greaterThan(58));
  });

  testWidgets('the unread badge keeps its size at 2×, inside the rail\'s tile', (tester) async {
    _screen(tester, _tablet, 2);
    final client = await tester.runAsync(FakeApi(_routes()).createClient);
    await tester.pumpWidget(harness(client!, const MessengerScreen()));
    await _settle(tester);
    final badge = find.byType(Badge);
    expect(find.descendant(of: badge, matching: find.text('1')), findsOneWidget);
    final tile = tester.getRect(find.ancestor(of: badge, matching: find.byType(InkWell)).first);
    final label = tester.getRect(find.descendant(of: badge, matching: find.text('1')));
    expect(label.top, greaterThanOrEqualTo(tile.top), reason: 'not cut off by the tile');
    expect(label.height, lessThan(20), reason: 'the count isn\'t scaled with the text');
  });

  testWidgets('at 1×, the boxes keep their size', (tester) async {
    _screen(tester, _tablet, 1);
    final rail = await tester.runAsync(FakeApi(_routes()).createClient);
    await tester.pumpWidget(harness(rail!, const MessengerScreen()));
    await _settle(tester);
    final tile = find.ancestor(of: find.text('Messages'), matching: find.byType(InkWell)).first;
    expect(tester.getSize(tile), const Size(72, 58), reason: 'a rail tile');
    await tester.pumpWidget(const SizedBox());

    _screen(tester, const Size(390, 844), 1);
    final client = await tester.runAsync(FakeApi(_routes()).createClient);
    await tester.pumpWidget(harness(client!, const HelpCenterScreen()));
    await _settle(tester);
    expect(tester.getSize(find.byType(MessengerTitleBar)).height, 12 + 44, reason: 'the title bar');
    final chip = find.ancestor(of: find.text('API reference'), matching: find.byType(InkWell)).first;
    expect(tester.getSize(chip).height, 36, reason: 'a tab chip');
    final target = find.ancestor(of: chip, matching: find.byType(GestureDetector)).first;
    expect(tester.getSize(target).height, 44, reason: 'a tab chip\'s tap area');

    await tester.pumpWidget(harness(client, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await _settle(tester);
    expect(tester.getSize(find.byType(OnlinePill)).height, 24, reason: 'the Online pill');

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: chat.CarouselView(
              carousel: CarouselContent(
                text: 'Our plans',
                targets: [CarouselTarget(title: 'Pro', description: 'For teams')],
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(SingleChildScrollView)).height, 150, reason: 'a carousel without images');
  });
}
