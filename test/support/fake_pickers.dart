import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart' hide PickedFile;

/// Stands in for the photo library: each pick runs [pick] and records its options.
class FakeImagePicker extends ImagePickerPlatform {
  Future<XFile?> Function() pick = () async => null;
  final requests = <(ImageSource, ImagePickerOptions)>[];

  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) {
    requests.add((source, options));
    return pick();
  }
}

/// What one [FakeFilePicker.pickFile] call asked for.
class FilePickRequest {
  FilePickRequest(this.type, this.allowedExtensions);
  final FileType type;
  final List<String>? allowedExtensions;
}

/// Stands in for the system file picker: each pick runs [pick] and records its filter.
class FakeFilePicker extends FilePickerPlatform {
  Future<PlatformFile?> Function() pick = () async => null;
  final requests = <FilePickRequest>[];

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) {
    requests.add(FilePickRequest(type, allowedExtensions));
    return pick();
  }
}

/// An in-memory picked file. It reports its real size unless [reportedLength] says otherwise,
/// or nothing at all with [sizeKnown] off, and counts how often its bytes were asked for.
final class MemoryPlatformFile extends PlatformFile {
  MemoryPlatformFile(this.name, this.bytes, {this.sizeKnown = true, int? reportedLength}) : _reportedLength = reportedLength;

  @override
  final String name;
  final Uint8List bytes;

  /// Off for a picker that couldn't find out the file's size.
  final bool sizeKnown;
  final int? _reportedLength;

  /// How many times the bytes were read, whole or as a stream.
  int reads = 0;

  @override
  Uri get uri => Uri.file('/picked/$name');

  @override
  XFile get xFile => XFile.fromData(bytes, path: '/picked/$name');

  @override
  int? lengthSync() => sizeKnown ? _reportedLength ?? bytes.length : null;

  @override
  Future<int?> length() async => lengthSync();

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() {
    reads++;
    return Stream.value(bytes);
  }
}

/// A picked file of [size] bytes that nothing may read: every way to its bytes throws, and
/// is counted in [reads]. For files too big to hold in a test, or in a phone's memory.
final class UnreadablePlatformFile extends PlatformFile {
  UnreadablePlatformFile(this.name, this.size);

  @override
  final String name;
  final int size;
  int reads = 0;

  Never _read() {
    reads++;
    throw StateError('$name ($size bytes) was read into memory');
  }

  @override
  Uri get uri => Uri.file('/picked/$name');

  @override
  XFile get xFile => _read();

  @override
  int? lengthSync() => size;

  @override
  Future<int?> length() async => size;

  @override
  Future<Uint8List> readAsBytes() async => _read();

  @override
  Stream<Uint8List> readAsByteStream() => _read();
}

/// A picked file of unknown size that hands out [chunk]-byte pieces for as long as it's
/// read, counting them in [chunks].
final class EndlessPlatformFile extends PlatformFile {
  EndlessPlatformFile(this.name, {this.chunk = 1024 * 1024});

  @override
  final String name;
  final int chunk;
  int chunks = 0;

  @override
  Uri get uri => Uri.file('/picked/$name');

  @override
  XFile get xFile => throw UnsupportedError('$name has no end to read to');

  @override
  int? lengthSync() => null;

  @override
  Future<int?> length() async => null;

  @override
  Future<Uint8List> readAsBytes() async => throw StateError('$name was read into memory whole');

  @override
  Stream<Uint8List> readAsByteStream() async* {
    while (true) {
      chunks++;
      yield Uint8List(chunk);
    }
  }
}

/// An in-memory photo, named after the last segment of [path].
XFile memoryPhoto(String path, List<int> bytes, {String? mimeType}) =>
    XFile.fromData(Uint8List.fromList(bytes), path: path, mimeType: mimeType);

/// A photo of [size] bytes that nothing may read: reading it throws, and is counted in [reads].
class UnreadablePhoto extends XFile {
  UnreadablePhoto(super.path, this.size, {super.mimeType});

  final int size;
  int reads = 0;

  Never _read() {
    reads++;
    throw StateError('$path ($size bytes) was read into memory');
  }

  @override
  Future<int> length() async => size;

  @override
  Future<Uint8List> readAsBytes() async => _read();

  @override
  Stream<Uint8List> openRead([int? start, int? end]) => _read();
}

/// Installs fresh fake pickers for each test and puts the real ones back after.
({FakeImagePicker Function() images, FakeFilePicker Function() files}) useFakePickers() {
  late FakeImagePicker images;
  late FakeFilePicker files;
  late ImagePickerPlatform realImages;
  late FilePickerPlatform realFiles;
  setUp(() {
    realImages = ImagePickerPlatform.instance;
    realFiles = FilePickerPlatform.instance;
    ImagePickerPlatform.instance = images = FakeImagePicker();
    FilePickerPlatform.instance = files = FakeFilePicker();
  });
  tearDown(() {
    ImagePickerPlatform.instance = realImages;
    FilePickerPlatform.instance = realFiles;
  });
  return (images: () => images, files: () => files);
}
