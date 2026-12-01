@TestOn('vm')
library;

import 'dart:io';

import 'package:service/feather.dart';
import 'package:test/test.dart';

void main() {
  // The Overview of the console shows it: a release must bump both
  test('Should have the version of pubspec.yaml in FeatherIO.version', () {
    final version = RegExp(
      r'^version: (\S+)$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    expect(FeatherIO.version, version);
  });
}
