import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/theme/contrast.dart';
import 'package:agent44/src/ui/common.dart' show KeySetupView;
import 'package:agent44/src/ui/help/ask_ai_screen.dart' show distinctSources;
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/content_views.dart' show ConfirmView, PickerView;
import 'package:agent44/src/ui/messenger/chatbox/quick_replies.dart' show QuickReplies;
import 'package:agent44/src/ui/messenger/messenger_style.dart' show MessengerCloseButton, MessengerPalette, MessengerSectionLabel;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

Future<Widget> scoped(WidgetTester tester, Widget child, {Agent44Strings strings = const Agent44Strings(), ThemeData? theme}) async {
  final client = await tester.runAsync(FakeApi({}).createClient);
  return MaterialApp(
    theme: theme,
    home: Agent44Scope(
      client: client!,
      strings: strings,
      child: Scaffold(body: child),
    ),
  );
}

const card = ConfirmContent(title: 'Cancel your plan?', confirmLabel: 'Confirm', cancelLabel: 'Keep it');

void main() {
  testWidgets('the key setup screen shows the app\'s strings', (tester) async {
    const strings = Agent44Strings(
      keySetupTitle: 'agent44 n\'est pas configuré',
      keySetupHowTo: 'Obtenir une clé',
      keySetupSteps: ['Étape un'],
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KeySetupView(problem: 'No key', strings: strings),
        ),
      ),
    );
    expect(find.text('agent44 n\'est pas configuré'), findsOneWidget);
    expect(find.text('Obtenir une clé'), findsOneWidget);
    expect(find.text('Étape un'), findsOneWidget);
    expect(find.text('agent44 isn\'t set up'), findsNothing);
  });

  test('English defaults for the key setup screen', () {
    const en = Agent44Strings();
    expect(en.supportUnavailable, 'Support isn\'t available right now.');
    expect(en.keySetupSteps, hasLength(4));
    expect(KeySetupView.steps.first, contains('Settings › Apps'));
  });

  test('distinctSources lists each article once, keeping its first citation', () {
    const sources = [
      AskSource(n: 1, title: 'Refunds', href: 'https://a.agent44.ai/help-center/articles/abc123def4-refunds#how', articleId: 'abc123def4'),
      AskSource(n: 2, title: 'Billing', href: 'https://a.agent44.ai/help-center/articles/zzz999yyy8-billing', articleId: 'zzz999yyy8'),
      AskSource(n: 3, title: 'Refunds', href: 'https://a.agent44.ai/help-center/articles/abc123def4-refunds#when', articleId: 'abc123def4'),
      AskSource(n: 4, title: 'Elsewhere', href: 'https://example.com/a#x'),
      AskSource(n: 5, title: 'Elsewhere', href: 'https://example.com/a#y'),
    ];
    expect(distinctSources(sources).map((s) => s.n), [1, 2, 4]);
  });

  testWidgets('Ask AI draws inline code without its backticks', (tester) async {
    final api = FakeApi({
      'POST /v1/help/ask': (Call _) => ndjsonThen([
        {'sources': <Object>[]},
        {'delta': 'Run `flutter pub get`, then **restart**.'},
        {'done': true, 'answerId': 'a1', 'answered': true},
      ]),
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(
      MaterialApp(
        home: Agent44Scope(client: client!, child: const AskAiScreen()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'How do I install it?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Run flutter pub get, then restart.', findRichText: true), findsOneWidget);
    expect(find.textContaining('`', findRichText: true), findsNothing);
  });

  testWidgets('a confirm card announces its outcome only when it changes', (tester) async {
    Future<void> show(ConfirmContent content) async => tester.pumpWidget(await scoped(tester, ConfirmView(card: content)));
    await show(card);
    await show(card);
    expect(tester.takeAnnouncements(), isEmpty, reason: 'nothing to say while it waits');

    await show(
      const ConfirmContent(title: 'Cancel your plan?', confirmLabel: 'Confirm', cancelLabel: 'Keep it', status: ConfirmStatus.confirmed),
    );
    expect(tester.takeAnnouncements().map((a) => a.message), ['Confirmed. Working on it…']);

    await show(
      const ConfirmContent(title: 'Cancel your plan?', confirmLabel: 'Confirm', cancelLabel: 'Keep it', status: ConfirmStatus.confirmed),
    );
    expect(tester.takeAnnouncements(), isEmpty, reason: 'the same status again says nothing');

    await show(
      const ConfirmContent(title: 'Cancel your plan?', confirmLabel: 'Confirm', cancelLabel: 'Keep it', status: ConfirmStatus.done),
    );
    expect(tester.takeAnnouncements().map((a) => a.message), ['Done']);
  });

  testWidgets('a confirm card already finished when the thread opens says nothing', (tester) async {
    await tester.pumpWidget(
      await scoped(
        tester,
        const ConfirmView(
          card: ConfirmContent(title: 'x', confirmLabel: 'a', cancelLabel: 'b', status: ConfirmStatus.failed),
        ),
      ),
    );
    expect(find.text('That didn\'t work. The team will follow up.'), findsOneWidget);
    expect(tester.takeAnnouncements(), isEmpty);
  });

  testWidgets('the close button reads the app\'s strings', (tester) async {
    final client = await tester.runAsync(FakeApi({}).createClient);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        // Above the navigator, as the SDK's screens have it.
        builder: (context, navigator) => Agent44Scope(
          client: client!,
          strings: const Agent44Strings(close: 'Fermer'),
          child: navigator!,
        ),
        home: const SizedBox(),
      ),
    );
    unawaited(navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: MessengerCloseButton()))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fermer'), findsOneWidget);
  });

  testWidgets('section labels get a second line at large text sizes', (tester) async {
    Future<int?> maxLinesAt(double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: MessengerSectionLabel('Popular articles')),
          ),
        ),
      );
      return tester.widget<Text>(find.text('Popular articles')).maxLines;
    }

    expect(await maxLinesAt(1), 1);
    expect(await maxLinesAt(1.3), 1);
    expect(await maxLinesAt(1.5), 2);
  });

  group('picker labels read in dark mode', () {
    final dark = ThemeData(brightness: Brightness.dark, colorSchemeSeed: const Color(0xFF1B1A3E));
    const picker = PickerContent(
      id: 'topic',
      text: 'Pick one',
      choices: [
        PickerChoice(label: 'Billing', value: 'billing'),
        PickerChoice(label: 'Bugs', value: 'bugs'),
      ],
    );

    Color colorOf(WidgetTester tester, String text) => tester.renderObject<RenderParagraph>(find.text(text)).text.style!.color!;

    testWidgets('picker buttons', (tester) async {
      await tester.pumpWidget(
        await scoped(
          tester,
          PickerView(picker: picker, onChoose: (_, _) {}),
          theme: dark,
        ),
      );
      final palette = MessengerPalette.of(tester.element(find.text('Billing')));
      expect(contrastRatio(colorOf(tester, 'Billing'), palette.card), greaterThanOrEqualTo(4.5));
    });

    testWidgets('quick replies', (tester) async {
      await tester.pumpWidget(
        await scoped(
          tester,
          QuickReplies(picker: picker, onChoose: (_) {}),
          theme: dark,
        ),
      );
      final palette = MessengerPalette.of(tester.element(find.text('Billing')));
      expect(contrastRatio(colorOf(tester, 'Billing'), palette.card), greaterThanOrEqualTo(4.5));
    });
  });
}
