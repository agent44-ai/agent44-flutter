import 'dart:async';
import 'dart:typed_data';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/glyphs.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/composer.dart';
import 'package:file_picker/file_picker.dart' show PlatformFile;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';
import 'support/fake_pickers.dart';

/// Passes requests to [inner], holding uploads while [hold] is pending, and keeps each upload's file.
class _UploadGate extends http.BaseClient {
  _UploadGate(this.inner);
  final http.Client inner;
  Completer<void>? hold;
  final uploads = <http.MultipartFile>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/v1/attachments') {
      if (request is http.MultipartRequest) uploads.addAll(request.files);
      await hold?.future;
    }
    return inner.send(request);
  }
}

typedef Sent = ({String body, List<String> ids});

void main() {
  final pickers = useFakePickers();

  late FakeApi api;
  late _UploadGate gate;
  late Agent44Client client;
  late List<Sent> sent;
  late Future<void> Function(String body, List<String> ids) onSend;
  var uploadCount = 0;

  Map<String, Object?> uploaded(Call call) => {'id': 'att${++uploadCount}', 'name': 'file', 'type': 'image/jpeg', 'size': 3};

  Future<void> start(WidgetTester tester, {Map<String, Object?>? routes, bool enabled = true}) async {
    uploadCount = 0;
    sent = [];
    onSend = (body, ids) async => sent.add((body: body, ids: ids));
    api = FakeApi(routes ?? {'POST /v1/attachments': uploaded});
    gate = _UploadGate(api.client);
    client = (await tester.runAsync(
      () => Agent44Client.create(publicKey: testKey, storage: MemoryStorage(), device: testDevice, httpClient: gate),
    ))!;
    await tester.pumpWidget(
      harness(
        client,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Composer(enabled: enabled, onSend: (body, files) => onSend(body, [for (final f in files) f.id])),
          ),
        ),
      ),
    );
  }

  /// Pumps frames without waiting for spinners to stop.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Taps the composer's photo button ('Photo') or its paperclip ('File').
  Future<void> attach(WidgetTester tester, String option) async {
    await tester.tap(find.byTooltip(option == 'Photo' ? 'Attach a photo' : 'Attach'));
    await pumpFrames(tester);
  }

  final send = find.widgetWithText(FilledButton, 'Send');
  FilledButton sendButton(WidgetTester tester) => tester.widget<FilledButton>(send);
  Finder glyph(Glyph g) => find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == g);
  Finder chip(String name) => find.widgetWithText(InputChip, name);
  String draft(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  void photo(String name, {String mimeType = 'image/jpeg'}) =>
      pickers.images().pick = () async => memoryPhoto('/tmp/$name', [1, 2, 3], mimeType: mimeType);

  testWidgets('an uploaded photo shows as done and is sent without text', (tester) async {
    await start(tester);
    expect(sendButton(tester).onPressed, isNull);
    photo('IMG_1.jpg');
    await attach(tester, 'Photo');
    expect(api.called('POST', '/v1/attachments'), hasLength(1));
    expect(gate.uploads.single.filename, 'IMG_1.jpg');
    expect(gate.uploads.single.contentType.mimeType, 'image/jpeg');
    expect(chip('IMG_1.jpg'), findsOneWidget);
    // A picked photo shows as its thumbnail once uploaded (no tick: the picture says what it is).
    expect(find.descendant(of: chip('IMG_1.jpg'), matching: find.byType(Image)), findsOneWidget);
    expect(find.descendant(of: chip('IMG_1.jpg'), matching: find.byType(CircularProgressIndicator)), findsNothing);
    expect(sendButton(tester).onPressed, isNotNull, reason: 'an attachment alone can be sent');

    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.body, '');
    expect(sent.single.ids, ['att1']);
    expect(chip('IMG_1.jpg'), findsNothing, reason: 'sent attachments leave the composer');
  });

  testWidgets('a document is uploaded from the file picker and sent with the text', (tester) async {
    await start(tester);
    pickers.files().pick = () async => MemoryPlatformFile('invoice.pdf', Uint8List.fromList([37, 80, 68, 70]));
    await attach(tester, 'File');
    expect(gate.uploads.single.filename, 'invoice.pdf');
    expect(gate.uploads.single.contentType.mimeType, 'application/pdf');
    await tester.enterText(find.byType(TextField), '  Here is the invoice  ');
    await tester.pump();
    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.body, 'Here is the invoice', reason: 'the draft is trimmed');
    expect(sent.single.ids, ['att1']);
    expect(draft(tester), isEmpty);
  });

  testWidgets('a failed upload shows its error, marks the chip and isn\'t sent', (tester) async {
    await start(tester, routes: {'POST /v1/attachments': http.Response('{"error":"Files can be up to 10 MB"}', 413)});
    photo('huge.jpg');
    await attach(tester, 'Photo');
    expect(find.text('Files can be up to 10 MB'), findsOneWidget);
    expect(find.descendant(of: chip('huge.jpg'), matching: glyph(Glyphs.alert)), findsOneWidget);
    expect(sendButton(tester).onPressed, isNull, reason: 'a failed attachment alone has nothing to send');

    await tester.enterText(find.byType(TextField), 'Anyway');
    await tester.pump();
    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.ids, isEmpty, reason: 'failed uploads are left out');
    expect(find.text('Files can be up to 10 MB'), findsNothing, reason: 'sending clears the error');
  });

  testWidgets('a type the API refuses fails before uploading', (tester) async {
    await start(tester);
    photo('IMG_2.heic', mimeType: 'image/heic');
    await attach(tester, 'Photo');
    expect(api.called('POST', '/v1/attachments'), isEmpty);
    expect(find.text('Attach an image, a PDF or a text file'), findsOneWidget);
    expect(find.descendant(of: chip('IMG_2.heic'), matching: glyph(Glyphs.alert)), findsOneWidget);
  });

  testWidgets('a pending attachment can be removed before sending', (tester) async {
    await start(tester);
    photo('a.jpg');
    await attach(tester, 'Photo');
    photo('b.jpg');
    await attach(tester, 'Photo');
    expect(find.byType(InputChip), findsNWidgets(2));
    await tester.tap(find.descendant(of: chip('a.jpg'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(chip('a.jpg'), findsNothing);
    expect(chip('b.jpg'), findsOneWidget);
    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.ids, ['att2']);
  });

  testWidgets('a photo named by the picker (image_picker_…) shows as "Photo"', (tester) async {
    await start(tester);
    photo('image_picker_3F2A1B.jpg');
    await attach(tester, 'Photo');
    expect(chip('Photo'), findsOneWidget);
    expect(find.textContaining('image_picker_'), findsNothing);
  });

  testWidgets('send waits for uploads to finish', (tester) async {
    await start(tester);
    gate.hold = Completer<void>();
    photo('slow.jpg');
    await attach(tester, 'Photo');
    await tester.enterText(find.byType(TextField), 'With a photo');
    await tester.pump();
    expect(find.descendant(of: chip('slow.jpg'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(sendButton(tester).onPressed, isNull, reason: 'the upload is still running');
    await tester.tap(send, warnIfMissed: false);
    await pumpFrames(tester);
    expect(sent, isEmpty);

    gate.hold!.complete();
    await pumpFrames(tester);
    expect(find.descendant(of: chip('slow.jpg'), matching: find.byType(CircularProgressIndicator)), findsNothing);
    expect(find.descendant(of: chip('slow.jpg'), matching: find.byType(Image)), findsOneWidget);
    expect(sendButton(tester).onPressed, isNotNull);
    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.body, 'With a photo');
    expect(sent.single.ids, ['att1']);
  });

  testWidgets('Send hands the message over and empties the box at once, ready for the next', (tester) async {
    await start(tester);
    // The chat sends in the background: the composer doesn't wait for it.
    final reply = Completer<void>();
    onSend = (body, ids) {
      sent.add((body: body, ids: ids));
      return reply.future;
    };
    photo('keep.jpg');
    await attach(tester, 'Photo');
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(sent.single.body, 'Hello');
    expect(sent.single.ids, ['att1']);
    expect(draft(tester), isEmpty);
    expect(chip('keep.jpg'), findsNothing);
    expect(find.descendant(of: send, matching: find.byType(CircularProgressIndicator)), findsNothing);
    expect(tester.widget<IconButton>(find.ancestor(of: find.byTooltip('Attach'), matching: find.byType(IconButton))).onPressed, isNotNull);
    expect(sendButton(tester).onPressed, isNull, reason: 'nothing to send until something is typed');

    await tester.enterText(find.byType(TextField), 'And another');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(sent.map((m) => m.body), ['Hello', 'And another']);
    expect(sent.last.ids, isEmpty, reason: 'the photo went with the first message');
    reply.complete();
  });

  testWidgets('a sent photo is handed over with its bytes, for the bubble', (tester) async {
    await start(tester);
    final handed = <OutgoingAttachment>[];
    await tester.pumpWidget(
      harness(
        client,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Composer(onSend: (body, files) => handed.addAll(files)),
          ),
        ),
      ),
    );
    photo('pic.jpg');
    await attach(tester, 'Photo');
    await tester.tap(send);
    await tester.pump();
    expect(handed.single.id, 'att1');
    expect(handed.single.type, 'image/jpeg');
    expect(handed.single.bytes, Uint8List.fromList([1, 2, 3]));
  });

  testWidgets('a message takes at most 10 attachments, and the 11th is explained before picking', (tester) async {
    await start(tester);
    for (var i = 1; i <= 10; i++) {
      photo('p$i.jpg');
      await attach(tester, 'Photo');
    }
    expect(api.called('POST', '/v1/attachments'), hasLength(10));
    expect(find.byType(InputChip), findsNWidgets(10));

    await tester.tap(find.byTooltip('Attach a photo'));
    await pumpFrames(tester);
    expect(find.text('You can attach up to 10 files to a message'), findsOneWidget);
    expect(pickers.images().requests, hasLength(10));

    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.ids, [for (var i = 1; i <= 10; i++) 'att$i']);
  });

  testWidgets('removing a chip at the limit clears the limit message and makes room', (tester) async {
    await start(tester);
    for (var i = 1; i <= 10; i++) {
      photo('p$i.jpg');
      await attach(tester, 'Photo');
    }
    await tester.tap(find.byTooltip('Attach'));
    await pumpFrames(tester);
    expect(find.text('You can attach up to 10 files to a message'), findsOneWidget);

    await tester.tap(find.descendant(of: chip('p1.jpg'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(find.text('You can attach up to 10 files to a message'), findsNothing);
    photo('p11.jpg');
    await attach(tester, 'Photo');
    expect(chip('p11.jpg'), findsOneWidget);
    expect(find.byType(InputChip), findsNWidgets(10));
  });

  testWidgets('a cancelled pick adds nothing and says nothing', (tester) async {
    await start(tester);
    await attach(tester, 'Photo');
    await attach(tester, 'File');
    expect(pickers.images().requests, hasLength(1));
    expect(pickers.files().requests, hasLength(1));
    expect(find.byType(InputChip), findsNothing);
    expect(api.called('POST', '/v1/attachments'), isEmpty);
    final error = Theme.of(tester.element(find.byType(Composer))).colorScheme.error;
    expect(tester.widgetList<Text>(find.byType(Text)).where((t) => t.style?.color == error), isEmpty, reason: 'no error line');
  });

  testWidgets('denied photo access says how to allow it', (tester) async {
    await start(tester);
    pickers.images().pick = () async =>
        throw PlatformException(code: 'photo_access_denied', message: 'The user did not allow photo access.');
    await attach(tester, 'Photo');
    expect(find.text('Allow access to your photos in Settings to attach one'), findsOneWidget);
    expect(find.byType(InputChip), findsNothing);
    expect(api.called('POST', '/v1/attachments'), isEmpty);
    expect(tester.takeException(), isNull);

    photo('ok.jpg');
    await attach(tester, 'Photo');
    expect(find.text('Allow access to your photos in Settings to attach one'), findsNothing, reason: 'a new attachment clears it');
  });

  testWidgets('a picker that fails says so', (tester) async {
    await start(tester);
    pickers.images().pick = () async => throw StateError('boom');
    await attach(tester, 'Photo');
    expect(find.text('Couldn\'t open that file. Try again.'), findsOneWidget);
    pickers.files().pick = () async => throw PlatformException(code: 'file_picker_error');
    await attach(tester, 'File');
    expect(find.text('Couldn\'t open that file. Try again.'), findsOneWidget);
    expect(find.byType(InputChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a document of another type is refused with a reason', (tester) async {
    await start(tester);
    pickers.files().pick = () async => MemoryPlatformFile('report.docx', Uint8List(1));
    await attach(tester, 'File');
    expect(find.text('Attach an image, a PDF or a text file'), findsOneWidget);
    expect(find.byType(InputChip), findsNothing);
    expect(api.called('POST', '/v1/attachments'), isEmpty);
  });

  testWidgets('a file over 10 MB fails before uploading', (tester) async {
    await start(tester);
    pickers.images().pick = () async => memoryPhoto('/tmp/big.jpg', Uint8List(10 * 1024 * 1024 + 1), mimeType: 'image/jpeg');
    await attach(tester, 'Photo');
    expect(api.called('POST', '/v1/attachments'), isEmpty);
    expect(find.text('Files can be up to 10 MB'), findsOneWidget);
    expect(find.descendant(of: chip('big.jpg'), matching: glyph(Glyphs.alert)), findsOneWidget);
  });

  testWidgets('a document over 10 MB is refused without being read', (tester) async {
    await start(tester);
    final huge = UnreadablePlatformFile('scan.pdf', 400 * 1024 * 1024);
    pickers.files().pick = () async => huge;
    await attach(tester, 'File');
    expect(huge.reads, 0, reason: 'reading it could run the app out of memory');
    expect(find.text('Files can be up to 10 MB'), findsOneWidget);
    expect(find.descendant(of: chip('scan.pdf'), matching: glyph(Glyphs.alert)), findsOneWidget);
    expect(api.called('POST', '/v1/attachments'), isEmpty);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField), 'Here it is');
    await tester.pump();
    await tester.tap(send);
    await pumpFrames(tester);
    expect(sent.single.ids, isEmpty, reason: 'the refused file isn\'t sent');
  });

  testWidgets('a photo over 10 MB is refused without being read', (tester) async {
    await start(tester);
    final huge = UnreadablePhoto('/tmp/loop.gif', 400 * 1024 * 1024, mimeType: 'image/gif');
    pickers.images().pick = () async => huge;
    await attach(tester, 'Photo');
    expect(huge.reads, 0);
    expect(find.text('Files can be up to 10 MB'), findsOneWidget);
    expect(find.descendant(of: chip('loop.gif'), matching: glyph(Glyphs.alert)), findsOneWidget);
    expect(api.called('POST', '/v1/attachments'), isEmpty);
  });

  testWidgets('a document of exactly 10 MB, or just under, is uploaded', (tester) async {
    await start(tester);
    pickers.files().pick = () async => MemoryPlatformFile('exact.pdf', Uint8List(10 * 1024 * 1024));
    await attach(tester, 'File');
    pickers.files().pick = () async => MemoryPlatformFile('under.pdf', Uint8List(10 * 1024 * 1024 - 1));
    await attach(tester, 'File');
    expect(find.text('Files can be up to 10 MB'), findsNothing);
    expect(gate.uploads.map((f) => (f.filename, f.length)), [('exact.pdf', 10 * 1024 * 1024), ('under.pdf', 10 * 1024 * 1024 - 1)]);
    expect(find.descendant(of: chip('exact.pdf'), matching: glyph(Glyphs.check)), findsOneWidget);
    expect(find.descendant(of: chip('under.pdf'), matching: glyph(Glyphs.check)), findsOneWidget);
  });

  testWidgets('an oversized file that arrives once the message is full gets the limit message', (tester) async {
    await start(tester);
    // The buttons stop opening a picker at the limit, so the file picker has to be open already.
    final picking = Completer<PlatformFile?>();
    pickers.files().pick = () => picking.future;
    await attach(tester, 'File');
    for (var i = 1; i <= 10; i++) {
      photo('p$i.jpg');
      await attach(tester, 'Photo');
    }
    picking.complete(UnreadablePlatformFile('scan.pdf', 400 * 1024 * 1024));
    await pumpFrames(tester);
    expect(find.text('You can attach up to 10 files to a message'), findsOneWidget);
    expect(find.byType(InputChip), findsNWidgets(10));
    expect(chip('scan.pdf'), findsNothing);
  });

  testWidgets('removing a failed chip clears its error', (tester) async {
    await start(tester);
    photo('IMG_3.heic', mimeType: 'image/heic');
    await attach(tester, 'Photo');
    pickers.images().pick = () async => memoryPhoto('/tmp/big.jpg', Uint8List(10 * 1024 * 1024 + 1), mimeType: 'image/jpeg');
    await attach(tester, 'Photo');
    expect(find.text('Files can be up to 10 MB'), findsOneWidget);

    await tester.tap(find.descendant(of: chip('big.jpg'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(find.text('Files can be up to 10 MB'), findsNothing);
    expect(find.text('Attach an image, a PDF or a text file'), findsOneWidget, reason: 'the other failed chip\'s reason comes back');

    await tester.tap(find.descendant(of: chip('IMG_3.heic'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(find.text('Attach an image, a PDF or a text file'), findsNothing);
  });

  testWidgets('removing a chip whose upload failed clears its error', (tester) async {
    await start(tester, routes: {'POST /v1/attachments': http.Response('{"error":"Uploads are paused"}', 503)});
    photo('IMG_6.jpg');
    await attach(tester, 'Photo');
    expect(find.text('Uploads are paused'), findsOneWidget);
    expect(find.descendant(of: chip('IMG_6.jpg'), matching: glyph(Glyphs.alert)), findsOneWidget);

    await tester.tap(find.descendant(of: chip('IMG_6.jpg'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(find.byType(InputChip), findsNothing);
    expect(find.text('Uploads are paused'), findsNothing, reason: 'the error went with its attachment');
  });

  testWidgets('removing another chip keeps the error', (tester) async {
    await start(tester);
    photo('fine.jpg');
    await attach(tester, 'Photo');
    photo('IMG_4.heic', mimeType: 'image/heic');
    await attach(tester, 'Photo');
    await tester.tap(find.descendant(of: chip('fine.jpg'), matching: find.byTooltip('Delete')));
    await pumpFrames(tester);
    expect(find.text('Attach an image, a PDF or a text file'), findsOneWidget);
  });

  testWidgets('failed chips don\'t count towards the limit', (tester) async {
    await start(tester);
    photo('IMG_5.heic', mimeType: 'image/heic');
    await attach(tester, 'Photo');
    for (var i = 1; i <= 10; i++) {
      photo('p$i.jpg');
      await attach(tester, 'Photo');
    }
    expect(api.called('POST', '/v1/attachments'), hasLength(10));
    expect(find.byType(InputChip), findsNWidgets(11));
    expect(find.text('You can attach up to 10 files to a message'), findsNothing);
  });

  testWidgets('a disabled composer can\'t type, attach or send', (tester) async {
    await start(tester, enabled: false);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(tester.widget<IconButton>(find.ancestor(of: find.byTooltip('Attach'), matching: find.byType(IconButton))).onPressed, isNull);
    expect(
      tester.widget<IconButton>(find.ancestor(of: find.byTooltip('Attach a photo'), matching: find.byType(IconButton))).onPressed,
      isNull,
    );
    expect(sendButton(tester).onPressed, isNull);
  });
}
