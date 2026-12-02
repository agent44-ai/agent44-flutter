import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show EmptyView, ErrorView, LoadingView;
import 'package:agent44/src/ui/engagement/changelog_screen.dart' show ChangelogCard, LabelPill, MainImage;
import 'package:agent44/src/ui/glyphs.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

Map<String, Object?> paragraph(List<Map<String, Object?>> content) => {
  'type': 'doc',
  'content': [
    {'type': 'paragraph', 'content': content},
  ],
};

Map<String, Object?> text(String text, {String? href}) => {
  'type': 'text',
  'text': text,
  if (href != null)
    'marks': [
      {
        'type': 'link',
        'attrs': {'href': href},
      },
    ],
};

Map<String, Object?> entryJson(
  String id,
  String title, {
  List<String> labels = const ['new'],
  String? version,
  String? excerpt,
  Map<String, Object?>? doc,
}) => {
  'id': id,
  'title': title,
  'excerpt': excerpt,
  'labels': labels,
  'version': version,
  'published_at': '2026-11-01T09:00:00Z',
  'url': 'https://akmi.agent44.ai/changelog/$id',
  'doc': doc,
};

/// A minimal help article, for following a link out of a post or update.
const articleRoutes = <String, Object?>{
  'GET /v1/help/articles/abc123def4': {
    'id': 'abc123def4',
    'title': 'Get a refund',
    'excerpt': null,
    'tab_id': 't1',
    'collection_id': null,
    'featured': false,
    'updated_at': '2026-11-01T00:00:00Z',
    'url': 'https://akmi.agent44.ai/help-center/articles/abc123def4-get-a-refund',
    'author': null,
    'headings': <Object>[],
    'doc': {
      'type': 'doc',
      'content': [
        {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': 'Refunds take five days.'},
          ],
        },
      ],
    },
  },
  'POST /v1/help/events': null,
};

/// Taps the link span reading [label].
void tapLink(WidgetTester tester, String label) {
  TapGestureRecognizer? link;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text == label) link = span.recognizer as TapGestureRecognizer?;
      return link == null;
    });
  }
  expect(link, isNotNull, reason: 'a link reading "$label"');
  link!.onTap!();
}

