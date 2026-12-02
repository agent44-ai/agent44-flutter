import 'dart:convert';
import 'dart:io';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final doc = Doc.fromJson(jsonDecode(File('test/fixtures/every_node.json').readAsStringSync()));
  const media = MediaResolver(base: 'https://akmi.agent44.ai/help-center/media/', prefix: '/media/help/c1/');

  Future<void> pump(WidgetTester tester, {void Function(String)? onOpenArticle, Brightness brightness = Brightness.light}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DocView(
                doc: doc,
                media: media,
                headings: const [
                  HelpHeading(id: 'getting-started', text: 'Getting started', level: 2),
                  HelpHeading(id: 'steps', text: 'Steps', level: 3),
                ],
                onOpenArticle: onOpenArticle,
              ),
            ),
          ),
        ),
      );

  testWidgets('renders every node type', (tester) async {
    await pump(tester);
    expect(find.text('Getting started'), findsOneWidget);
    expect(find.text('3.'), findsOneWidget);
    expect(find.text('4.'), findsOneWidget);
    expect(find.text('Nested'), findsOneWidget);
    expect(find.text('A quote'), findsOneWidget);
    expect(find.text('Agent44.showMessenger(context);'), findsOneWidget);
    expect(find.text('Careful'), findsOneWidget);
    expect(find.text('Unlimited'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.bySemanticsLabel('Play YouTube video'), findsOneWidget);
    expect(find.text('From a newer server'), findsOneWidget);
    expect(find.text('The settings screen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders in dark mode without errors', (tester) async {
    await pump(tester, brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('article links open natively', (tester) async {
    String? opened;
    await pump(tester, onOpenArticle: (id) => opened = id);
    TapGestureRecognizer? link;
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.text == 'Refund policy') link = span.recognizer as TapGestureRecognizer?;
        return link == null;
      });
    }
    expect(link, isNotNull);
    link!.onTap!();
    expect(opened, 'abc123def4');
  });

  test('plainText joins blocks', () {
    expect(doc.plainText, contains('Getting started'));
    expect(doc.plainText, contains('Unlimited'));
  });
}
