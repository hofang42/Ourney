import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/post_extras.dart';

import '../../data/data_test_helpers.dart' show tempDir;
import 'fakes.dart' show FakeDraftFiles;

class _RemovalFailureStorage extends CheckinDraftStorage {
  _RemovalFailureStorage(super.root, super.userId);
  String? rejectRemoval;

  @override
  bool remove(CapturedPhoto photo) {
    if (photo.path == rejectRemoval) throw const FileSystemException('locked');
    return super.remove(photo);
  }
}

void main() {
  test(
    'replacing a withdrawn photo keeps its manifest beside the main draft',
    () async {
      final root = tempDir();
      final storage = _RemovalFailureStorage(root, 'local');
      final drafts = CheckinDrafts(FakeDraftFiles(), storage);
      addTearDown(drafts.dispose);
      final extras = PostExtrasController();
      addTearDown(extras.dispose);
      Future<CheckinDraft> make(String caption, int byte) async {
        final source = File('${root.path}/$byte.jpg')..writeAsBytesSync([byte]);
        return (
          photo: CapturedPhoto(
            journeyId: 'j1',
            path: await storage.copyPhoto(source.path),
            capturedAt: DateTime.utc(2026, 12, byte),
          ),
          caption: caption,
          metric: '',
          extras: extras.draft,
        );
      }

      final main = await make('main', 1);
      final old = await make('withdrawn', 2);
      final replacement = await make('replacement', 3);
      storage.save(main);
      storage.save(old, withdrawn: true);
      storage.rejectRemoval = old.photo.path;
      drafts.checkpoint(replacement, replacing: old.photo);
      final reopened = CheckinDraftStorage(root, 'local');
      expect(reopened.remove(old.photo), isFalse);
      expect(reopened.read('j1')?.photo.path, main.photo.path);
      expect(reopened.remove(main.photo), isTrue);
      final restored = reopened.read('j1')!;
      expect(restored.caption, replacement.caption);
      expect(File(restored.photo.path).readAsBytesSync(), [3]);
      expect(reopened.remove(restored.photo), isTrue);
      expect(reopened.read('j1'), isNull);
    },
  );

  test(
    'retake checkpoints survive restart while the editor owns the draft',
    () async {
      final directory = tempDir();
      final storage = CheckinDraftStorage(directory, 'owner');
      final files = FakeDraftFiles();
      final drafts = CheckinDrafts(files, storage);
      final extras = PostExtrasController()..pickMood('light');
      addTearDown(extras.dispose);
      addTearDown(drafts.dispose);
      Future<CapturedPhoto> capture(int byte) async {
        final source = File('${directory.path}/shot$byte.jpg')
          ..writeAsBytesSync([byte]);
        return CapturedPhoto(
          journeyId: 'walk',
          path: await drafts.retainPhoto(source.path),
          capturedAt: DateTime.utc(2026, 12, 1, 8, byte),
        );
      }

      final original = await capture(1);
      expect(drafts.takeFor(original), isNull);
      final replacement = await capture(2);
      for (final photo in [original, replacement]) {
        drafts.checkpoint((
          photo: photo,
          caption: 'Đi bộ',
          metric: '64,5',
          extras: extras.draft,
        ));
        expect(drafts.photoFor('walk'), isNull);
        final reopened = CheckinDrafts(files, storage);
        final restored = reopened.takeFor(photo)!;
        expect(
          File(restored.photo.path).readAsBytesSync(),
          photo == original ? [1] : [2],
        );
        expect(restored.photo.capturedAt, photo.capturedAt);
        expect(restored.caption, 'Đi bộ');
        expect(restored.metric, '64,5');
        expect(restored.extras.mood, 'light');
        reopened.dispose();
      }
      drafts.finish(replacement);
      expect(storage.read('walk'), isNull);
    },
  );

  test(
    'only the owner can recover a draft, including text after photo loss',
    () async {
      final directory = tempDir();
      final storage = CheckinDraftStorage(directory, 'first');
      final files = FakeDraftFiles();
      final source = File('${directory.path}/capture.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final first = CheckinDrafts(files, storage);
      final path = await first.retainPhoto(source.path);
      final photo = CapturedPhoto(
        journeyId: 'site',
        path: path,
        capturedAt: DateTime.utc(2026, 8, 1),
        initialMetricValue: 12.5,
        frontCamera: true,
      );
      final extras = PostExtrasController()..place.text = 'Kitchen';
      final draft = (
        photo: photo,
        caption: 'Pipe behind wall',
        metric: '12,5',
        extras: extras.draft,
      );
      first.save(draft);
      first.dispose();
      extras.dispose();

      final other = CheckinDraftStorage(directory, 'second');
      expect(other.read('site'), isNull);
      other.clear();
      final second = CheckinDrafts(files, storage);
      expect(File(second.photoFor('site')!.path).readAsBytesSync(), [1, 2, 3]);
      File(path).deleteSync();
      final recovered = second.takeFor(photo)!;
      expect(second.photoIsMissing(recovered.photo), isTrue);
      expect(recovered.caption, draft.caption);
      expect(recovered.metric, draft.metric);
      expect(recovered.extras, draft.extras);
      expect(recovered.photo.capturedAt, photo.capturedAt);
      expect(recovered.photo.initialMetricValue, photo.initialMetricValue);
      expect(recovered.photo.frontCamera, isTrue);
      second.save(recovered);
      second.discard('site');
      second.dispose();
      expect(CheckinDraftStorage(directory, 'first').read('site'), isNull);
    },
  );
}
