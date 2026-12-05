import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/post_extras.dart';

import '../../data/data_test_helpers.dart' show tempDir;
import 'fakes.dart' show FakeDraftFiles;

void main() {
  test(
    'only the owner can recover a draft, including text after photo loss',
    () async {
      final directory = tempDir();
      final storage = CheckinDraftStorage(directory, 'first');
      final files = FakeDraftFiles();
      final source = File('${directory.path}/capture.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final first = CheckinDrafts(files, storage);
      final path = await first.retainCameraPhoto(source.path);
      final photo = CapturedPhoto(
        journeyId: 'site',
        path: path,
        capturedAt: DateTime.utc(2026, 8, 1),
        initialMetricValue: 12.5,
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
      second.save(recovered);
      second.discard('site');
      second.dispose();
      expect(CheckinDraftStorage(directory, 'first').read('site'), isNull);
    },
  );
}
