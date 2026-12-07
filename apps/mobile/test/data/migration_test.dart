import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/mapping.dart';
import 'package:ourney_core/ourney_core.dart';

import 'data_test_helpers.dart';

void main() {
  test('v13 retries only checkpointed media replay refusals', () async {
    final file = File('${tempDir().path}/queue.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    const refusal =
        'OurneyException(forbidden: 403: new row violates row-level security policy)';
    for (final (id, payload, error) in [
      ('a', '{"id":"a","publicationStarted":true}', refusal),
      ('b', '{"id":"b","publicationStarted":false}', refusal),
      ('c', '{"id":"c","publicationStarted":true}', 'content_policy'),
      ('d', 'invalid', refusal),
      ('e', '{"id":"different","publicationStarted":true}', refusal),
    ]) {
      await old.customStatement(
        "INSERT INTO upload_queue(kind,entity_key,payload,dead,last_error,created_at) "
        "VALUES ('upsert_check_in',?,?,1,?,0)",
        ['checkin:$id', payload, error],
      );
    }
    await old.customStatement('PRAGMA user_version = 13');
    await old.close();
    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    final rows = await upgraded.select(upgraded.uploadQueue).get();
    expect(rows.where((r) => !r.dead).map((r) => r.entityKey), ['checkin:a']);
    expect(rows.where((r) => r.dead), hasLength(4));
  });

  test(
    'v11 adds private photo pins without changing existing photos',
    () async {
      final file = File('${tempDir().path}/ourney.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO check_ins(id,journey_id,user_id,local_date,captured_at,photo_path,thumb_path) VALUES ('p','j','me','2026-01-01',0,'source','thumb')",
      );
      await old.customStatement('DROP TABLE photo_pins');
      await _dropRangeColumns(old, 11);
      await old.customStatement('PRAGMA user_version = 11');
      await old.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect((await db.select(db.checkIns).getSingle()).photoPath, 'source');
      expect(await db.select(db.photoPins).get(), isEmpty);
    },
  );
  test(
    'v12 upgrade preserves a prepared bad-date row without granting consent',
    () async {
      final file = File('${tempDir().path}/legacy_import.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO import_jobs (id,title,emoji,template_id,start_date,end_date,timezone,phase,owner_id,created_at) VALUES ('j','Album','x','travel','2024-02-01','2024-02-05','UTC','done','u',0)",
      );
      await old.customStatement(
        "INSERT INTO import_job_photos (id,job_id,position,local_date,seconds_of_day,state,failure,photo_file,thumb_file,caption) VALUES ('p','j',1,'2024-02-01',43200,'failed','bad_date','kept.jpg','thumb.jpg','Original')",
      );
      await _dropRangeColumns(old, 12);
      await old.customStatement('PRAGMA user_version = 12');
      await old.close();

      final upgraded = AppDatabase(NativeDatabase(file));
      addTearDown(upgraded.close);
      final photo = await upgraded.select(upgraded.importJobPhotos).getSingle();
      expect(
        (photo.id, photo.failure, photo.localDate),
        ('p', 'bad_date', const LocalDate(2024, 2, 1)),
      );
      expect(
        (photo.photoFile, photo.thumbFile, photo.caption),
        ('kept.jpg', 'thumb.jpg', 'Original'),
      );
      expect((photo.approvedStart, photo.approvedEnd), (null, null));
      expect(
        (await upgraded.select(upgraded.importJobs).getSingle()).phase,
        'done',
      );
    },
  );

  test('v1 → v5 adds journeys.origin (existing rows are live)', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File('${tempDir().path}/ourney.sqlite');

    // Build the current schema, then turn it back into v1: no origin column.
    final v2 = AppDatabase(NativeDatabase(file));
    await v2.customSelect('select 1').get();
    await v2.customStatement(
      'insert into journeys (id, owner_id, kind, template_id, title, emoji, '
      "start_date, timezone, visibility, status) values ('j1', 'u1', 'solo', "
      "'custom', 'Old', '🔥', '2026-01-01', 'UTC', 'private', 'active')",
    );
    await v2.customStatement('alter table journeys drop column origin');
    await _dropV3Columns(v2);
    await _setLegacyVersion(v2, 1);
    await v2.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final row = await db.select(db.journeys).getSingle();
    expect(row.origin, 'live');
    expect(journeyFromRow(row).origin, JourneyOrigin.live);
    final version = await db.customSelect('pragma user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });

  test('v2 → v3 adds extras, partner photo and couple names', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File('${tempDir().path}/ourney_v2.sqlite');
    final v3 = AppDatabase(NativeDatabase(file));
    await v3.customSelect('select 1').get();
    await v3.customStatement(
      'insert into journeys (id, owner_id, kind, template_id, title, emoji, '
      "start_date, timezone, visibility, status) values ('j1', 'u1', 'solo', "
      "'custom', 'Old', '🔥', '2026-01-01', 'UTC', 'private', 'active')",
    );
    await v3.customStatement(
      'insert into check_ins (id, journey_id, user_id, local_date, captured_at, '
      "photo_path, thumb_path) values ('c1', 'j1', 'u1', '2026-01-01', 0, 'p', 't')",
    );
    await _dropV3Columns(v3);
    await _setLegacyVersion(v3, 2);
    await v3.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final check = await db.select(db.checkIns).getSingle();
    expect(check.extras, '{}');
    expect(check.partnerPhotoPath, isNull);
    final journey = await db.select(db.journeys).getSingle();
    expect(journey.coupleSelfName, isNull);
    expect(journey.couplePartnerName, isNull);
  });

  test('v3 → v4 adds membership pin and hide_extras (default off)', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File('${tempDir().path}/ourney_v3.sqlite');
    final v4 = AppDatabase(NativeDatabase(file));
    await v4.customSelect('select 1').get();
    await v4.customStatement(
      'insert into memberships (journey_id, user_id, role, status, joined_at) '
      "values ('j1', 'u1', 'owner', 'active', 0)",
    );
    await v4.customStatement('alter table memberships drop column hide_extras');
    await v4.customStatement('alter table memberships drop column pinned');
    await _dropV5Columns(v4);
    await _setLegacyVersion(v4, 3);
    await v4.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final m = await db.select(db.memberships).getSingle();
    expect(m.hideExtras, isFalse);
    expect(m.pinned, isFalse);
  });

  test('v4 to v5 adds journey layout, cover, colour, reminder, dna', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File('${tempDir().path}/ourney_v4.sqlite');
    final v5 = AppDatabase(NativeDatabase(file));
    await v5.customSelect('select 1').get();
    await v5.customStatement(
      'insert into journeys (id, owner_id, kind, template_id, title, emoji, '
      'start_date, timezone, visibility, status) values '
      "('j1', 'u1', 'solo', 'custom', 'T', 'x', '2026-01-01', 'UTC', "
      "'private', 'active')",
    );
    await _dropV5Columns(v5);
    await _setLegacyVersion(v5, 4);
    await v5.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final j = await db.select(db.journeys).getSingle();
    expect(j.layout, isNull);
    expect(j.dna, isNull);
  });

  test('v5 to v6 drops the one-check-in-per-day unique (bug #2)', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final file = File('${tempDir().path}/ourney_v5.sqlite');
    final v6 = AppDatabase(NativeDatabase(file));
    await v6.customSelect('select 1').get();
    // Rebuild check_ins with the v5 table-level UNIQUE.
    final ddl = await v6
        .customSelect(
          "select sql from sqlite_master where type = 'table' "
          "and name = 'check_ins'",
        )
        .getSingle();
    final sql = ddl.data['sql'] as String;
    final v5Sql =
        '${sql.substring(0, sql.lastIndexOf(')'))}, '
        'UNIQUE (journey_id, user_id, local_date))';
    await v6.customStatement('drop table check_ins');
    await v6.customStatement(v5Sql);
    await v6.customStatement(
      'insert into check_ins (id, journey_id, user_id, local_date, captured_at, '
      "photo_path, thumb_path) values ('c1', 'j1', 'u1', '2026-01-01', 0, 'p', 't')",
    );
    await expectLater(
      v6.customStatement(
        'insert into check_ins (id, journey_id, user_id, local_date, '
        "captured_at, photo_path, thumb_path) values ('c2', 'j1', 'u1', "
        "'2026-01-01', 1, 'p2', 't2')",
      ),
      throwsA(anything),
      reason: 'the v5 shape really rejects a second photo',
    );
    await _setLegacyVersion(v6, 5);
    await v6.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    await db.customStatement(
      'insert into check_ins (id, journey_id, user_id, local_date, captured_at, '
      "photo_path, thumb_path) values ('c2', 'j1', 'u1', '2026-01-01', 1, 'p2', 't2')",
    );
    final rows = await db.select(db.checkIns).get();
    expect(rows.map((r) => r.id), unorderedEquals(['c1', 'c2']));
    final index = await db
        .customSelect(
          "select name from sqlite_master where type = 'index' "
          "and name = 'check_ins_journey_idx'",
        )
        .get();
    expect(index, hasLength(1));
  });

  test('v6 to v8 adds the durable import job tables', () async {
    final dir = Directory.systemTemp.createTempSync('ourney_mig_v7');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final v7 = AppDatabase(NativeDatabase(file));
    // Rows a v6 install already had.
    await v7.customStatement(
      'insert into journeys (id, owner_id, kind, template_id, title, emoji, '
      'start_date, timezone, visibility, status) values '
      "('j1', 'u1', 'solo', 'custom', 'T', 'x', '2026-01-01', 'UTC', "
      "'private', 'active')",
    );
    await v7.customStatement(
      'insert into check_ins (id, journey_id, user_id, local_date, captured_at, '
      "photo_path, thumb_path) values ('c1', 'j1', 'u1', '2026-01-01', 0, 'p', 't')",
    );
    await v7.customStatement(
      "insert into profiles (id, username, display_name) values ('u1', 'linh', 'Linh')",
    );
    await v7.customStatement('alter table profiles drop column terms_version');
    await v7.customStatement('drop table import_job_photos');
    await v7.customStatement('drop table import_jobs');
    await _setLegacyVersion(v7, 6);
    await v7.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final tables = await db
        .customSelect(
          "select name from sqlite_master where type = 'table' "
          "and name like 'import_job%'",
        )
        .get();
    // The upgrade kept what was there.
    expect((await db.select(db.journeys).getSingle()).id, 'j1');
    expect((await db.select(db.checkIns).getSingle()).id, 'c1');
    expect((await db.select(db.profiles).getSingle()).termsVersion, 0);
    expect(
      tables.map((r) => r.data['name']),
      unorderedEquals(['import_jobs', 'import_job_photos']),
    );
    final idx = await db
        .customSelect(
          "select name from sqlite_master where type = 'index' "
          "and name = 'import_job_photos_job_pos'",
        )
        .get();
    expect(idx, hasLength(1));
    final coverColumn = await db
        .customSelect(
          "SELECT name FROM pragma_table_info('import_jobs') WHERE name = 'cover_photo_id'",
        )
        .get();
    expect(coverColumn, hasLength(1));
    expect(
      await db.customSelect('SELECT caption FROM import_job_photos').get(),
      isEmpty,
    );
  });

  test('v7 to v8 preserves a job photo with a null caption', () async {
    final file = File('${tempDir().path}/caption.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    await old.customStatement(
      "INSERT INTO import_jobs (id,title,emoji,template_id,start_date,end_date,timezone,phase,owner_id,created_at) VALUES ('j','T','x','custom','2024-01-01','2024-01-01','UTC','preparing','u',0)",
    );
    await old.customStatement(
      "INSERT INTO import_job_photos (id,job_id,position,local_date,seconds_of_day,state) VALUES ('p','j',0,'2024-01-01',43200,'pending')",
    );
    await old.customStatement(
      'ALTER TABLE import_job_photos DROP COLUMN caption',
    );
    await _setLegacyVersion(old, 7);
    await old.close();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final photo = await db.select(db.importJobPhotos).getSingle();
    expect(photo.id, 'p');
    expect(photo.caption, isNull);
    expect((await db.select(db.importJobs).getSingle()).id, 'j');
  }, timeout: const Timeout(Duration(seconds: 30)));

  test(
    'v8 to v10 adds missing import columns and refreshes moderation',
    () async {
      final file = File('${tempDir().path}/moderation.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO check_ins (id,journey_id,user_id,local_date,captured_at,photo_path,thumb_path,caption) VALUES ('c','j','u','2024-01-01',0,'p','t','Caption')",
      );
      await old.writeCursor('check_ins', 'remote check-ins cursor');
      await old.writeCursor('journeys', 'remote journeys cursor');
      await old.customStatement('ALTER TABLE check_ins DROP COLUMN moderated');
      await old.customStatement(
        'ALTER TABLE import_jobs DROP COLUMN cover_photo_id',
      );
      await old.customStatement(
        'ALTER TABLE import_job_photos DROP COLUMN date_source',
      );
      await old.customStatement(
        "INSERT INTO import_jobs (id,title,emoji,template_id,start_date,end_date,timezone,phase,owner_id,created_at) VALUES ('j','T','x','custom','2024-01-01','2024-01-01','UTC','preparing','u',0)",
      );
      await old.customStatement(
        "INSERT INTO import_job_photos (id,job_id,position,local_date,seconds_of_day,state) VALUES ('p','j',0,'2024-01-01',43200,'pending')",
      );
      await _setLegacyVersion(old, 8);
      await old.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final photo = await db.select(db.checkIns).getSingle();
      expect(photo.id, 'c');
      expect(photo.caption, 'Caption');
      expect(photo.moderated, isFalse);
      expect((await db.select(db.importJobs).getSingle()).coverPhotoId, isNull);
      expect(
        (await db.select(db.importJobPhotos).getSingle()).dateSource,
        isNull,
      );
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        db.schemaVersion,
      );
      expect(await db.readCursor('check_ins'), isNull);
      expect(await db.readCursor('journeys'), 'remote journeys cursor');
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    'v9 to v10 keeps an import job without a cover or date source',
    () async {
      final file = File('${tempDir().path}/import_cover.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await old.customStatement(
        'ALTER TABLE import_jobs DROP COLUMN cover_photo_id',
      );
      await old.customStatement(
        'ALTER TABLE import_job_photos DROP COLUMN date_source',
      );
      await old.customStatement(
        'INSERT INTO import_jobs (id, title, emoji, template_id, start_date, '
        'end_date, timezone, phase, owner_id, created_at) VALUES '
        "('j', 'T', 'x', 'custom', '2024-01-01', '2024-01-01', 'UTC', "
        "'preparing', 'u', 0)",
      );
      await old.customStatement(
        'INSERT INTO import_job_photos (id, job_id, position, local_date, '
        "seconds_of_day, state) VALUES ('p', 'j', 0, '2024-01-01', 43200, "
        "'pending')",
      );
      await _setLegacyVersion(old, 9);
      await old.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final job = await db.select(db.importJobs).getSingle();
      expect(job.id, 'j');
      expect(job.coverPhotoId, isNull);
      final photo = await db.select(db.importJobPhotos).getSingle();
      expect(photo.id, 'p');
      expect(photo.dateSource, isNull);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.single, db.schemaVersion);
    },
  );

  test('fresh v10 import cover and date source columns are nullable', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final coverColumn = await db
        .customSelect(
          'SELECT type, "notnull" FROM pragma_table_info(\'import_jobs\') '
          "WHERE name = 'cover_photo_id'",
        )
        .getSingle();
    final sourceColumn = await db
        .customSelect(
          'SELECT type, "notnull" FROM pragma_table_info(\'import_job_photos\') '
          "WHERE name = 'date_source'",
        )
        .getSingle();
    expect(coverColumn.data, {'type': 'TEXT', 'notnull': 0});
    expect(sourceColumn.data, {'type': 'TEXT', 'notnull': 0});
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
  });

  test('existing v7 database without import_job_photos_job_pos index receives it on open (FS-34)', () async {
    final dir = Directory.systemTemp.createTempSync('ourney_mig_v7_idx');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final initial = AppDatabase(NativeDatabase(file));
    await initial.customStatement(
      'drop index if exists import_job_photos_job_pos',
    );
    await _setLegacyVersion(initial, 7);
    await initial.close();

    final reopened = AppDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final idx = await reopened
        .customSelect(
          "select name from sqlite_master where type = 'index' "
          "and name = 'import_job_photos_job_pos'",
        )
        .get();
    expect(idx, hasLength(1));
  });
}

