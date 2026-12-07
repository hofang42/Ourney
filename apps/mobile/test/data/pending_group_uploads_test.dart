import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/data_context.dart' show checkinDraftDirName;
import 'package:ourney/data/data_layer.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/pending_group_uploads.dart';
import 'package:ourney/data/remote/remote_api.dart';
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney_core/ourney_core.dart';

import 'data_test_helpers.dart';

class _Remote extends FakeRemoteApi {
  final publishing = Completer<void>();
  final release = Completer<void>();
  bool hold = false;
  bool loseResponse = false;

  @override
  Future<void> upsert(
    String table,
    RemoteRow row, {
    required String onConflict,
    bool ignoreDuplicates = false,
  }) async {
    await super.upsert(table, row, onConflict: onConflict, ignoreDuplicates: ignoreDuplicates);
    if (table != 'check_ins') return;
    tables[table] = [
      ...?tables[table],
      {...row, 'updated_at': '2026-10-16T01:00:00Z'},
    ];
    if (hold) {
      publishing.complete();
      await release.future;
    }
    if (loseResponse) throw const OurneyException(OurneyErrorCode.offline);
  }
}

void main() {
  const me = 'bbbbbbbb-0000-4000-8000-000000000001';
  const journey = 'dddddddd-0000-4000-8000-000000000001';
  late Directory root;
  late AppDatabase db;
  late DataLayer layer;
  late _Remote remote;

  void open() {
    db = AppDatabase(NativeDatabase(File('${root.path}/db.sqlite')));
    layer = DataLayer.supabase(
      db: db,
      mediaRoot: Directory('${root.path}/media'),
      clock: testJourneyClock(TestClock(DateTime.utc(2026, 10, 16, 2))),
      remote: remote,
      autoSync: false,
      timer: RecordingTimers().call,
    );
  }

  setUp(() async {
    root = tempDir();
    remote = _Remote();
    open();
    addTearDown(() async {
      await layer.dispose();
      await db.close();
    });
    remote.tables['journeys'] = [
      journeyRow(journey, ownerId: me, kind: 'group', visibility: 'group'),
    ];
    remote.tables['memberships'] = [membershipRow(journey, me)];
    await layer.syncNow();
    remote.failure = const OurneyException(OurneyErrorCode.offline);
  });

  Future<CheckIn> post(String name) async {
    final files = fakeCapture(root, name);
    final photo = await layer.checkIns.submit(
      CheckInDraft(
        journeyId: journey,
        capturedAt: DateTime.utc(2026, 10, 16, 1),
        photoFile: files.photo,
        thumbFile: files.thumb,
        fromLibrary: true,
        caption: name,
        metricValue: 12.5,
      ),
    );
    await layer.ctx.outbox!.flush();
    return photo;
  }

  for (final keep in [false, true]) {
    test(
      'withdraw one of two group posts, reopen SQLite and reconnect (keep: $keep)',
      () async {
        final a = await post('private');
        final b = await post('send');
        final uploads = PendingGroupUploads(layer.ctx);
        expect(await uploads.watch(a.id).first, isTrue);
        final draftsDir = Directory('${root.path}/$checkinDraftDirName');
        final storage = CheckinDraftStorage(draftsDir, me);
        final files = LocalDraftFiles(rootsOf: () async => [draftsDir.path]);
        final drafts = CheckinDrafts(files, storage);
        expect(
          await uploads.withdraw(
            a,
            keep: keep ? drafts.keepWithdrawnPhoto : null,
          ),
          WithdrawResult.withdrawn,
        );
        drafts.dispose();
        expect(await uploads.watch(a.id).first, isFalse);
        expect(await uploads.watch(b.id).first, isTrue);
        expect(File(a.localPhotoFile!).existsSync(), isFalse);
        await layer.dispose();
        await db.close();
        open();
        final reopened = CheckinDrafts(files, storage);
        addTearDown(reopened.dispose);
        final privatePhoto = reopened.photoFor(journey);
        if (keep) {
          final draft = reopened.takeFor(privatePhoto!)!;
          expect(draft.caption, 'private');
          expect(draft.metric, '12.5');
          expect(privatePhoto.fromLibrary, isTrue);
          expect(File(privatePhoto.path).readAsBytesSync(), [1, 2, 3]);
        } else {
          expect(privatePhoto, isNull);
        }
        remote.failure = null;
        await layer.ctx.outbox!.flush(force: true);
        expect(remote.tables['check_ins']!.map((r) => r['id']), [b.id]);
        expect(
          remote.uploaded.keys,
          unorderedEquals([b.photoPath, b.thumbPath]),
        );
        expect((await db.select(db.checkIns).getSingle()).uploaded, isTrue);
        expect(await db.select(db.uploadQueue).get(), isEmpty);
      },
    );
  }

  test(
    'two withdrawn photos remain separate private drafts after restart',
    () async {
      final photos = [await post('first'), await post('second')];
      final uploads = PendingGroupUploads(layer.ctx);
      final dir = Directory('${root.path}/$checkinDraftDirName');
      final files = LocalDraftFiles(rootsOf: () async => [dir.path]);
      final storage = CheckinDraftStorage(dir, me);
      final drafts = CheckinDrafts(files, storage);
      for (final photo in photos) {
        expect(
          await uploads.withdraw(photo, keep: drafts.keepWithdrawnPhoto),
          WithdrawResult.withdrawn,
        );
      }
      drafts.dispose();
      final reopened = CheckinDrafts(files, storage);
      addTearDown(reopened.dispose);
      final captions = <String>{};
      for (var i = 0; i < 2; i++) {
        final photo = reopened.photoFor(journey)!;
        final draft = reopened.takeFor(photo)!;
        expect(File(photo.path).existsSync(), isTrue);
        captions.add(draft.caption);
        reopened.save(draft);
        reopened.discard(journey);
      }
      expect(captions, {'first', 'second'});
      expect(reopened.photoFor(journey), isNull);
    },
  );

  test(
    'private copy failure or a changed account preserves the send',
    () async {
      final a = await post('waiting');
      final uploads = PendingGroupUploads(layer.ctx);
      await expectLater(
        uploads.withdraw(
          a,
          keep: (_) async => throw const FileSystemException('full'),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await uploads.watch(a.id).first, isTrue);
      expect(File(a.localPhotoFile!).existsSync(), isTrue);
      remote.userId = 'other';
      expect(await uploads.watch(a.id).first, isFalse);
      expect(await uploads.withdraw(a), WithdrawResult.unavailable);
      expect((await db.select(db.uploadQueue).get()), hasLength(1));
    },
  );

  test(
    'confirmation during an active send waits and reports delivered',
    () async {
      final a = await post('in flight');
      remote.failure = null;
      remote.hold = true;
      final flushing = layer.ctx.outbox!.flush(force: true);
      await remote.publishing.future;
      final withdrawing = PendingGroupUploads(layer.ctx).withdraw(
        a,
        keep: (_) async => fail('must not create a draft after delivery'),
      );
      remote.release.complete();
      await flushing;
      expect(await withdrawing, WithdrawResult.sent);
      expect((await db.select(db.checkIns).getSingle()).uploaded, isTrue);
    },
  );

  test(
    'lost publication response does not report a false withdrawal',
    () async {
      final a = await post('partial');
      remote.failure = null;
      remote.loseResponse = true;
      await layer.ctx.outbox!.flush(force: true);
      expect((await db.select(db.checkIns).getSingle()).uploaded, isFalse);
      final uploads = PendingGroupUploads(layer.ctx);
      remote.failure = const OurneyException(OurneyErrorCode.offline);
      expect(await uploads.withdraw(a), WithdrawResult.unconfirmed);
      remote.failure = null;
      expect(await uploads.withdraw(a), WithdrawResult.sent);
      expect(await uploads.watch(a.id).first, isTrue);
      expect(File(a.localPhotoFile!).existsSync(), isTrue);
    },
  );
}
