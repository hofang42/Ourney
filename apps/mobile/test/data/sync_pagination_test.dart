import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/data_layer.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/local_store.dart';
import 'package:ourney/data/media_store.dart' show MediaWipe;
import 'package:ourney/data/remote/remote_api.dart';
import 'package:ourney/data/sync/outbox.dart';
import 'package:ourney/data/sync/sync_engine.dart';
import 'package:ourney_core/ourney_core.dart';

import 'data_test_helpers.dart';

const _time = '2026-10-16T05:00:00.123456Z';
const _later = '2026-10-16T05:00:00.123457Z';
const _journey = 'group';

String _id(int i) => i.toString().padLeft(5, '0');

RemoteRow _checkIn(String id, {String time = _time}) => {
  'id': id,
  'user_id': 'peer',
  'journey_id': _journey,
  'local_date': '2026-10-16',
  'captured_at': time,
  'updated_at': time,
  'caption': id,
  'photo_path': 'checkins/group/peer/$id.jpg',
  'thumb_path': 'checkins/group/peer/${id}_t.jpg',
};

RemoteRow _reaction(String user) => {
  'checkin_id': _id(1),
  'user_id': user,
  'emoji': 'heart',
  'created_at': _time,
  'updated_at': _time,
};

class _PagedRemote extends FakeRemoteApi {
  String? interruptTable;
  Future<void> Function()? afterCheckInScan;

  @override
  Future<List<RemoteRow>> select(
    String table, {
    Map<String, Object> eq = const {},
    Map<String, List<Object>> inList = const {},
    PullPage? page,
    bool onlyLive = false,
    int? limit,
  }) async {
    if (table == 'check_in_metrics' && afterCheckInScan != null) {
      final wait = afterCheckInScan!;
      afterCheckInScan = null;
      await wait();
    }
    if (table == interruptTable && page != null && page.keys.isNotEmpty) {
      interruptTable = null;
      throw const OurneyException(OurneyErrorCode.offline);
    }
    return super.select(
      table,
      eq: eq,
      inList: inList,
      page: page,
      onlyLive: onlyLive,
      limit: limit,
    );
  }
}