/// The historical schemas used by these fixtures predate local milestones.
Future<void> _setLegacyVersion(AppDatabase db, int version) async {
  await db.customStatement('DROP TABLE photo_pins');
  await db.customStatement('DROP TABLE milestone_photos');
  await db.customStatement('DROP TABLE journey_milestones');
  await _dropRangeColumns(db, version);
  await db.customStatement('PRAGMA user_version = $version');
}

Future<void> _dropRangeColumns(AppDatabase db, int version) async {
  await db.customStatement('ALTER TABLE journeys DROP COLUMN import_end_date');
  if (version >= 7) {
    await db.customStatement(
      'ALTER TABLE import_job_photos DROP COLUMN approved_start',
    );
    await db.customStatement(
      'ALTER TABLE import_job_photos DROP COLUMN approved_end',
    );
  }
}

/// Turns a current database back into the pre-0007 shape.
Future<void> _dropV3Columns(AppDatabase db) async {
  await db.customStatement('alter table memberships drop column hide_extras');
  await db.customStatement('alter table memberships drop column pinned');
  await db.customStatement('alter table check_ins drop column extras');
  await db.customStatement(
    'alter table check_ins drop column partner_photo_path',
  );
  await _dropV5Columns(db);
  await db.customStatement('alter table journeys drop column couple_self_name');
  await db.customStatement(
    'alter table journeys drop column couple_partner_name',
  );
}

/// Turns a current database back into the pre-0012 shape.
Future<void> _dropV5Columns(AppDatabase db) async {
  for (final c in ['layout', 'cover', 'color', 'reminder_time', 'dna']) {
    await db.customStatement('alter table journeys drop column $c');
  }
}
