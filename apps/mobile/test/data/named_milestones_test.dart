import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/local_store.dart';
import 'package:ourney/data/mapping.dart';
import 'package:ourney/data/media_store.dart';
import 'package:ourney/data/sync/sync_engine.dart' show ownerCursorKey;
import 'package:ourney/features/journeys/data/named_milestones.dart';
import 'package:ourney_core/ourney_core.dart';

import 'data_test_helpers.dart';

const _mine = (memberId: 'me', journeyId: 'first');
const _peer = (memberId: 'peer', journeyId: 'first');
const _other = (memberId: 'me', journeyId: 'second');

Future<void> _journey(AppDatabase db, String id) => db
    .into(db.journeys)
    .insert(journeyFromRemote(journeyRow(id, ownerId: 'me')));

Future<void> _photo(
  AppDatabase db,
  String id, {
  String journey = 'first',
  bool uploaded = true,
}) => db
    .into(db.checkIns)
    .insert(
      CheckInsCompanion.insert(
        id: id,
        journeyId: journey,
        userId: 'me',
        localDate: const LocalDate(2026, 1, 1),
        capturedAt: DateTime.utc(2026),
        photoPath: '$id.jpg',
        thumbPath: 'thumb-$id.jpg',
        uploaded: Value(uploaded),
      ),
    );

