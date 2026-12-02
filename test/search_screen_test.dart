import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

Map<String, Object?> searchRoutes() => {
  'GET /v1/messenger': messengerJson,
  'GET /v1/help/search': {
    'results': [
      {'id': 'a1', 'title': 'Test 2', 'excerpt': 'A short one'},
      {'id': 'a2', 'title': 'Push notifications', 'snippet': '…then Send «test» push sends a notification…'},
    ],
  },
  'POST /v1/help/events': null,
};

/// The [Text.rich] that reads [plain].
TextSpan richText(WidgetTester tester, String plain) =>
    tester.widgetList<Text>(find.byType(Text)).firstWhere((t) => t.textSpan?.toPlainText() == plain).textSpan! as TextSpan;

/// The parts of [span] drawn with a background: the highlighted ones.
List<String> highlighted(TextSpan span) => [
  for (final child in span.children ?? const <InlineSpan>[])
    if (child is TextSpan && child.style?.backgroundColor != null) child.text!,
];

Future<void> search(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.pump(const Duration(milliseconds: 350));
  await settle(tester);
}

void main() {
  testWidgets('results are counted, with the words searched for highlighted, then a way to write to the team', (tester) async {
    final client = await tester.runAsync(FakeApi(searchRoutes()).createClient);
    await tester.pumpWidget(harness(client!, Builder(builder: (context) => Agent44Scope.of(context).wrap(const HelpSearchScreen()))));
    await settle(tester);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Can\'t find it?'), findsNothing, reason: 'nothing searched yet');

    await search(tester, 'test');
    expect(find.text('Articles · 2'), findsOneWidget);
    expect(highlighted(richText(tester, 'Test 2')), ['Test'], reason: 'the title, ignoring case');
    expect(highlighted(richText(tester, '…then Send test push sends a notification…')), ['test'], reason: 'the snippet\'s marks');
    expect(find.text('A short one', findRichText: true), findsOneWidget, reason: 'the excerpt without a snippet');
    expect(find.text('Can\'t find it?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Send us a message'), findsOneWidget);
  });

  testWidgets('the clear button empties the field and the results', (tester) async {
    final client = await tester.runAsync(FakeApi(searchRoutes()).createClient);
    await tester.pumpWidget(harness(client!, Builder(builder: (context) => Agent44Scope.of(context).wrap(const HelpSearchScreen()))));
    await settle(tester);
    expect(find.byTooltip('Clear'), findsNothing, reason: 'nothing to clear');
    await search(tester, 'test');
    await tester.tap(find.byTooltip('Clear'));
    await settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('Articles · 2'), findsNothing);
    expect(find.byTooltip('Clear'), findsNothing);
  });

  testWidgets('no results says so, and still offers to write', (tester) async {
    final client = await tester.runAsync(
      FakeApi({
        ...searchRoutes(),
        'GET /v1/help/search': {'results': <Object>[]},
      }).createClient,
    );
    await tester.pumpWidget(harness(client!, Builder(builder: (context) => Agent44Scope.of(context).wrap(const HelpSearchScreen()))));
    await search(tester, 'nothing');
    expect(find.text('No articles match'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Send us a message'), findsOneWidget);
  });

  testWidgets('"Send us a message" in a search opened from the chat goes back to the chat', (tester) async {
    final api = FakeApi(searchRoutes());
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    await tester.tap(find.byTooltip('Search help'));
    await settle(tester);
    await search(tester, 'test');
    await tester.tap(find.widgetWithText(FilledButton, 'Send us a message'));
    await settle(tester);
    expect(find.byType(HelpSearchScreen), findsNothing);
    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(api.called('POST', '/v1/help/events'), isNotEmpty, reason: 'the contact click is counted');
  });

  testWidgets('elsewhere, "Send us a message" uses the scope\'s way to contact the team', (tester) async {
    final client = await tester.runAsync(FakeApi(searchRoutes()).createClient);
    var contacted = 0;
    await tester.pumpWidget(
      harness(
        client!,
        Builder(builder: (context) => Agent44Scope.of(context).wrap(const HelpSearchScreen())),
        onContactTeam: (_) => contacted++,
      ),
    );
    await search(tester, 'test');
    await tester.tap(find.widgetWithText(FilledButton, 'Send us a message'));
    await settle(tester);
    expect(contacted, 1);
  });
}
