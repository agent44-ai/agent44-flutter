import 'dart:convert';
import 'dart:io';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show Avatar;
import 'package:agent44/src/ui/glyphs.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart' show AttachmentView;
import 'package:agent44/src/ui/messenger/chatbox/content_views.dart' as chat show CarouselView, ContentView;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

/// flutter_test answers every HTTP request with a 400, so each network image fails to load.
Future<void> letImagesFail(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _photo = Attachment(id: 'a1', name: 'photo.png', type: 'image/png', size: 1000, url: 'https://files.example.com/photo.png');

ImageProvider imageOf(WidgetTester tester, Finder finder) => tester.widget<Image>(finder).image;

void main() {
  Future<void> pumpInScope(WidgetTester tester, Widget child) async {
    final client = await tester.runAsync(FakeApi({}).createClient);
    await tester.pumpWidget(harness(client!, Scaffold(body: Center(child: child))));
  }

  group('a failed image load falls back quietly', () {
    testWidgets('an avatar keeps the initial', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Avatar(url: 'https://files.example.com/expired.png', name: 'priya'),
          ),
        ),
      );
      await letImagesFail(tester);
      expect(tester.takeException(), isNull, reason: 'no FlutterError for a broken avatar');
      expect(find.text('P'), findsOneWidget);
    });

    testWidgets('an image attachment becomes its file link', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AttachmentView(attachment: _photo, color: Colors.black),
          ),
        ),
      );
      await letImagesFail(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('photo.png'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == Glyphs.document), findsOneWidget);
    });

    testWidgets('a GIF becomes its file link', (tester) async {
      await pumpInScope(tester, const chat.ContentView(content: AnimationContent(url: 'https://files.example.com/a.gif')));
      await letImagesFail(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('GIF'), findsOneWidget);
    });

    testWidgets('a carousel card keeps its text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: chat.CarouselView(
              carousel: CarouselContent(
                text: 'Plans',
                targets: [CarouselTarget(title: 'Pro', description: 'For teams', image: 'https://files.example.com/pro.png')],
              ),
            ),
          ),
        ),
      );
      await letImagesFail(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Pro'), findsOneWidget);
    });

    testWidgets('the full-screen doc image viewer shows a broken-image icon', (tester) async {
      final doc = Doc.fromJson(jsonDecode(File('test/fixtures/every_node.json').readAsStringSync()));
      const media = MediaResolver(base: 'https://akmi.agent44.ai/help-center/media/', prefix: '/media/help/c1/');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DocView(doc: doc, media: media),
            ),
          ),
        ),
      );
      final inline = find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'Settings screen');
      // Zero height until it loads, so open the viewer the way a tap would.
      tester.widget<GestureDetector>(find.ancestor(of: inline, matching: find.byType(GestureDetector)).first).onTap!();
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      // Full resolution in the viewer: not a ResizeImage.
      final viewerImage = find.descendant(of: find.byType(InteractiveViewer), matching: find.byType(Image));
      expect(imageOf(tester, viewerImage), isA<NetworkImage>());
      await letImagesFail(tester);
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });
  });

  group('chat images decode at display size', () {
    testWidgets('an attachment preview decodes at 180 px tall times the pixel ratio', (tester) async {
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AttachmentView(attachment: _photo, color: Colors.black),
          ),
        ),
      );
      final provider = imageOf(tester, find.byType(Image));
      expect(
        provider,
        isA<ResizeImage>()
            .having((r) => r.height, 'height', 540)
            .having((r) => r.width, 'width', isNull)
            .having((r) => r.imageProvider, 'imageProvider', isA<NetworkImage>()),
      );
      await letImagesFail(tester);
    });

    testWidgets('a carousel image decodes at the card width', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: chat.CarouselView(
              carousel: CarouselContent(
                text: 'Plans',
                targets: [CarouselTarget(title: 'Pro', description: 'For teams', image: 'https://files.example.com/pro2.png')],
              ),
            ),
          ),
        ),
      );
      expect(
        imageOf(tester, find.byType(Image)),
        isA<ResizeImage>().having((r) => r.width, 'width', 440).having((r) => r.height, 'height', isNull),
      );
      await letImagesFail(tester);
    });

    testWidgets('a GIF decodes at 160 px tall times the pixel ratio', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpInScope(tester, const chat.ContentView(content: AnimationContent(url: 'https://files.example.com/b.gif')));
      expect(
        imageOf(tester, find.byType(Image)),
        isA<ResizeImage>().having((r) => r.height, 'height', 320).having((r) => r.width, 'width', isNull),
      );
      await letImagesFail(tester);
    });
  });
}