void main() {
  late _PagedRemote remote;
  late AppDatabase db;
  late DataLayer layer;
  late Directory media;
  late File databaseFile;

  void open() {
    db = AppDatabase(NativeDatabase(databaseFile));
    layer = DataLayer.supabase(
      db: db,
      mediaRoot: media,
      remote: remote,
      clock: testJourneyClock(TestClock(DateTime.parse(_later))),
      timer: RecordingTimers().call,
      autoSync: false,
      socialPeriodic: FakePeriodicTimers().call,
      newId: sequentialIds(),
    );
  }

  Future<void> close() async {
    await layer.dispose();
    await MediaWipe.settled();
    await db.close();
  }

  setUp(() async {
    media = tempDir();
    databaseFile = File('${tempDir().path}/cache.sqlite');
    remote = _PagedRemote();
    remote.tables['journeys'] = [
      journeyRow(_journey, ownerId: 'peer', kind: 'group'),
    ];
    remote.rpcHandlers['checkin_tombstones_page'] = (params) => remote.select(
      tombstoneCursorKey,
      limit: params['lim'] as int,
      page: PullPage(
        since: params['since'] as String?,
        keys: [if (params['after_id'] != null) params['after_id'] as String],
      ),
    );
    open();
    addTearDown(close);
    await layer.ctx.sync!.ensureOwner(remote.userId!);
  });

  final rows = [
    for (var i = 0; i < 1001; i++) _checkIn(_id(i)),
    _checkIn(_id(1001), time: _later),
  ];

  test(
    'a long refresh preserves a peer check-in synced after its scan',
    () async {
      final sync = layer.ctx.sync!;
      remote.tables['check_ins'] = [...rows];
      final scanned = Completer<void>();
      final resume = Completer<void>();
      remote.afterCheckInScan = () {
        scanned.complete();
        return resume.future;
      };
      final refresh = sync.pullJourney(_journey);
      await scanned.future;
      final peer = db.select(db.checkIns)
        ..where((t) => t.id.equals('peer-new'));
      try {
        remote.tables['check_ins']!.add(_checkIn('peer-new', time: _later));
        expect(await sync.syncNow(), isA<SyncOk>());
        expect(await peer.getSingleOrNull(), isNotNull);
      } finally {
        resume.complete();
        await refresh;
      }
      expect(await peer.getSingleOrNull(), isNotNull);
      // A later complete scan can still remove it after it becomes hidden.
      remote.tables['check_ins']!.removeWhere((row) => row['id'] == 'peer-new');
      await sync.pullJourney(_journey);
      expect(await peer.getSingleOrNull(), isNull);
    },
  );

  test(
    'legacy cursors and interrupted tied pages survive a database restart',
    () async {
      remote.tables['check_ins'] = rows.reversed.toList();
      await db.writeCursor('check_ins', _time);
      remote.interruptTable = 'check_ins';
      expect(await layer.ctx.sync!.syncNow(), isA<SyncOffline>());
      expect(await db.select(db.checkIns).get(), hasLength(1000));
      expect(jsonDecode((await db.readCursor('check_ins'))!), [
        _time,
        _id(999),
      ]);

      await close();
      open();
      expect(await layer.ctx.sync!.syncNow(), isA<SyncOk>());
      expect((await db.select(db.checkIns).get()).map((c) => c.id).toSet(), {
        for (final row in rows) row['id'],
      });
      expect(await db.readCursor('check_ins'), _later);

      remote.tables.remove('check_ins');
      remote.tables[tombstoneCursorKey] = rows.reversed.toList();
      await db.writeCursor(tombstoneCursorKey, _time);
      remote.interruptTable = tombstoneCursorKey;
      expect(await layer.ctx.sync!.syncNow(), isA<SyncOffline>());
      expect(
        (await db.select(db.checkIns).get()).map((c) => c.id),
        unorderedEquals([_id(1000), _id(1001)]),
      );
      expect(jsonDecode((await db.readCursor(tombstoneCursorKey))!), [
        _time,
        _id(999),
      ]);

      await close();
      open();
      expect(await layer.ctx.sync!.syncNow(), isA<SyncOk>());
      expect(await db.select(db.checkIns).get(), isEmpty);
      expect(await db.readCursor(tombstoneCursorKey), _later);
      final requests = remote
          .callsOf('rpc')
          .where((c) => c.target == 'checkin_tombstones_page');
      expect((requests.last.args as Map)['after_id'], _id(1001));
    },
  );

  test(
    'full refresh reconciles only after all pages, preserving offline edits',
    () async {
      final sync = layer.ctx.sync!;
      final me = remote.userId!;
      remote.tables['check_ins'] = [
        _checkIn('hidden'),
        _checkIn('edit'),
        rows[1],
      ];
      remote.tables['reactions'] = [
        _reaction('removed'),
        _reaction('visible-z'),
        _reaction(me),
      ];
      await sync.pullJourney(_journey);
      final hiddenPhoto = layer.ctx.files.fileFor(
        'checkins/group/peer/hidden.jpg',
      );
      await hiddenPhoto.parent.create(recursive: true);
      await hiddenPhoto.writeAsBytes([1, 2]);
      await layer.ctx.outbox!.enqueue(
        OutboxKind.upsertCheckIn,
        checkInKey('edit'),
        {},
      );
      await layer.ctx.outbox!.enqueue(
        OutboxKind.react,
        reactionKey(_id(1)),
        {},
      );
      final queued = await layer.ctx.outbox!.pendingKeys();

      remote.tables['check_ins'] = rows.reversed.toList();
      remote.pageCaps.addAll({
        'reactions': 1,
        'check_in_metrics': 1,
        'check_in_extras': 1,
      });
      remote.tables['reactions'] = [
        _reaction('visible-z'),
        _reaction('visible-a'),
      ];
      remote.tables['check_in_metrics'] = [
        for (final id in [_id(0), _id(1001)])
          {
            'checkin_id': id,
            'journey_id': _journey,
            'metric_value': 42,
            'updated_at': _time,
          },
      ];
      remote.tables['check_in_extras'] = [
        for (final id in [_id(0), _id(1001)])
          {
            'checkin_id': id,
            'journey_id': _journey,
            'extras': {'km': 7},
            'updated_at': _time,
          },
      ];
      remote.interruptTable = 'reactions';
      await expectLater(
        sync.pullJourney(_journey),
        throwsA(isA<OurneyException>()),
      );
      expect(
        (await db.select(db.checkIns).get()).map((c) => c.id),
        unorderedEquals(['hidden', 'edit', _id(1)]),
      );
      expect(await hiddenPhoto.exists(), isTrue);
      expect(
        (await db.select(db.reactions).get()).map((r) => r.userId),
        unorderedEquals(['removed', 'visible-z', me]),
      );
      expect(await layer.ctx.outbox!.pendingKeys(), queued);

      await sync.pullJourney(_journey);
      final cached = await db.select(db.checkIns).get();
      expect(cached.map((c) => c.id).toSet(), {
        'edit',
        for (final row in rows) row['id'],
      });
      expect(await hiddenPhoto.exists(), isFalse);
      final last = cached.singleWhere((c) => c.id == _id(1001));
      expect(last.metricValue, 42);
      expect(jsonDecode(last.extras), containsPair('km', 7));
      expect(
        (await db.select(db.reactions).get()).map((r) => r.userId),
        unorderedEquals(['visible-a', 'visible-z', me]),
      );
      expect(await layer.ctx.outbox!.pendingKeys(), queued);
    },
  );
}
