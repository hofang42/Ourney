import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/media_store.dart' show MediaWipe;

import 'data_test_helpers.dart';

void main() {
  test('tracked media cleanup finishes before removing its temp root', () {
    var availableDuringCleanup = false;
    addTearDown(() async {
      await MediaWipe.settled();
      expect(availableDuringCleanup, isTrue);
    });
    final root = tempDir();
    unawaited(
      MediaWipe.track(
        Future<void>.delayed(const Duration(milliseconds: 90), () {
          availableDuringCleanup = root.existsSync();
        }),
      ),
    );
  });
}