void main() {
  test('creating a milestone with an initial photo is atomic', () async {
    final db = memoryDb();
    final store = MilestoneStore(db);
    await db.customStatement(
      "INSERT INTO journeys (id, owner_id, kind, template_id, title, emoji, start_date, timezone, visibility, status) VALUES ('mine-j','a','solo','custom','A','','2026-01-01','UTC','private','active'), ('other-j','b','solo','custom','B','','2026-01-01','UTC','private','active')",
    );
    await db.customStatement(
      "INSERT INTO check_ins (id,journey_id,user_id,local_date,captured_at,photo_path,thumb_path) VALUES ('foreign-photo','other-j','b','2026-01-01',0,'p','t')",
    );
    const scope = (journeyId: 'mine-j', memberId: 'a');
    await expectLater(
      store.create(scope, 'Pipes', photoId: 'foreign-photo'),
      throwsStateError,
    );
    expect(await store.watch(scope).first, isEmpty);
    final id = await store.create(scope, 'Pipes', photoId: 'roster-only');
    final group = (await store.watch(scope).first).single;
    expect(group.id, id);
    expect(group.photoIds, {'roster-only'});
  });

  test('provider watches empty milestones, renames and assignments on the environment database', () async {
    final db = memoryDb();
    await _journey(db, 'first');
    final container = ProviderContainer(
      overrides: [
        dataEnvironmentProvider.overrideWithValue(
          DataEnvironment(db: db, mediaRoot: tempDir()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = namedMilestonesProvider(_mine);
    final emptyGroup = Completer<NamedMilestone>();
    final assigned = Completer<NamedMilestone>();
    container.listen(provider, (_, state) {
      final group = state.asData?.value.singleOrNull;
      if (group == null) return;
      if (group.photoIds.isEmpty && !emptyGroup.isCompleted) {
        emptyGroup.complete(group);
      }
      if (group.photoIds.contains('roster-only') && !assigned.isCompleted) {
        assigned.complete(group);
      }
    });
    expect(await container.read(provider.future), isEmpty);
    final store = container.read(milestoneStoreProvider);
    final id = await store.create(_mine, ' Weekend ');
    expect((await emptyGroup.future).id, id);
    expect((await emptyGroup.future).name, 'Weekend');
    await store.rename(_mine, id, 'New name');
    // A currently visible partner photo can precede its local check-in row.
    await store.adjustPhotos(_mine, id, add: {'roster-only'}, remove: {});
    final snapshot = await assigned.future;
    expect(snapshot.name, 'New name');
    expect(snapshot.photoIds, {'roster-only'});
    expect(() => snapshot.photoIds.clear(), throwsUnsupportedError);
    expect(await db.select(db.uploadQueue).get(), isEmpty);
  });

  test(
    'a known milestone ID cannot cross member or journey boundaries',
    () async {
      final db = memoryDb();
      await _journey(db, 'first');
      await _journey(db, 'second');
      await _photo(db, 'wrong-journey', journey: 'second');
      final store = MilestoneStore(db);
      final id = await store.create(_mine, 'Private');
      await store.adjustPhotos(_mine, id, add: {'private-photo'}, remove: {});
      for (final scope in [_peer, _other]) {
        expect(await store.watch(scope).first, isEmpty);
        await expectLater(store.rename(scope, id, 'Leaked'), throwsStateError);
        await expectLater(
          store.adjustPhotos(
            scope,
            id,
            add: {'new'},
            remove: {'private-photo'},
          ),
          throwsStateError,
        );
        final own = await store.create(scope, 'Private');
        expect(own, isNot(id));
        expect((await store.watch(scope).first).single.photoIds, isEmpty);
      }
      await expectLater(
        store.adjustPhotos(
          _mine,
          id,
          add: {'wrong-journey'},
          remove: {'private-photo'},
        ),
        throwsStateError,
      );
      await expectLater(store.rename(_mine, id, ' '), throwsArgumentError);
      final unchanged = (await store.watch(_mine).first).single;
      expect(unchanged.name, 'Private');
      expect(unchanged.photoIds, {'private-photo'});
    },
  );

  test(
    'concurrent deltas compose and a failed batch rolls back its removals',
    () async {
      final db = memoryDb();
      await _journey(db, 'first');
      final store = MilestoneStore(db);
      final id = await store.create(_mine, 'First day');
      await Future.wait([
        store.adjustPhotos(_mine, id, add: {'a', 'b'}, remove: {}),
        store.adjustPhotos(_mine, id, add: {'b', 'c'}, remove: {}),
      ]);
      expect((await store.watch(_mine).first).single.photoIds, {'a', 'b', 'c'});
      await store.adjustPhotos(
        _mine,
        id,
        add: {'a', 'b'},
        remove: {'b', 'absent'},
      );
      await db.customStatement(
        "CREATE TRIGGER fail_link BEFORE INSERT ON milestone_photos WHEN NEW.photo_id = 'fail' "
        "BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END",
      );
      await expectLater(
        store.adjustPhotos(_mine, id, add: {'new', 'fail'}, remove: {'a'}),
        throwsA(anything),
      );
      expect((await store.watch(_mine).first).single.photoIds, {'a', 'c'});
    },
  );

  test(
    'photo tombstones, journey purge and account wipe clean up their rows',
    () async {
      final db = memoryDb();
      await _journey(db, 'first');
      await _journey(db, 'second');
      await _photo(db, 'cached');
      final store = MilestoneStore(db);
      final cache = LocalStore(db, MediaFiles(tempDir()));
      final id = await store.create(_mine, 'One');
      final otherId = await store.create(_other, 'Two');
      await store.adjustPhotos(
        _mine,
        id,
        add: {'cached', 'roster-only', 'keep'},
        remove: {},
      );
      await store.adjustPhotos(
        _other,
        otherId,
        add: {'other-photo'},
        remove: {},
      );
      await cache.applyCheckInTombstone('roster-only');
      await cache.applyCheckInTombstone('cached');
      expect((await store.watch(_mine).first).single.photoIds, {'keep'});
      await cache.purgeJourney('first');
      expect(await store.watch(_mine).first, isEmpty);
      expect(
        (await db.select(db.milestonePhotos).getSingle()).photoId,
        'other-photo',
      );
      await db.wipe();
      expect(await db.select(db.journeyMilestones).get(), isEmpty);
      expect(await db.select(db.milestonePhotos).get(), isEmpty);
    },
  );

  test(
    'session expiry clears private rows even for a retained offline journey',
    () async {
      final db = memoryDb();
      final media = Directory('${tempDir().path}/media');
      final layer = supabaseLayer(
        db: db,
        media: media,
        clock: TestClock(DateTime.utc(2026)),
        remote: FakeRemoteApi(userId: 'me'),
      );
      await db.writeCursor(ownerCursorKey, 'me');
      await _journey(db, 'first');
      await _photo(db, 'offline', uploaded: false);
      final store = MilestoneStore(db);
      final id = await store.create(_mine, 'Private');
      await store.adjustPhotos(_mine, id, add: {'offline'}, remove: {});
      await layer.ctx.sync!.purgeSyncedOnSessionExpiry(
        draftsDir: Directory('${media.parent.path}/drafts'),
      );
      expect((await db.select(db.checkIns).getSingle()).id, 'offline');
      expect((await db.select(db.journeys).getSingle()).id, 'first');
      expect(await db.select(db.journeyMilestones).get(), isEmpty);
      expect(await db.select(db.milestonePhotos).get(), isEmpty);
    },
  );

  test(
    'v10 migration preserves cached data and milestone edits survive reopening',
    () async {
      final file = File('${tempDir().path}/v10.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await _journey(old, 'first');
      await _photo(old, 'existing');
      await old.customStatement('DROP TABLE photo_pins');
      await old.customStatement('DROP TABLE milestone_photos');
      await old.customStatement('DROP TABLE journey_milestones');
      await old.customStatement(
        'ALTER TABLE journeys DROP COLUMN import_end_date',
      );
      await old.customStatement(
        'ALTER TABLE import_job_photos DROP COLUMN approved_start',
      );
      await old.customStatement(
        'ALTER TABLE import_job_photos DROP COLUMN approved_end',
      );
      await old.customStatement('PRAGMA user_version = 10');
      await old.close();

      final upgraded = AppDatabase(NativeDatabase(file));
      final store = MilestoneStore(upgraded);
      expect(await store.watch(_mine).first, isEmpty);
      final id = await store.create(_mine, 'On disk');
      await store.adjustPhotos(_mine, id, add: {'existing'}, remove: {});
      await upgraded.close();
      final reopened = AppDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      final group = (await MilestoneStore(reopened).watch(_mine).first).single;
      expect(group.id, id);
      expect(group.name, 'On disk');
      expect(group.photoIds, {'existing'});
      expect(
        (await reopened.select(reopened.checkIns).getSingle()).id,
        'existing',
      );
      expect(
        (await reopened.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        reopened.schemaVersion,
      );
    },
  );
}
