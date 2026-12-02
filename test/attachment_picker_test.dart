import 'dart:typed_data';

import 'package:agent44/agent44.dart' show ConversationsApi;
import 'package:agent44/src/ui/messenger/attachment_picker.dart';
import 'package:file_picker/file_picker.dart' show FileType;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart' show ImageSource;

import 'support/fake_pickers.dart';

void main() {
  final pickers = useFakePickers();
  const limit = ConversationsApi.maxAttachmentBytes;
  Matcher tooLarge(String name) => throwsA(isA<AttachmentTooLargeException>().having((e) => e.name, 'name', name));

  group('pickPhoto', () {
    test('asks the library for a downscaled, re-encoded photo', () async {
      pickers.images().pick = () async => memoryPhoto('/tmp/IMG_0001.jpg', [1, 2, 3], mimeType: 'image/jpeg');
      final file = await pickPhoto();
      final (source, options) = pickers.images().requests.single;
      expect(source, ImageSource.gallery);
      expect(options.imageQuality, 85);
      expect(options.maxWidth, 2560);
      expect(options.maxHeight, 2560);
      expect(file!.name, 'IMG_0001.jpg');
      expect(file.bytes, Uint8List.fromList([1, 2, 3]));
      expect(file.contentType, 'image/jpeg');
    });

    test('the picker\'s content type wins over the name', () async {
      pickers.images().pick = () async => memoryPhoto('/tmp/photo.jpg', [1], mimeType: 'image/webp');
      expect((await pickPhoto())!.contentType, 'image/webp');
    });

    test('without a content type, the name decides, then JPEG', () async {
      pickers.images().pick = () async => memoryPhoto('/tmp/screen.PNG', [1]);
      expect((await pickPhoto())!.contentType, 'image/png');
      pickers.images().pick = () async => memoryPhoto('/tmp/IMG_0002.HEIC', [1]);
      expect((await pickPhoto())!.contentType, 'image/jpeg', reason: 'the picker re-encodes as JPEG');
    });

    test('cancelling picks nothing', () async {
      expect(await pickPhoto(), isNull);
      expect(pickers.images().requests, hasLength(1));
    });

    test('picker errors reach the caller', () async {
      pickers.images().pick = () async => throw StateError('photo access denied');
      await expectLater(pickPhoto(), throwsStateError);
    });

    test('a photo over the limit is refused without being read', () async {
      // An animated GIF keeps its frames, so the 2560 px cap doesn't bound its size.
      final huge = UnreadablePhoto('/tmp/loop.gif', 400 * 1024 * 1024, mimeType: 'image/gif');
      pickers.images().pick = () async => huge;
      await expectLater(pickPhoto(), tooLarge('loop.gif'));
      expect(huge.reads, 0);

      final justOver = UnreadablePhoto('/tmp/pano.jpg', limit + 1, mimeType: 'image/jpeg');
      pickers.images().pick = () async => justOver;
      await expectLater(pickPhoto(), tooLarge('pano.jpg'));
      expect(justOver.reads, 0);
    });

    test('a photo exactly at the limit is read', () async {
      pickers.images().pick = () async => memoryPhoto('/tmp/exact.jpg', Uint8List(limit), mimeType: 'image/jpeg');
      expect((await pickPhoto())!.bytes, hasLength(limit));
    });
  });

  group('pickDocument', () {
    test('offers PDFs, text and images, and reads the chosen file', () async {
      pickers.files().pick = () async => MemoryPlatformFile('invoice.pdf', Uint8List.fromList([37, 80, 68, 70]));
      final file = await pickDocument();
      final request = pickers.files().requests.single;
      expect(request.type, FileType.custom);
      expect(request.allowedExtensions, unorderedEquals(['pdf', 'txt', 'log', 'png', 'jpg', 'jpeg', 'webp', 'gif']));
      expect(file!.name, 'invoice.pdf');
      expect(file.contentType, 'application/pdf');
      expect(file.bytes, Uint8List.fromList([37, 80, 68, 70]));
    });

    test('maps each allowed extension to its content type', () async {
      final expected = {
        'notes.txt': 'text/plain',
        'crash.log': 'text/plain',
        'shot.png': 'image/png',
        'photo.JPEG': 'image/jpeg',
        'sticker.webp': 'image/webp',
        'loop.gif': 'image/gif',
      };
      for (final MapEntry(key: name, value: type) in expected.entries) {
        pickers.files().pick = () async => MemoryPlatformFile(name, Uint8List(1));
        expect((await pickDocument())!.contentType, type, reason: name);
      }
    });

    test('a file that can\'t be attached is refused, not taken for a cancel', () async {
      pickers.files().pick = () async => MemoryPlatformFile('report.docx', Uint8List(1));
      await expectLater(pickDocument(), throwsA(isA<UnsupportedAttachmentException>().having((e) => e.name, 'name', 'report.docx')));
    });

    test('a file over the limit is refused without being read', () async {
      final huge = UnreadablePlatformFile('scan.pdf', 400 * 1024 * 1024);
      pickers.files().pick = () async => huge;
      await expectLater(pickDocument(), tooLarge('scan.pdf'));
      expect(huge.reads, 0, reason: 'reading it could run the app out of memory');

      final justOver = UnreadablePlatformFile('crash.log', limit + 1);
      pickers.files().pick = () async => justOver;
      await expectLater(pickDocument(), tooLarge('crash.log'));
      expect(justOver.reads, 0);
    });

    test('a file at the limit or just under is read', () async {
      for (final size in [limit, limit - 1]) {
        final file = MemoryPlatformFile('manual.pdf', Uint8List(size));
        pickers.files().pick = () async => file;
        expect((await pickDocument())!.bytes, hasLength(size));
        expect(file.reads, 1);
      }
    });

    test('a file of unknown size is read, but only up to the limit', () async {
      final small = MemoryPlatformFile('notes.txt', Uint8List.fromList([104, 105]), sizeKnown: false);
      pickers.files().pick = () async => small;
      expect((await pickDocument())!.bytes, Uint8List.fromList([104, 105]));

      final exact = MemoryPlatformFile('exact.pdf', Uint8List(limit), sizeKnown: false);
      pickers.files().pick = () async => exact;
      expect((await pickDocument())!.bytes, hasLength(limit));

      final endless = EndlessPlatformFile('dump.log');
      pickers.files().pick = () async => endless;
      await expectLater(pickDocument(), tooLarge('dump.log'));
      expect(endless.chunks, 11, reason: 'stops reading at the first megabyte past the limit');
    });

    test('a file bigger than the picker said is still refused', () async {
      pickers.files().pick = () async => MemoryPlatformFile('grew.log', Uint8List(limit + 1), reportedLength: 12);
      await expectLater(pickDocument(), tooLarge('grew.log'));
    });

    test('a file of another type is refused for its type, whatever its size', () async {
      final huge = UnreadablePlatformFile('movie.mp4', 400 * 1024 * 1024);
      pickers.files().pick = () async => huge;
      await expectLater(pickDocument(), throwsA(isA<UnsupportedAttachmentException>()));
      expect(huge.reads, 0);
    });

    test('picker errors reach the caller', () async {
      pickers.files().pick = () async => throw PlatformException(code: 'file_picker_error');
      await expectLater(pickDocument(), throwsA(isA<PlatformException>()));
    });

    test('cancelling picks nothing', () async {
      expect(await pickDocument(), isNull);
      expect(pickers.files().requests, hasLength(1));
    });
  });
}
