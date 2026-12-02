// Renders the screenshots in screenshots/ (pub.dev listing and README).
//
// From the package's root:
//
//   flutter test tool/screenshots/generate_test.dart
//
// It isn't under test/, so `flutter test` and CI don't run it.
//
// How they're made: each "test" pumps one of the SDK's real screens in the Flutter test
// engine, against a fake agent44 API (test/support/fake_api.dart) that answers with the
// demo data below, then saves the frame as a PNG: 390×844 logical pixels at 2× (780×1688).
// Nothing is drawn that the SDK doesn't draw itself: no device frame, no status bar. The
// space above and below the screens is the safe area a phone's notch and home bar take.
//
// The text is Roboto and the Material icons come from the Flutter SDK running the test
// (bin/cache/artifacts/material_fonts, found through FLUTTER_ROOT, which `flutter test`
// sets). There's no emoji font in the test engine, so the demo data has no emoji, and no
// network, so logos and photos are left out and the SDK draws its initials instead.
//
// Message times are today's and "3m" ago, so they don't date; changelog dates are counted
// back from the day it runs.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:agent44/agent44.dart';
import 'package:agent44/src/engagement/in_app_message_coordinator.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/messenger_style.dart' show BrandDots;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/fake_api.dart';

/// Where the PNGs go, from the package's root (where `flutter test` runs).
const _outDir = 'screenshots';

/// A 6.1" phone's 390×844 logical pixels, at 2×: sharp on a listing, and small in the
/// package everyone downloads.
const _size = Size(390, 844);
const _pixelRatio = 2.0;

/// The room a notch and a home bar take, in logical pixels.
const _topInset = 47.0;
const _bottomInset = 24.0;

/// The demo workspace's brand colour.
const _brand = '#5b4bdb';

const _device = DeviceContext(platform: 'android', appVersion: '4.3.0', build: '430', bundleId: 'com.example.acme');

final _frame = GlobalKey();

// ---- Fonts ----------------------------------------------------------------------------

/// The Flutter SDK's `material_fonts` folder: under FLUTTER_ROOT, else found from the
/// test engine's own path (`bin/cache/artifacts/engine/<platform>/flutter_tester`).
Directory _materialFonts() {
  final candidates = <String>[];
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) candidates.add('$root/bin/cache/artifacts/material_fonts');
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    candidates.add('${dir.path}/material_fonts');
    dir = dir.parent;
  }
  for (final path in candidates) {
    final found = Directory(path);
    if (File('${found.path}/Roboto-Regular.ttf').existsSync()) return found;
  }
  throw StateError('No material_fonts folder in the Flutter SDK (looked in: ${candidates.join(', ')}). Run `flutter precache`.');
}

Future<ByteData> _fontFile(Directory fonts, String name) async => ByteData.sublistView(await File('${fonts.path}/$name').readAsBytes());

/// Without this the test engine draws every letter as a box.
Future<void> _loadFonts() async {
  final fonts = _materialFonts();
  final roboto = FontLoader('Roboto');
  for (final file in const [
    'Roboto-Thin.ttf',
    'Roboto-Light.ttf',
    'Roboto-Regular.ttf',
    'Roboto-Italic.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-BoldItalic.ttf',
    'Roboto-Black.ttf',
  ]) {
    roboto.addFont(_fontFile(fonts, file));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(_fontFile(fonts, 'MaterialIcons-Regular.otf'));
  await icons.load();
}

// ---- Demo data ------------------------------------------------------------------------

/// [ago] before now, as the API writes times.
String _ago(Duration ago) => DateTime.now().toUtc().subtract(ago).toIso8601String();

/// Today at [hour]:[minute] on this machine's clock, as the API writes times.
String _today(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute).toUtc().toIso8601String();
}

const _helpUrl = 'https://acme.agent44.ai/help-center';

