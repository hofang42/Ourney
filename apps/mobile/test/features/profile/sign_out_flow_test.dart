import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/data/data_providers.dart' show deadUploadsProvider;
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/dead_uploads.dart';
import 'package:ourney/data/local_store.dart' show checkInKey;
import 'package:ourney/data/sync/outbox.dart';
import 'package:ourney/features/profile/widgets/sign_out_flow.dart';
import 'package:ourney/ui/ui.dart' show UiButton;
import 'package:ourney_core/ourney_core.dart' show CheckInRepository, LocalDate;

import '../../app/test_helpers.dart' show testApp;
import '../../data/data_test_helpers.dart' as data;
import 'fakes.dart' show RecordingAuthRepository, byKey;

class _LiveQueue extends Fake implements CheckInRepository {
  _LiveQueue(this.read);
  final Stream<int> Function() read;

  @override
  Stream<int> watchPendingUploads() => read();
}

class _DeadQueue extends Fake implements DeadUploads {
  _DeadQueue(this.read);
  final Stream<List<DeadUpload>> Function() read;

  @override
  Stream<List<DeadUpload>> watch({String? journeyId}) => read();
}

const _photo = DeadUpload(
  queueId: 1,
  checkInId: 'c1',
  journeyId: 'j1',
  userId: 'u1',
  localDate: LocalDate(2026, 10, 16),
);

