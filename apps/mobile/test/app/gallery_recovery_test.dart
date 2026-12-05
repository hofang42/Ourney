import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/app/gallery_recovery.dart';

import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'process recreation delivers the original pick to exactly one consumer',
    () async {
      final prefs = await testPrefs();
      final live = GalleryRecovery(prefs, () async => [], () => 'alice');
      final opened = Completer<void>();
      final platform = Completer<String?>();
      final first = live.pick(GalleryPurpose.checkin, () {
        opened.complete();
        return platform.future;
      }, journeyId: 'journey-a');
      await opened.future;
      final persisted = prefs.getString(GalleryRecovery.prefsKey)!;
      expect(jsonDecode(persisted), {
        'owner': 'alice',
        'flow': 'checkin',
        'journey': 'journey-a',
      });
      expect(
        await live.pick(
          GalleryPurpose.importAlbum,
          () => fail('second launch'),
        ),
        isNull,
      );
      final restartedPrefs = await testPrefs({
        GalleryRecovery.prefsKey: persisted,
      });
      var reads = 0;
      final restarted = GalleryRecovery(restartedPrefs, () async {
        reads++;
        return [XFile('selected.jpg')];
      }, () => 'alice');
      await Future.wait([restarted.ready, restarted.ready]);
      expect(restarted.take(forImport: true), isNull);
      final recovered = restarted.take(forImport: false)!;
      expect(recovered.journeyId, 'journey-a');
      expect(recovered.files.single.path, 'selected.jpg');
      expect(restarted.take(forImport: false), isNull);
      expect(restartedPrefs.containsKey(GalleryRecovery.prefsKey), isFalse);
      expect(reads, 1);
      platform.complete(null);
      expect(await first, isNull);
      expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
    },
  );

  test('a foreign account cannot claim a restored selection', () async {
    final prefs = await testPrefs({
      GalleryRecovery.prefsKey: '{"owner":"alice","flow":"importAlbum"}',
    });
    final recovery = GalleryRecovery(
      prefs,
      () async => [XFile('private')],
      () => 'bob',
    );
    await recovery.ready;
    expect(recovery.pending, isNull);
    expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
  });

  test(
    'account changes during recovery or a live pick drop the result',
    () async {
      final prefs = await testPrefs({
        GalleryRecovery.prefsKey: '{"owner":"alice","flow":"importAlbum"}',
      });
      final platform = Completer<List<XFile>>();
      final recovery = GalleryRecovery(
        prefs,
        () => platform.future,
        () => 'alice',
      );
      final restoring = recovery.ready;
      recovery.changeAccount();
      platform.complete([XFile('private')]);
      await restoring;
      expect(recovery.pending, isNull);
      final picked = await recovery.pick(GalleryPurpose.importAlbum, () async {
        expect(
          prefs.getString(GalleryRecovery.prefsKey),
          contains('importAlbum'),
        );
        recovery.changeAccount();
        return ['private'];
      });
      expect(picked, isNull);
      expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
    },
  );

  test('a picker error clears the intent and permits a fresh pick', () async {
    final prefs = await testPrefs();
    final recovery = GalleryRecovery(prefs, () async => [], () => 'alice');
    await expectLater(
      recovery.pick(GalleryPurpose.checkin, () async {
        throw StateError('picker');
      }, journeyId: 'a'),
      throwsStateError,
    );
    expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
    expect(
      await recovery.pick(GalleryPurpose.importAlbum, () async => ['a', 'b']),
      ['a', 'b'],
    );
    expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
  });
}