final _messenger = <String, Object?>{
  'name': 'Acme',
  'logo_url': null,
  'brand_color': _brand,
  'team': {
    'online': true,
    'reply_time': 'minutes',
    'expected_reply': 'Usually replies in a few minutes',
    'avatars': [
      {'name': 'Maya', 'avatar_url': null},
      {'name': 'Daniel', 'avatar_url': null},
      {'name': 'Sofia', 'avatar_url': null},
    ],
  },
  'ai_agent': {'name': 'Ava'},
  'csat': true,
  'messenger': {'greeting': 'Hi there', 'intro': 'Ask us anything, or search the help center.', 'position': 'right', 'show_help': true},
  'help_center': {'name': 'Acme Help', 'url': _helpUrl, 'ai_answers': true, 'search_placeholder': 'Search for help'},
};

Map<String, Object?> _article(String id, String title, {String? collection, bool featured = false}) => {
  'id': id,
  'title': title,
  'excerpt': null,
  'tab_id': 't1',
  'collection_id': collection,
  'featured': featured,
  'updated_at': _ago(const Duration(days: 9)),
  'url': '$_helpUrl/articles/$id',
};

final _featured = [
  _article('restore001', 'Restore your subscription', collection: 'billing', featured: true),
  _article('offline002', 'Work offline and sync later', collection: 'sync', featured: true),
  _article('export0003', 'Export your data', collection: 'privacy', featured: true),
];

Map<String, Object?> _collection(String id, String name, String description, int count) => {
  'id': id,
  'tab_id': 't1',
  'parent_id': null,
  'name': name,
  'description': description,
  'icon': null,
  'article_count': count,
};

final _help = <String, Object?>{
  'GET /v1/help': {
    'name': 'Acme Help',
    'locale': 'en',
    'url': _helpUrl,
    'brand_color': _brand,
    'hero_title': 'How can we help?',
    'search_placeholder': 'Search for help',
    'ai_answers': true,
    'ai_intro': 'Ask a question and get an answer from our help articles.',
    'contact_url': null,
    'contact_label': 'Contact us',
    'tabs': [
      {'id': 't1', 'name': 'Guides'},
      {'id': 't2', 'name': 'Billing'},
      {'id': 't3', 'name': 'Troubleshooting'},
    ],
  },
  'GET /v1/help/collections': {
    'collections': [
      _collection('start', 'Getting started', 'Set up your account and learn the basics.', 6),
      _collection('billing', 'Plans and billing', 'Subscriptions, receipts and refunds.', 8),
      _collection('sync', 'Sync and backup', 'Keep your work up to date on every device.', 5),
      _collection('privacy', 'Privacy and security', 'Export or delete your data.', 4),
    ],
  },
  'GET /v1/help/articles': (Call call) => {
    'articles': call.query['featured'] == '1'
        ? _featured
        : [..._featured, _article('shortcut04', 'Keyboard shortcuts'), _article('widgets005', 'Add the home screen widget')],
  },
  'POST /v1/help/events': null,
};

Map<String, Object?> _paragraph(String text) => {
  'type': 'paragraph',
  'content': [
    {'type': 'text', 'text': text},
  ],
};

Map<String, Object?> _entry(String id, String title, List<String> labels, String version, int daysAgo, String excerpt) => {
  'id': id,
  'title': title,
  'excerpt': excerpt,
  'labels': labels,
  'version': version,
  'published_at': _ago(Duration(days: daysAgo)),
  'url': 'https://acme.agent44.ai/changelog/$id',
  'doc': {
    'type': 'doc',
    'content': [_paragraph(excerpt)],
  },
};

final _changelog = [
  _entry(
    'e5',
    'Offline mode',
    ['new'],
    '4.3',
    2,
    'Keep working without a connection. Everything you change is saved on your phone and syncs as soon as you are back online.',
  ),
  _entry('e4', 'Search is twice as quick to open', ['improved'], '4.2.1', 16, 'Search opens faster and remembers your recent searches.'),
  _entry('e3', 'Reminders arrive on time again', ['fixed'], '4.2.1', 16, 'Reminders set for the early morning could arrive late.'),
  _entry('e2', 'Shared folders', ['new'], '4.2', 37, 'Invite people to a folder and work on it together.'),
  _entry('e1', 'A new look for dark mode', ['improved'], '4.1', 58, 'Softer greys and clearer contrast after dark.'),
  _entry('e0', 'Export to PDF', ['new'], '4.0', 86, 'Send any page as a PDF from the share menu.'),
];

const _lastReply = 'Maya here. I refreshed your account, so Pro is back now.';

