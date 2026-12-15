import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/remote/error_mapping.dart';
import 'package:ourney/data/sync/outbox.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'data_test_helpers.dart';

void main() {
  group('outboxBackoff', () {
    test('doubles from 2 s and caps at 15 min', () {
      expect(outboxBackoff(0), Duration.zero);
      expect(outboxBackoff(1), const Duration(seconds: 2));
      expect(outboxBackoff(2), const Duration(seconds: 4));
      expect(outboxBackoff(5), const Duration(seconds: 32));
      expect(outboxBackoff(10), const Duration(minutes: 15));
      expect(outboxBackoff(1000), const Duration(minutes: 15));
    });

    test('transient vs permanent codes', () {
      expect(isTransient(OurneyErrorCode.offline), isTrue);
      expect(isTransient(OurneyErrorCode.internal), isTrue);
      expect(isTransient(OurneyErrorCode.unauthenticated), isTrue);
      expect(isTransient(OurneyErrorCode.serverOutdated), isTrue);
      expect(isTransient(OurneyErrorCode.ended), isFalse);
      expect(isTransient(OurneyErrorCode.forbidden), isFalse);
      expect(isTransient(OurneyErrorCode.invalidCapturedAt), isFalse);
    });
  });

  group('Outbox', () {
    late AppDatabase db;
    late TestClock clock;
    late RecordingTimers timers;
    late List<String> executed;
    late List<OurneyException> failures;

    Outbox build(AppDatabase database) {
      final outbox = Outbox(
        database,
        executor: (kind, payload) async {
          if (failures.isNotEmpty) throw failures.removeAt(0);
          executed.add('${kind.wire}:${payload['n']}');
        },
        now: clock.call,
        timer: timers.call,
      );
      addTearDown(outbox.dispose);
      return outbox;
    }

    setUp(() {
      db = memoryDb();
      clock = TestClock(DateTime.utc(2026, 10, 16));
      timers = RecordingTimers();
      executed = [];
      failures = [];
    });

    test(
      'a database error in a pass on a closed database is contained, no retry',
      () async {
        final outbox = Outbox(
          db,
          executor: (kind, payload) async {
            // The item is "sent", then the delete that follows fails.
            await db.close();
          },
          now: clock.call,
          timer: timers.call,
        );
        addTearDown(outbox.dispose);
        await outbox.enqueue(OutboxKind.createJourney, 'journey:1', {'n': 1});
        await outbox.flush(); // must not throw
        expect(timers.delays, isEmpty);
      },
    );

    test('repeated pass failures back off with a growing delay', () async {
      final failing = AppDatabase(
        NativeDatabase.memory().interceptWith(_FailDeletes()),
      );
      addTearDown(failing.close);
      final outbox = Outbox(
        failing,
        executor: (kind, payload) async {},
        now: clock.call,
        timer: timers.call,
      );
      addTearDown(outbox.dispose);
      await outbox.enqueue(OutboxKind.createJourney, 'journey:1', {'n': 1});
      await outbox.flush();
      await outbox.flush();
      await outbox.flush();
      expect(timers.delays, [
        outboxBackoff(1),
        outboxBackoff(2),
        outboxBackoff(3),
      ]);
    });

    test(
      'a flush blocked by exclusive waits, keeps force, then runs',
      () async {
        final outbox = build(db);
        await outbox.enqueue(OutboxKind.createJourney, 'journey:1', {'n': 1});
        failures = [const OurneyException(OurneyErrorCode.offline)];
        await outbox.flush(); // fails: the item is now in backoff
        expect(executed, isEmpty);
        final gate = Completer<void>();
        final held = outbox.exclusive(() => gate.future);
        var normalDone = false;
        var forcedDone = false;
        unawaited(outbox.flush().then((_) => normalDone = true));
        unawaited(outbox.flush(force: true).then((_) => forcedDone = true));
        await Future<void>.delayed(Duration.zero);
        expect(normalDone || forcedDone, isFalse); // waits for the lock
        gate.complete();
        await held;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // `force` survived: the backed-off item went out.
        expect(executed, ['create_journey:1']);
        expect(normalDone && forcedDone, isTrue);
      },
    );

    test('exclusive calls run one after another', () async {
      final outbox = build(db);
      final order = <String>[];
      final gate = Completer<void>();
      final a = outbox.exclusive(() async {
        order.add('a-start');
        await gate.future;
        order.add('a-end');
      });
      final b = outbox.exclusive(() async {
        order.add('b-start');
      });
      await Future<void>.delayed(Duration.zero);
      expect(order, ['a-start']);
      gate.complete();
      await Future.wait([a, b]);
      expect(order, ['a-start', 'a-end', 'b-start']);
    });

    test('runs items in FIFO order and removes them', () async {
      final outbox = build(db);
      await outbox.enqueue(OutboxKind.createJourney, 'journey:1', {'n': 1});
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'checkin:1', {'n': 2});
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'checkin:1', {'n': 3});
      expect(await outbox.watchPending().first, 3);
      expect(
        await outbox.watchPending(kind: OutboxKind.upsertCheckIn).first,
        1,
      );
      await outbox.flush();
      expect(executed, [
        'create_journey:1',
        'upsert_check_in:2',
        'upsert_check_in:3',
      ]);
      expect(await outbox.watchPending().first, 0);
    });

    test('transient failure keeps the item, backs off, then retries', () async {
      final outbox = build(db);
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'k', {'n': 1});
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'k2', {'n': 2});
      failures.add(const OurneyException(OurneyErrorCode.offline));
      await outbox.flush();
      expect(executed, isEmpty, reason: 'head blocks the queue');
      expect(timers.delays.last, const Duration(seconds: 2));
      expect(await outbox.pendingKeys(), {'k', 'k2'});

      // Not due yet: a normal flush waits for the backoff.
      await outbox.flush();
      expect(executed, isEmpty);

      failures.add(const OurneyException(OurneyErrorCode.internal));
      clock.advance(const Duration(seconds: 3));
      await outbox.flush();
      expect(
        timers.delays.last,
        const Duration(seconds: 4),
        reason: '2nd attempt',
      );

      // Connectivity regained / app resumed: force ignores the backoff.
      await outbox.flush(force: true);
      expect(executed, ['upsert_check_in:1', 'upsert_check_in:2']);
      expect(await outbox.watchPending().first, 0);
    });

    test('55P03 on a privacy update retries the membership write', () async {
      final outbox = build(db);
      await outbox.enqueue(OutboxKind.updateMembership, 'membership:1', {
        'n': 1,
        'hide_metric': true,
      });
      final error = mapRemoteError(
        const PostgrestException(
          message: 'could not obtain lock on row in relation "journeys"',
          code: '55P03',
        ),
      );
      expect(error.error, OurneyErrorCode.internal);
      failures.add(error);
      await outbox.flush();
      expect((await outbox.pendingRows()).single.attempts, 1);
      expect(timers.delays.single, const Duration(seconds: 2));
      clock.advance(const Duration(seconds: 2));
      await outbox.flush();
      expect(executed, ['update_membership:1']);
      expect(await outbox.pendingRows(), isEmpty);
    });

    test('permanent rejection marks the item dead and moves on', () async {
      final outbox = build(db);
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'k', {'n': 1});
      await outbox.enqueue(OutboxKind.react, 'r', {'n': 2});
      failures.add(const OurneyException(OurneyErrorCode.ended));
      await outbox.flush();
      expect(executed, ['react:2']);
      expect(await outbox.watchPending().first, 0);
      final rows = await db.select(db.uploadQueue).get();
      expect(rows.single.dead, isTrue);
      expect(rows.single.lastError, contains('ended'));
    });

    test('clientOutdated keeps the queue intact beyond maxAttempts', () async {
      var dead = 0;
      final outbox = Outbox(
        db,
        executor: (_, _) async =>
            throw const OurneyException(OurneyErrorCode.clientOutdated),
        maxAttempts: 1,
        timer: timers.call,
        onDead: (_) => dead++,
      );
      addTearDown(outbox.dispose);
      await outbox.enqueue(OutboxKind.createJourney, 'journey:1', {});
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'checkin:1', {});
      await outbox.flush(force: true);
      await outbox.flush(force: true);
      final pending = await outbox.pendingRows();
      expect(pending.map((row) => row.attempts), [2, 0]);
      expect(dead, 0);
    });

    test('gives up after maxAttempts non-offline failures', () async {
      final outbox = Outbox(
        db,
        executor: (_, _) async =>
            throw const OurneyException(OurneyErrorCode.internal),
        now: clock.call,
        timer: timers.call,
        maxAttempts: 3,
      );
      addTearDown(outbox.dispose);
      await outbox.enqueue(OutboxKind.react, 'r', {});
      for (var i = 0; i < 3; i++) {
        await outbox.flush(force: true);
      }
      expect(await outbox.watchPending().first, 0);
    });

    test('cancel drops pending items for an entity', () async {
      final outbox = build(db);
      await outbox.enqueue(OutboxKind.upsertCheckIn, 'k', {'n': 1});
      await outbox.enqueue(OutboxKind.deleteMedia, 'k', {'n': 2});
      await outbox.cancel('k', kind: OutboxKind.upsertCheckIn);
      await outbox.flush();
      expect(executed, ['delete_media:2']);
    });

    test('survives a restart (persisted queue, attempts kept)', () async {
      final file = '${tempDir().path}/q.sqlite';
      final db1 = AppDatabase(NativeDatabase(File(file)));
      final first = build(db1);
      await first.enqueue(OutboxKind.upsertCheckIn, 'k', {'n': 7});
      failures.add(const OurneyException(OurneyErrorCode.offline));
      await first.flush();
      first.dispose();
      await db1.close();

      final db2 = AppDatabase(NativeDatabase(File(file)));
      addTearDown(db2.close);
      final second = build(db2);
      expect(await second.watchPending().first, 1);
      final row = await db2.select(db2.uploadQueue).getSingle();
      expect(row.attempts, 1);
      await second.flush(force: true);
      expect(executed, ['upsert_check_in:7']);
    });
  });
}

/// Fails every DELETE: the pass dies after a successful execute.
class _FailDeletes extends QueryInterceptor {
  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => throw StateError('disk full');
}
