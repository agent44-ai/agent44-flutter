import 'dart:io';

import 'package:agent44/src/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sdkVersion matches the pubspec version', () {
    // flutter test runs from the package root.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec);

    expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
    expect(sdkVersion, match!.group(1), reason: 'update lib/src/version.dart when you bump pubspec.yaml');
  });

  test('the CHANGELOG has an entry for this version', () {
    final changelog = File('CHANGELOG.md').readAsStringSync();

    expect(changelog, contains('## $sdkVersion\n'));
  });
}
