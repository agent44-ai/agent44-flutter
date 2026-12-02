import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/messenger_style.dart' show MessengerTitleBar;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

class _AppExtension extends ThemeExtension<_AppExtension> {
  const _AppExtension();
  @override
  _AppExtension copyWith() => this;
  @override
  _AppExtension lerp(_AppExtension? other, double t) => this;
}

/// An app with its own font, component themes and an extension, set both in its
/// ThemeData and with widgets above the navigator.
Widget _themedApp(Widget home, {Brightness brightness = Brightness.light}) => MaterialApp(
  theme: ThemeData(
    brightness: brightness,
    fontFamily: 'LingoFont',
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.all(40), minVerticalPadding: 30),
    appBarTheme: const AppBarTheme(toolbarHeight: 120),
    extensions: const [_AppExtension()],
  ),
  builder: (context, child) => ListTileTheme(
    data: const ListTileThemeData(contentPadding: EdgeInsets.all(50)),
    child: FilledButtonTheme(
      data: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(300, 90))),
      child: child!,
    ),
  ),
  home: home,
);

MessengerSettings _settings({String intro = '', String expectedReply = 'The team usually replies in a few hours'}) =>
    MessengerSettings.fromJson({
      'name': 'Lingoroo',
      'team': {'online': false, 'reply_time': 'hours', 'expected_reply': expectedReply},
      'messenger': {'greeting': 'Hi there 👋', 'intro': intro},
    });

void main() {
  testWidgets('SDK screens never inherit the app\'s theme', (tester) async {
    final client = await tester.runAsync(FakeApi({}).createClient);
    late BuildContext inside;
    await tester.pumpWidget(
      _themedApp(
        Agent44Scope(
          client: client!,
          workspaceBrandColor: '#ff6600',
          child: Builder(
            builder: (context) => Agent44Scope.of(context).wrap(
              Builder(
                builder: (context) {
                  inside = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );

    final theme = Theme.of(inside);
    expect(theme.textTheme.bodyMedium!.fontFamily, isNot('LingoFont'));
    expect(
      theme.textTheme.bodyMedium!.fontFamilyFallback,
      isNull,
      reason: 'Apple Color Emoji as a fallback turns all text into boxes on iOS 26.3 simulators',
    );
    expect(DefaultTextStyle.of(inside).style.fontFamily, isNot('LingoFont'));
    expect(theme.listTileTheme.contentPadding, isNull);
    expect(theme.appBarTheme.toolbarHeight, isNull);
    expect(theme.extension<_AppExtension>(), isNull);
    expect(ListTileTheme.of(inside).contentPadding, isNull, reason: 'the app\'s ListTileTheme widget is reset');
    expect(FilledButtonTheme.of(inside).style, isNull, reason: 'the app\'s FilledButtonTheme widget is reset');
    expect(theme.colorScheme.primary, const Color(0xFFFF6600), reason: 'the workspace\'s brand colour');
    expect(theme.brightness, Brightness.light);
  });

  testWidgets('SDK screens follow the app\'s dark mode, and take a font when given one', (tester) async {
    final client = await tester.runAsync(FakeApi({}).createClient);
    late BuildContext inside;
    await tester.pumpWidget(
      _themedApp(
        brightness: Brightness.dark,
        Agent44Scope(
          client: client!,
          theme: const Agent44Theme(fontFamily: 'ChatFont'),
          child: Builder(
            builder: (context) => Agent44Scope.of(context).wrap(
              Builder(
                builder: (context) {
                  inside = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );
    final theme = Theme.of(inside);
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, Agent44Theme.defaultBrandColor);
    expect(theme.textTheme.bodyMedium!.fontFamily, 'ChatFont');
  });

  test('the intro mentions the reply time', () {
    expect(_settings(intro: 'Ask us anything. The team usually replies in a few hours.').introMentionsReplyTime, isTrue);
    expect(_settings(intro: 'We reply within a day, Monday to Friday.').introMentionsReplyTime, isTrue);
    expect(_settings(intro: 'Our team responds in minutes!').introMentionsReplyTime, isTrue);
    expect(_settings(intro: 'Ask us anything.').introMentionsReplyTime, isFalse);
    expect(_settings(intro: 'We read every reply.').introMentionsReplyTime, isFalse);
    expect(_settings().introMentionsReplyTime, isFalse);
  });

  testWidgets('an empty chat shows the reply time once when the intro already says it', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': {
        ...messengerJson,
        'team': {'online': false, 'reply_time': 'hours', 'expected_reply': 'The team usually replies in a few hours'},
        'messenger': {'greeting': 'Hi there 👋', 'intro': 'The team usually replies in a few hours.', 'show_help': true},
      },
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('The team usually replies in a few hours.'), findsOneWidget, reason: 'the intro');
    // The header's status line says it too; the note under the intro doesn't.
    expect(find.text('The team usually replies in a few hours'), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsNothing);
  });

  testWidgets('help search has the messenger\'s title bar', (tester) async {
    final client = await tester.runAsync(FakeApi({}).createClient);
    await tester.pumpWidget(harness(client!, Builder(builder: (context) => Agent44Scope.of(context).wrap(const HelpSearchScreen()))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(MessengerTitleBar), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('the conversation list has the messenger\'s title bar and an Ask a question button', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations': {'conversations': <Object>[]},
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, Builder(builder: (context) => Agent44Scope.of(context).wrap(const ConversationListScreen()))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('No conversations yet'), findsOneWidget);
    expect(find.text('Ask a question'), findsOneWidget);
  });
}
