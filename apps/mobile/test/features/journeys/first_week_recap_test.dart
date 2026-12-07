import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/journeys/data/first_week_recap.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/ui/first_week_recap.dart';
import 'package:ourney/features/share_card/data/share_card_providers.dart';
import 'package:ourney/features/sharing/data/sharing_providers.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import 'journeys_fakes.dart';

void main() {
  testWidgets('only the failed private recap photo retries', (t) async {
    final journey = testJourney();
    final photos = [
      for (var day = 0; day < 3; day++)
        testCheckIn(journey.id, journey.startDate.addDays(day)),
    ];
    final last = photos.last.photoPath;
    final initial = Completer<ui.Image>();
    final retry = Completer<ui.Image>();
    final calls = <String>[];
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.red, ui.BlendMode.src);
    final picture = recorder.endRecording();
    final frame = picture.toImageSync(8, 8);
    addTearDown(() {
      frame.dispose();
      picture.dispose();
    });
    await pumpJourneys(
      t,
      journeys: FakeJourneyRepository(journeys: [journey]),
      extraOverrides: [
        firstWeekRecapProvider(journey.id).overrideWith(
          (_) => (photos: photos, memberId: journey.ownerId, blur: true),
        ),
        recapFrameProvider.overrideWith((ref, source) async {
          calls.add(source.storagePath);
          if (source.storagePath != last) return frame;
          return calls.where((p) => p == last).length == 1
              ? initial.future
              : retry.future;
        }),
      ],
    );
    final context = t.element(find.byKey(const ValueKey('journeys-list')));
    unawaited(showFirstWeekRecap(context, journey, journey.ownerId));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(seconds: 5));
    final sheet = find.byKey(const ValueKey('first-week-preview'));
    final images = find.descendant(of: sheet, matching: find.byType(RawImage));
    final blur = find.descendant(
      of: sheet,
      matching: find.byType(ImageFiltered),
    );
    final save = find.byKey(const ValueKey('first-week-save'));
    expect(images, findsNWidgets(2));
    expect(blur, findsNWidgets(2));
    expect(save, findsNothing);
    initial.completeError(StateError('download interrupted'));
    await t.pump();
    await t.pump();
    expect(find.text('Ảnh chưa tải được'), findsOneWidget);
    expect(images, findsNWidgets(2));
    await t.tap(find.text('Thử lại'));
    await t.pump();
    expect(save, findsNothing);
    retry.complete(frame);
    await t.pump();
    await t.pump();
    expect(images, findsNWidgets(3));
    expect(blur, findsNWidgets(3));
    expect(save, findsOneWidget);
    expect(calls, [...photos.map((p) => p.photoPath), last]);
  });

  test(
    'connected recap requires current owner access and known photo privacy',
    () async {
      final journey = testJourney();
      final id = journey.id;
      final start = journey.startDate;
      final first = testCheckIn(id, start);
      final alternate = testCheckIn(id, start, hour: 3);
      final second = testCheckIn(id, start.addDays(1));
      final third = testCheckIn(id, start.addDays(2));
      final photos = [
        third,
        alternate,
        second,
        first,
        testCheckIn(id, start.addDays(-1)),
        testCheckIn(id, start.addDays(7)),
        testCheckIn(id, start.addDays(4), userId: 'someone-else'),
        testCheckIn('elsewhere', start.addDays(5)),
        CheckIn(
          id: 'quarantined',
          journeyId: id,
          userId: journey.ownerId,
          localDate: start.addDays(3),
          capturedAt: testNow,
          photoPath: 'image',
          thumbPath: 'thumb',
          moderated: true,
        ),
        CheckIn(
          id: 'no-media',
          journeyId: id,
          userId: journey.ownerId,
          localDate: testToday,
          capturedAt: testNow,
          photoPath: '',
          thumbPath: '',
        ),
      ];
      final privacy = StreamController<JourneyShareState>.broadcast();
      addTearDown(privacy.close);
      final prefs = await testPrefs();
      final auth = FakeAuthRepository(userId: journey.ownerId);
      var member = testMembership(journey);
      var current = journey;
      final c = ProviderContainer.test(
        overrides: [
          appConfigProvider.overrideWithValue(testBackendConfig),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(auth),
          journeysNowProvider.overrideWithValue(testNow),
          journeyByIdProvider(id).overrideWith((ref) => Stream.value(current)),
          journeysListProvider.overrideWith((ref) => Stream.value([current])),
          myMembershipProvider(id).overrideWith((ref) => Stream.value(member)),
          myCheckInsProvider(id).overrideWith((ref) => Stream.value(photos)),
          shareStateProvider(id).overrideWith((ref) => privacy.stream),
        ],
      );
      final provider = firstWeekRecapProvider(id);
      c.listen(provider, (_, _) {});
      await c.pump();
      expect(c.read(provider), isNull);
      JourneyShareState state(Set<String> hidden) => JourneyShareState(
        journeyId: id,
        viewers: const [],
        story: const JourneyStory(),
        publicSettings: const PublicSettings(
          showCounts: false,
          allowPublicReactions: false,
          allowViewerRequests: false,
        ),
        hiddenCheckInIds: hidden,
      );
      Future<void> sync() async {
        await Future<void>.delayed(Duration.zero);
        await c.pump();
      }

      // The provider subscribes to remote privacy only after the local
      // journey, membership and photo-history streams have all delivered.
      await c.read(journeyByIdProvider(id).future);
      await c.read(myMembershipProvider(id).future);
      await c.read(myCheckInsProvider(id).future);
      await c.read(journeysListProvider.future);
      await sync();
      expect(privacy.hasListener, isTrue);
      privacy.add(state({first.id}));
      await sync();
      expect(c.read(provider)?.photos.map((p) => p.id), [
        alternate.id,
        second.id,
        third.id,
      ]);
      privacy.add(state({third.id}));
      await sync();
      expect(c.read(provider), isNull);
      privacy.add(state({}));
      await sync();
      expect(c.read(provider)?.photos.first.id, first.id);
      privacy.addError(StateError('privacy unavailable'));
      await sync();
      expect(c.read(provider), isNull);
      privacy.add(state({}));
      await sync();
      expect(c.read(provider)?.photos.first.id, first.id);

      auth.emit('different-account');
      await sync();
      expect(c.read(provider), isNull);
      auth.emit(journey.ownerId);
      member = testMembership(journey, role: MemberRole.member);
      c.invalidate(myMembershipProvider(id));
      await sync();
      expect(c.read(provider), isNull);
      member = Membership(
        journeyId: id,
        userId: journey.ownerId,
        role: MemberRole.owner,
        status: MemberStatus.left,
        joinedAt: testNow,
      );
      c.invalidate(myMembershipProvider(id));
      await sync();
      expect(c.read(provider), isNull);
      member = testMembership(journey);
      c.invalidate(myMembershipProvider(id));
      current = journey.copyWith(status: JourneyStatus.ended);
      c.invalidate(journeyByIdProvider(id));
      await sync();
      expect(c.read(provider), isNull);
    },
  );
}