Map<String, Object?> _conversation() => {
  'id': 'c1',
  'subject': null,
  'status': 'open',
  'channel': 'sdk',
  'created_at': _ago(const Duration(minutes: 9)),
  'last_message_at': _ago(const Duration(minutes: 3)),
  'last_message_preview': _lastReply,
  'last_message_author': 'teammate',
  'unread': true,
  'rating': null,
  'rating_requested': false,
};

Map<String, Object?> _message(String id, String author, String body, String at, {String? name, List<Object> sources = const []}) => {
  'id': id,
  'author': author,
  'author_name': name,
  'author_avatar_url': null,
  'body': body,
  'attachments': <Object>[],
  'sources': sources,
  'created_at': at,
};

/// Everything the messenger and its tabs ask for.
Map<String, Object?> _routes() => {
  'GET /v1/messenger': _messenger,
  'GET /v1/conversations': {
    'conversations': [_conversation()],
  },
  'GET /v1/posts': {
    'posts': [
      {
        'id': 'p1',
        'title': 'Acme for tablets is here',
        'excerpt': null,
        'display': 'snippet',
        'published_at': _ago(const Duration(days: 6)),
        'doc': null,
      },
    ],
    'media_base': null,
    'media_prefix': null,
  },
  'GET /v1/changelog': (Call call) => {
    'entries': call.query['limit'] == '1' ? [_changelog.first] : _changelog,
    'next_before': null,
    'media_base': null,
    'media_prefix': null,
  },
  ..._help,
  'GET /v1/conversations/c1': {
    'conversation': {..._conversation(), 'unread': false},
    'messages': [
      _message('m1', 'user', 'Hi, my Pro plan is gone after I moved to a new phone.', _today(9, 36)),
      _message(
        'm2',
        'agent',
        'Open Settings, tap Subscription, then Restore purchases.',
        _today(9, 36),
        name: 'Ava',
        sources: [
          {'n': 1, 'title': 'Restore your subscription', 'url': '$_helpUrl/articles/restore001'},
        ],
      ),
      _message('m3', 'user', 'I tried that, but it still shows the free plan.', _today(9, 38)),
      _message('m4', 'teammate', _lastReply, _today(9, 41), name: 'Maya'),
    ],
    'has_more': false,
  },
  'POST /v1/conversations/c1/read': null,
};

// ---- Harness --------------------------------------------------------------------------

/// The phone the screens are drawn on, and real shadows (tests draw them as outlines).
void _usePhone(WidgetTester tester) {
  tester.view
    ..physicalSize = _size * _pixelRatio
    ..devicePixelRatio = _pixelRatio
    ..padding = const FakeViewPadding(top: _topInset * _pixelRatio, bottom: _bottomInset * _pixelRatio)
    ..viewPadding = const FakeViewPadding(top: _topInset * _pixelRatio, bottom: _bottomInset * _pixelRatio);
  addTearDown(tester.view.reset);
}

/// An empty app for the SDK's screens to open over, as they do in a real one.
Future<GlobalKey<NavigatorState>> _pumpApp(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: brightness, fontFamily: 'Roboto'),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ),
  );
  return navigator;
}

/// The scope `Agent44` gives its screens: the client, the workspace's settings and
/// brand colour, and the SDK's own theme (in Roboto, the test engine's only text font).
Agent44Scope _scope(Agent44Client client) {
  final settings = MessengerSettings.fromJson(_messenger);
  return Agent44Scope(
    client: client,
    theme: const Agent44Theme(fontFamily: 'Roboto'),
    workspaceBrandColor: settings.brandColor,
    settings: settings,
    onContactTeam: (_) {},
    onOpenConversation: (_, _) {},
    child: const SizedBox.shrink(),
  );
}

/// Lets the fake API answer and the screen finish drawing what it got.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// Opens [screen] the way `Agent44.show…()` does: on a route over the app, inside the
/// SDK's scope and theme.
Future<void> _open(WidgetTester tester, GlobalKey<NavigatorState> navigator, Agent44Scope scope, Widget screen) async {
  navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => scope.wrap(screen))).ignore();
  await _settle(tester);
}