Future<RecordingAuthRepository> _open(
  WidgetTester tester, {
  required Stream<int> Function() live,
  required Stream<List<DeadUpload>> Function() dead,
  Locale locale = const Locale('en'),
}) async {
  final auth = RecordingAuthRepository(userId: 'u1');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        checkInRepositoryProvider.overrideWithValue(_LiveQueue(live)),
        deadUploadsProvider.overrideWithValue(_DeadQueue(dead)),
      ],
      child: testApp(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => confirmSignOut(context, ref),
            child: const Text('Open'),
          ),
        ),
        locale: locale,
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  for (final (description, secondId, deadUnavailable, expected) in [
    ('two legacy uploads for one photo', 'first', false, '1 photo has '),
    (
      'two uploads for different same-day photos',
      'second',
      false,
      '2 photos have ',
    ),
    (
      'duplicate live uploads with an unavailable failed queue',
      'first',
      true,
      'At least 1 photo has ',
    ),
  ]) {
    testWidgets(description, (tester) async {
      final db = data.memoryDb();
      final media = data.tempDir();
      final now = DateTime.utc(2026, 10, 16);
      final layer = data.supabaseLayer(
        db: db,
        media: media,
        clock: data.TestClock(now),
        remote: data.FakeRemoteApi(userId: 'u1'),
      );
      final queue = layer.ctx.outbox!;
      final ids = ['first', secondId];
      for (final id in ids.toSet()) {
        data.fakeCapture(media, id);
        await db
            .into(db.checkIns)
            .insert(
              CheckInsCompanion.insert(
                id: id,
                journeyId: 'j1',
                userId: 'u1',
                localDate: const LocalDate(2026, 10, 16),
                capturedAt: now,
                photoPath: '$id.jpg',
                thumbPath: '${id}_t.jpg',
              ),
            );
      }
      final abandoned = await queue.enqueue(
        OutboxKind.upsertCheckIn,
        checkInKey('first'),
        {'id': 'first'},
      );
      await (db.update(db.uploadQueue)..where((q) => q.id.equals(abandoned)))
          .write(const UploadQueueCompanion(dead: Value(true)));
      for (final id in ids) {
        await queue.enqueue(OutboxKind.upsertCheckIn, checkInKey(id), {
          'id': id,
        });
      }
      final before = await db.select(db.uploadQueue).get();
      final auth = await _open(
        tester,
        live: layer.checkIns.watchPendingUploads,
        dead: () => deadUnavailable
            ? Stream.error(StateError('unavailable'))
            : layer.deadUploads!.watch(),
      );
      expect(
        tester.widget<Text>(byKey('profile-signout-pending')).data,
        startsWith(expected),
      );
      await tester.tap(byKey('profile-signout-cancel'));
      await tester.pumpAndSettle();
      expect(auth.calls, isEmpty);
      expect(auth.currentUserId, 'u1');
      expect(await db.select(db.uploadQueue).get(), before);
      final photos = await db.select(db.checkIns).get();
      expect(photos.map((p) => p.id), unorderedEquals(ids.toSet()));
      for (final photo in photos) {
        expect(layer.ctx.files.fileFor(photo.photoPath).readAsBytesSync(), [
          1,
          2,
          3,
        ]);
        expect(layer.ctx.files.fileFor(photo.thumbPath).readAsBytesSync(), [
          4,
          5,
        ]);
      }
    });
  }

  testWidgets('two empty queues show only the general data-loss warning', (
    tester,
  ) async {
    await _open(
      tester,
      live: () => Stream.value(0),
      dead: () => Stream.value([]),
    );
    expect(
      find.textContaining('Photos and data saved on this phone'),
      findsOneWidget,
    );
    expect(byKey('profile-signout-pending'), findsNothing);
    expect(find.text('Check again'), findsNothing);
  });

  for (final failed in [false, true]) {
    testWidgets(
      failed
          ? 'two waiting photos are a lower bound when the other queue fails'
          : 'two waiting photos are exact when the other queue is empty',
      (tester) async {
        final auth = await _open(
          tester,
          live: () => Stream.value(2),
          dead: () => failed
              ? Stream.error(StateError('unavailable'))
              : Stream.value([]),
          locale: const Locale('vi'),
        );
        final prefix = failed ? 'Còn ít nhất 2 ảnh' : 'Còn 2 ảnh';
        expect(find.bySemanticsLabel(RegExp(prefix)), findsOneWidget);
        expect(
          tester.getSemantics(byKey('profile-signout-pending')),
          isSemantics(isLiveRegion: true),
        );
        expect(
          find.text('Kiểm tra lại'),
          failed ? findsOneWidget : findsNothing,
        );
        await tester.tap(byKey('profile-signout-cancel'));
        await tester.pumpAndSettle();
        expect(byKey('profile-signout-dialog'), findsNothing);
        expect(auth.calls, isEmpty);
        expect(auth.currentUserId, 'u1');
      },
    );
  }

  testWidgets('cancel during the initial queue read dismisses sign-out once', (
    tester,
  ) async {
    final live = StreamController<int>.broadcast();
    addTearDown(live.close);
    final auth = await _open(
      tester,
      live: () => live.stream,
      dead: () => Stream.value([]),
    );
    expect(byKey('profile-signout-cancel').hitTestable(), findsOneWidget);
    expect(
      tester.widget<UiButton>(byKey('profile-signout-confirm')).onPressed,
      isNull,
    );
    await tester.tap(byKey('profile-signout-cancel'));
    await tester.pumpAndSettle();
    live.add(2);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(byKey('profile-signout-dialog'), findsNothing);
    expect(auth.calls, isEmpty);
    expect(auth.currentUserId, 'u1');
  });

  testWidgets('a timed-out live queue preserves the known failed photo', (
    tester,
  ) async {
    final stalled = StreamController<int>();
    addTearDown(stalled.close);
    await _open(
      tester,
      live: () => stalled.stream,
      dead: () => Stream.value([_photo]),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('At least 1 photo has not been uploaded yet.'),
      findsOneWidget,
    );
    expect(stalled.hasListener, isFalse);
  });

  testWidgets(
    'two errors expose an unknown count and retry refreshes both queues',
    (tester) async {
      var available = false;
      final auth = await _open(
        tester,
        live: () =>
            available ? Stream.value(2) : throw StateError('unavailable'),
        dead: () => available
            ? Stream.value([_photo])
            : Stream.error(StateError('unavailable')),
      );
      expect(
        find.bySemanticsLabel("Couldn't check for photos waiting to upload."),
        findsOneWidget,
      );
      available = true;
      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp('^3 photos have not been uploaded yet')),
        findsOneWidget,
      );
      expect(find.text('Check again'), findsNothing);
      expect(auth.calls, isEmpty);
    },
  );

  testWidgets('a partial zero is unknown and still allows explicit sign-out', (
    tester,
  ) async {
    final auth = await _open(
      tester,
      live: () => Stream.value(0),
      dead: () => Stream.error(StateError('unavailable')),
    );
    expect(
      find.text("Couldn't check for photos waiting to upload."),
      findsOneWidget,
    );
    await tester.tap(byKey('profile-signout-confirm'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['signOut']);
    expect(auth.currentUserId, isNull);
  });

  testWidgets('cancel keeps the session while a retry is still reading', (
    tester,
  ) async {
    final retry = StreamController<int>();
    addTearDown(retry.close);
    var retrying = false;
    final auth = await _open(
      tester,
      live: () =>
          retrying ? retry.stream : Stream.error(StateError('unavailable')),
      dead: () => Stream.value([_photo]),
    );
    retrying = true;
    await tester.tap(find.text('Check again'));
    await tester.pump();
    expect(retry.hasListener, isTrue);
    await tester.tap(byKey('profile-signout-cancel'));
    await tester.pumpAndSettle();
    expect(byKey('profile-signout-dialog'), findsNothing);
    retry.add(2);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(auth.calls, isEmpty);
    expect(auth.currentUserId, 'u1');
  });
}