void main() {
  group('PostScreen', () {
    testWidgets('shows the post and records that it was seen', (tester) async {
      final api = FakeApi({
        'GET /v1/posts/p1': {
          'id': 'p1',
          'title': 'Dark mode is here',
          'excerpt': 'Easier on the eyes.',
          'display': 'full',
          'published_at': '2026-11-01T09:00:00Z',
          'doc': paragraph([text('Turn it on in '), text('Settings', href: '/help-center/articles/abc123def4-refunds')]),
        },
        'POST /v1/prompts/p1/events': null,
        ...articleRoutes,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const PostScreen(postId: 'p1')));
      await settle(tester);

      expect(find.text('Latest news'), findsOneWidget);
      expect(find.text('Dark mode is here'), findsOneWidget);
      expect(find.byType(DocView), findsOneWidget);
      expect(find.text('Easier on the eyes.'), findsNothing, reason: 'the body replaces the excerpt');
      expect(api.called('GET', '/v1/posts/p1').single.query, containsPair('platform', 'ios'));
      expect(api.called('POST', '/v1/prompts/p1/events').map((c) => c.body), [
        {'type': 'shown', 'app_version': '4.2.1'},
        {'type': 'clicked', 'app_version': '4.2.1'},
      ], reason: 'seen and opened, for analytics');

      tapLink(tester, 'Settings');
      await settle(tester);
      expect(find.byType(ArticleScreen), findsOneWidget, reason: 'help center links open the article natively');
      expect(api.called('GET', '/v1/help/articles/abc123def4'), hasLength(1));
    });

    testWidgets('falls back to the excerpt without a body', (tester) async {
      final api = FakeApi({
        'GET /v1/posts/p2': {
          'id': 'p2',
          'title': 'Price changes',
          'excerpt': 'Plans change on December 1.',
          'display': 'snippet',
          'published_at': '2026-11-01T09:00:00Z',
          'doc': null,
        },
        'POST /v1/prompts/p2/events': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const PostScreen(postId: 'p2')));
      await settle(tester);
      expect(find.text('Price changes'), findsOneWidget);
      expect(find.text('Plans change on December 1.'), findsOneWidget);
      expect(find.byType(DocView), findsNothing);
    });

    testWidgets('a post that fails to load can be retried', (tester) async {
      var attempts = 0;
      final api = FakeApi({
        'GET /v1/posts/p3': (Call call) => ++attempts == 1
            ? http.Response('{"error":"Post not found"}', 404)
            : {'id': 'p3', 'title': 'Back again', 'published_at': '2026-11-01T09:00:00Z'},
        'POST /v1/prompts/p3/events': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const PostScreen(postId: 'p3')));
      await settle(tester);
      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Post not found'), findsOneWidget);
      expect(api.called('POST', '/v1/prompts/p3/events'), isEmpty, reason: 'nothing was shown');

      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Back again'), findsOneWidget);
      expect(api.called('POST', '/v1/prompts/p3/events'), hasLength(2));
    });

    testWidgets('a response without an id is treated as missing', (tester) async {
      final api = FakeApi({
        'GET /v1/posts/gone': {'title': 'No id'},
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const PostScreen(postId: 'gone')));
      await settle(tester);
      expect(find.text('Post not found'), findsOneWidget);
      expect(find.text('No id'), findsNothing);
    });
  });

  group('ChangelogScreen', () {
    // Two pages: the first points at the second, which is the last.
    Object? pages(Call call) => switch (call.query['before']) {
      null => {
        'entries': [
          entryJson('e1', 'Dark mode', labels: ['new', 'improved'], version: '2.1.0', doc: paragraph([text('Toggle it in Settings.')])),
          entryJson('e2', 'Faster search', labels: ['improved'], excerpt: 'Results in half the time.'),
        ],
        'next_before': 'cursor-2',
      },
      'cursor-2' => {
        'entries': [
          entryJson('e3', 'Crash on launch', labels: ['fixed']),
        ],
        'next_before': null,
      },
      _ => http.Response('{"error":"Bad cursor"}', 400),
    };

    testWidgets('lists updates with labels, version and body', (tester) async {
      final api = FakeApi({'GET /v1/changelog': pages});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);

      expect(find.text('Latest updates'), findsOneWidget);
      expect(find.widgetWithText(ChangelogCard, 'Dark mode'), findsOneWidget, reason: 'the newest update gets the large card');
      expect(find.text('Toggle it in Settings.'), findsOneWidget, reason: 'the body summarises an update without an excerpt');
      expect(find.text('Earlier'), findsOneWidget);
      expect(find.text('Faster search'), findsOneWidget);
      expect(find.text('Results in half the time.'), findsNothing, reason: 'earlier updates show their title and date');
      expect(find.textContaining('2.1.0'), findsOneWidget);
      final labels = tester.widgetList<LabelPill>(find.byType(LabelPill)).map((p) => p.kind);
      expect(labels, ['new', 'improved']);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Improved'), findsOneWidget);

      final first = api.called('GET', '/v1/changelog').first.query;
      expect(first, isNot(contains('before')));
      expect(first, containsPair('platform', 'ios'));
      expect(find.text('Load more'), findsNothing, reason: 'there is no button: the next page loads by itself');
    });

    testWidgets('the next page loads by itself once the end is in reach, and appends', (tester) async {
      final api = FakeApi({'GET /v1/changelog': pages});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);

      final calls = api.called('GET', '/v1/changelog').toList();
      expect(calls, hasLength(2), reason: 'a first page shorter than the screen asks for the next');
      expect(calls.last.query['before'], 'cursor-2');
      expect(find.text('Dark mode'), findsOneWidget, reason: 'the first page stays');
      expect(find.text('Crash on launch'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the last page has no cursor, so no spinner');
    });

    testWidgets('a loading changelog shows only a spinner, without the title bar', (tester) async {
      final api = FakeApi({'GET /v1/changelog': pages});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      expect(find.byType(LoadingView), findsOneWidget);
      expect(find.text('Latest updates'), findsNothing);
      await settle(tester);
      expect(find.text('Latest updates'), findsOneWidget);
    });

    testWidgets('pull to refresh starts over from the newest', (tester) async {
      final api = FakeApi({'GET /v1/changelog': pages});
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      expect(find.text('Crash on launch'), findsOneWidget);

      await tester.fling(find.text('Dark mode'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      final calls = api.called('GET', '/v1/changelog').toList();
      expect(calls[2].query, isNot(contains('before')), reason: 'a refresh ignores the cursor');
      expect(calls.where((c) => c.query['before'] == null), hasLength(2));
      expect(find.text('Faster search'), findsOneWidget);
      expect(find.text('Dark mode'), findsOneWidget, reason: 'the list is replaced, not appended to');
    });

    testWidgets('a failed first load shows the error and retries from the start', (tester) async {
      var attempts = 0;
      final api = FakeApi({
        'GET /v1/changelog': (Call call) => ++attempts == 1 ? http.Response('{"error":"Changelog is off"}', 403) : pages(call),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Changelog is off'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Dark mode'), findsOneWidget);
      expect(api.called('GET', '/v1/changelog').elementAt(1).query, isNot(contains('before')));
    });

    testWidgets('a failed next page keeps what is loaded, says why and can be tried again', (tester) async {
      var failNext = true;
      final api = FakeApi({
        'GET /v1/changelog': (Call call) {
          if (call.query['before'] != null && failNext) {
            failNext = false;
            return http.Response('{"error":"Try later"}', 409);
          }
          return pages(call);
        },
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      expect(find.text('Faster search'), findsOneWidget, reason: 'the first page stays');
      expect(find.text('Crash on launch'), findsNothing);
      expect(find.byType(ErrorView), findsNothing, reason: 'the list isn\'t replaced');
      expect(find.text('Try later'), findsOneWidget, reason: 'the failure is shown at the end of the list');
      expect(find.text('Load more'), findsNothing);
      final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Try again'));
      expect(button.onPressed, isNotNull);

      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(api.called('GET', '/v1/changelog').last.query['before'], 'cursor-2');
      expect(find.text('Crash on launch'), findsOneWidget);
      expect(find.text('Try later'), findsNothing, reason: 'a retry that works clears the error');
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a failed refresh keeps the list and says why in a snack bar', (tester) async {
      var failRefresh = false;
      final api = FakeApi({
        'GET /v1/changelog': (Call call) {
          if (call.query['before'] == null && failRefresh) {
            failRefresh = false;
            return http.Response('{"error":"Changelog is busy"}', 409);
          }
          return pages(call);
        },
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      expect(find.text('Crash on launch'), findsOneWidget);

      failRefresh = true;
      await tester.fling(find.text('Dark mode'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(api.called('GET', '/v1/changelog'), hasLength(3));
      expect(find.text('Crash on launch'), findsOneWidget, reason: 'what was loaded stays');
      expect(find.byType(ErrorView), findsNothing);
      expect(find.widgetWithText(SnackBar, 'Changelog is busy'), findsOneWidget);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Try again'));
      await settle(tester);
      final calls = api.called('GET', '/v1/changelog').toList();
      expect(calls[3].query, isNot(contains('before')), reason: 'the retry refreshes');
      expect(calls, hasLength(5), reason: 'the short newest page then asks for the next by itself');
      expect(calls.last.query['before'], 'cursor-2');
      expect(find.text('Dark mode'), findsOneWidget, reason: 'the list is replaced, not appended to');
      expect(find.text('Crash on launch'), findsOneWidget);
    });

    testWidgets('an empty changelog says there are no updates yet', (tester) async {
      final api = FakeApi({
        'GET /v1/changelog': {'entries': <Object>[], 'next_before': null},
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == Glyphs.megaphone), findsOneWidget);
      expect(find.text('No updates yet'), findsOneWidget);
      expect(find.text('No articles match'), findsNothing, reason: 'that is the help center\'s');
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('the empty changelog\'s text is the app\'s', (tester) async {
      final api = FakeApi({
        'GET /v1/changelog': {'entries': <Object>[], 'next_before': null},
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(
        MaterialApp(
          home: Agent44Scope(
            client: client!,
            strings: const Agent44Strings(changelogEmpty: 'Pas encore de nouveautés'),
            child: const ChangelogScreen(),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('Pas encore de nouveautés'), findsOneWidget);
      expect(find.text('No updates yet'), findsNothing);
    });

    testWidgets('an update opens on its own screen, where its help center link opens the article', (tester) async {
      final refunds = entryJson(
        'e1',
        'Refunds',
        doc: paragraph([text('See '), text('the refund guide', href: '/help-center/articles/abc123def4-x')]),
      );
      final api = FakeApi({
        'GET /v1/changelog': {
          'entries': [refunds],
        },
        'GET /v1/changelog/e1': refunds,
        ...articleRoutes,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogScreen()));
      await settle(tester);
      await tester.tap(find.text('Refunds'));
      await settle(tester);
      expect(find.byType(ChangelogEntryScreen), findsOneWidget);
      tapLink(tester, 'the refund guide');
      await settle(tester);
      expect(find.byType(ArticleScreen), findsOneWidget);
    });
  });

  group('ChangelogEntryScreen', () {
    testWidgets('shows one update by id', (tester) async {
      final api = FakeApi({
        'GET /v1/changelog/e9': entryJson(
          'e9',
          'Widgets',
          labels: ['new'],
          version: '3.0.0',
          doc: paragraph([text('Add one to your home screen.')]),
        ),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogEntryScreen(entryId: 'e9')));
      await settle(tester);
      expect(find.text('What\'s new'), findsOneWidget);
      expect(find.text('Widgets'), findsOneWidget);
      expect(find.text('Add one to your home screen.'), findsOneWidget);
      expect(find.textContaining('3.0.0'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(api.called('GET', '/v1/changelog/e9').single.query, containsPair('app_version', '4.2.1'));
      expect(find.byType(MainImage), findsNothing, reason: 'no main image, no box');
    });

    testWidgets('shows the main image above the title and reports the update seen and opened', (tester) async {
      final api = FakeApi({
        'GET /v1/changelog/e10': {
          ...entryJson('e10', 'Dark mode'),
          'image': 'https://akmi.agent44.ai/changelog/media/0b0e7a52-6f0e-4c53-9d0b-2a4d5f1c7e11',
          'media_base': 'https://akmi.agent44.ai/changelog/media/',
          'media_prefix': '/media/changelog/ws/',
        },
        'POST /v1/changelog/e10/events': null,
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogEntryScreen(entryId: 'e10')));
      await settle(tester);
      expect(find.byType(MainImage), findsOneWidget);
      final image = tester.widget<Image>(find.descendant(of: find.byType(MainImage), matching: find.byType(Image)));
      expect(
        (image.image as NetworkImage).url,
        startsWith('https://akmi.agent44.ai/changelog/media/0b0e7a52-6f0e-4c53-9d0b-2a4d5f1c7e11?w='),
      );
      expect(api.called('POST', '/v1/changelog/e10/events').map((c) => c.body), [
        {'type': 'shown', 'app_version': '4.2.1'},
        {'type': 'clicked', 'app_version': '4.2.1'},
      ]);

      // Once per session: asking again sends nothing.
      await tester.runAsync(() => client.engagement.trackChangelog('e10', InAppMessageEvent.clicked));
      expect(api.called('POST', '/v1/changelog/e10/events'), hasLength(2));
    });

    testWidgets('a missing update shows the error with a retry', (tester) async {
      var attempts = 0;
      final api = FakeApi({
        'GET /v1/changelog/e404': (Call call) => ++attempts == 1 ? {'title': 'no id'} : entryJson('e404', 'Found it'),
      });
      final client = await tester.runAsync(api.createClient);
      await tester.pumpWidget(harness(client!, const ChangelogEntryScreen(entryId: 'e404')));
      await settle(tester);
      expect(find.text('Entry not found'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Found it'), findsOneWidget);
    });
  });
}