/// Saves what's on screen as `screenshots/<name>.png`.
Future<void> _save(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: 'nothing overflowed or failed to draw in $name');
  expect(find.byType(CircularProgressIndicator), findsNothing, reason: '$name is still loading');
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_outDir/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Takes the screens down, so their timers (the chat's polling) stop with the test.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// One screenshot: [body] with a phone-sized view, real fonts and real shadows.
void _screenshot(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    _usePhone(tester);
    debugDisableShadows = false;
    try {
      await tester.runAsync(_loadFonts);
      await body(tester);
      await _save(tester, name);
      await _close(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

void main() {
  // Still dots: a screenshot is one frame, and pumpAndSettle never settles on a twinkle.
  BrandDots.animate = false;
  Future<void> messenger(WidgetTester tester, MessengerTab tab, {Brightness brightness = Brightness.light}) async {
    final client = (await tester.runAsync(() => FakeApi(_routes()).createClient(device: _device)))!;
    final navigator = await _pumpApp(tester, brightness: brightness);
    await _open(tester, navigator, _scope(client), MessengerScreen(initialTab: tab));
  }

  _screenshot('messenger_home', (tester) => messenger(tester, MessengerTab.home));

  _screenshot('help_center', (tester) => messenger(tester, MessengerTab.help));

  _screenshot('updates', (tester) => messenger(tester, MessengerTab.updates));

  Future<void> conversation(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    final client = (await tester.runAsync(() => FakeApi(_routes()).createClient(device: _device)))!;
    final navigator = await _pumpApp(tester, brightness: brightness);
    await _open(tester, navigator, _scope(client), const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1)));
    // The whole thread fits, so the team's card shows above it.
    expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.maxScrollExtent, 0);
  }

  _screenshot('conversation', conversation);

  _screenshot('conversation_dark', (tester) => conversation(tester, brightness: Brightness.dark));

  _screenshot('ask_ai', (tester) async {
    final api = FakeApi({
      ..._routes(),
      'POST /v1/help/ask': <Object>[
        {
          'sources': [
            {
              'n': 1,
              'title': 'Work offline and sync later',
              'heading': 'What is saved on your phone',
              'href': '$_helpUrl/articles/offline002',
            },
            {'n': 2, 'title': 'How syncing works', 'heading': 'When syncing starts', 'href': '$_helpUrl/articles/syncing006'},
          ],
        },
        {
          'delta':
              'Yes. Acme keeps working without a connection: everything you add or change is saved on your phone first. [1]\n\n'
              'When you are back online, your changes sync on their own. You will see **Up to date** at the top of the home screen once it is done. [2]\n\n'
              'If two devices changed the same page while offline, Acme keeps both versions so nothing is lost.',
        },
        {'done': true, 'answered': true, 'answerId': 'a1'},
      ],
    });
    final client = (await tester.runAsync(() => api.createClient(device: _device)))!;
    final navigator = await _pumpApp(tester);
    await _open(tester, navigator, _scope(client), const AskAiScreen(initialQuestion: 'Can I use Acme without an internet connection?'));
  });

  _screenshot('force_update', (tester) async {
    final api = FakeApi({
      ..._routes(),
      'GET /v1/prompts': {
        'prompts': [
          {
            'id': 'p1',
            'kind': 'force_update',
            'style': 'modal',
            'title': 'Time to update.',
            'body': 'This version of Acme is no longer supported. Update to keep your work in sync.',
            'image_url': null,
            'primary': {'label': 'Update now', 'action': 'open_store', 'url': null},
            'secondary': null,
            'dismissible': false,
            'frequency': 'every_launch',
            'latest_version': '4.3',
            'store_url': 'https://play.google.com/store/apps/details?id=com.example.acme',
            'sender': null,
            'entry': null,
          },
        ],
        'media_base': null,
        'media_prefix': null,
      },
      'POST /v1/prompts/p1/events': null,
    });
    final client = (await tester.runAsync(() => api.createClient(device: _device)))!;
    final navigator = await _pumpApp(tester);
    final scope = _scope(client);
    final coordinator = InAppMessageCoordinator(client: client, scope: () => scope, navigator: () => navigator.currentState);
    final shown = await tester.runAsync(coordinator.check);
    expect(shown?.kind, InAppMessageKind.forceUpdate);
    await _settle(tester);
  });
}
