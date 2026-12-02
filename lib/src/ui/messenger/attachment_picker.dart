import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/conversations_api.dart';

/// A file the user chose, before it's uploaded.
class PickedFile {
  const PickedFile({required this.bytes, required this.name, required this.contentType});
  final Uint8List bytes;
  final String name;
  final String contentType;
}

/// Thrown by [pickDocument] when the chosen file is a type that can't be attached, so
/// the composer can say so instead of treating it like a cancel.
class UnsupportedAttachmentException implements Exception {
  const UnsupportedAttachmentException(this.name);

  /// The chosen file's name.
  final String name;

  @override
  String toString() => 'UnsupportedAttachmentException: $name';
}

/// Thrown by [pickPhoto] and [pickDocument] when the chosen file is over
/// [ConversationsApi.maxAttachmentBytes], so the composer can say so without the file
/// ever being held in memory.
class AttachmentTooLargeException implements Exception {
  const AttachmentTooLargeException(this.name);

  /// The chosen file's name.
  final String name;

  @override
  String toString() => 'AttachmentTooLargeException: $name';
}

/// Reads the picked file [name], which the picker says is [size] bytes (null when it
/// can't tell), from [open]. A file over [ConversationsApi.maxAttachmentBytes] throws
/// [AttachmentTooLargeException] instead: a 400 MB PDF read whole can run a phone out
/// of memory just to be told it's too big.
Future<Uint8List> _readWithinLimit(String name, int? size, Stream<Uint8List> Function() open) async {
  const limit = ConversationsApi.maxAttachmentBytes;
  if (size != null && size > limit) throw AttachmentTooLargeException(name);
  // The size can be missing or wrong (a provider that doesn't report one, a file still
  // being written), so the read itself stops at the limit too.
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in open()) {
    if (bytes.length + chunk.length > limit) throw AttachmentTooLargeException(name);
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

/// Picks a photo from the library (re-encoded as JPEG, so HEIC photos can be sent). Null
/// when the user cancels; throws [AttachmentTooLargeException] for one still over the
/// limit after that: iOS keeps an animated GIF's frames, and Android hands back a file
/// it couldn't decode as it was.
Future<PickedFile?> pickPhoto() async {
  final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2560, maxHeight: 2560);
  if (image == null) return null;
  final bytes = await _readWithinLimit(image.name, await image.length(), image.openRead);
  final type = image.mimeType ?? ConversationsApi.contentTypeFor(image.name) ?? 'image/jpeg';
  return PickedFile(bytes: bytes, name: image.name, contentType: type);
}

/// Picks a PDF, text file or image from files. Null when the user cancels; throws
/// [UnsupportedAttachmentException] for a file of another type and
/// [AttachmentTooLargeException] for one over the limit, neither of which is read.
Future<PickedFile?> pickDocument() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['pdf', 'txt', 'log', 'png', 'jpg', 'jpeg', 'webp', 'gif'],
  );
  if (file == null) return null;
  final type = ConversationsApi.contentTypeFor(file.name);
  if (type == null) throw UnsupportedAttachmentException(file.name);
  final bytes = await _readWithinLimit(file.name, await file.length(), file.readAsByteStream);
  return PickedFile(bytes: bytes, name: file.name, contentType: type);
}
