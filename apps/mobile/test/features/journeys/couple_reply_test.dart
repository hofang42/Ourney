import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/data/group_daily_checkins_provider.dart';
import 'package:ourney/features/camera/capture_screen.dart';
import 'package:ourney/features/camera/capture_services.dart';
import 'package:ourney/features/checkin/checkin_screen.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/day_viewer_screen.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../checkin/fakes.dart' show FakeGalleryPicker, FakeDraftFiles;
import 'day_viewer_test.dart' show dayKey, pumpDayViewer, viewerPhoto;
import 'journeys_fakes.dart';

const _me = MemberToday(
  userId: 'u1',
  displayName: 'An',
  role: MemberRole.member,
);

MemberToday _partner(CheckIn photo) => MemberToday(
  userId: 'u2',
  displayName: 'Bình',
  role: MemberRole.owner,
  todayCheckIn: photo,
);

void main() {
  testWidgets(
    'reply camera preserves the partner page on cancel and system back',
    (t) async {
      // The fixed clock reads Oct 16 UTC, still Oct 15 in the journey.
      final j = testJourney(
        ownerId: 'u2',
        kind: JourneyKind.group,
        maxMembers: 2,
        timezone: 'America/Los_Angeles',
      );
      final date = testToday.addDays(-1);
      final older = viewerPhoto(id: 'morning', date: date, user: 'u2', hour: 8);
      final latest = viewerPhoto(id: 'lunch', date: date, user: 'u2');
      final ownUpdates = StreamController<List<MemberToday>>.broadcast();
      addTearDown(ownUpdates.close);
      final h = await pumpJourneys(
        t,
        config: testBackendConfig,
        userId: _me.userId,
        locale: const Locale('en'),
        location: JourneysPaths.day(j.id, date),
        journeys: FakeJourneyRepository(
          journeys: [
            testJourney(id: 'other'),
            j,
          ],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([older, latest]),
        extraOverrides: [
          galleryPickerProvider.overrideWithValue(FakeGalleryPicker()),
          draftFilesProvider.overrideWithValue(FakeDraftFiles()),
          groupMembersTodaySafeProvider(j.id).overrideWith((_) async* {
            yield [_partner(latest), _me];
            yield* ownUpdates.stream;
          }),
          groupReactionsProvider.overrideWith((_, _) => Stream.value([])),
        ],
      );
      final viewer = t.state(find.byType(DayViewerScreen));
      final reply = find.text('Send your photo');
      await t.drag(dayKey('journey-day-pages'), const Offset(-360, 0));
      await t.pumpAndSettle();
      String selectedPhoto() =>
          t.widget<JourneyPhoto>(dayKey('journey-day-photo')).checkIn.id;
      expect(selectedPhoto(), older.id);
      for (final systemBack in [false, true]) {
        await t.tap(reply);
        await t.pumpAndSettle();
        expect(h.location, AppRoutes.captureReply(j.id));
        expect(
          t.widget<CaptureScreen>(find.byType(CaptureScreen)).initialJourneyId,
          j.id,
        );
        expect(h.container.read(activeJourneyIdProvider), j.id);
        if (systemBack) {
          await t.tap(dayKey('capture-gallery'));
          await t.pumpAndSettle();
          expect(h.location, AppRoutes.checkin);
          final photo = t
              .widget<CheckinScreen>(find.byType(CheckinScreen))
              .photo!;
          expect(photo.journeyId, j.id);
          expect(photo.fromLibrary, isTrue);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(h.location, AppRoutes.captureReply(j.id));
          await t.binding.handlePopRoute();
        } else {
          await t.tap(
            find.byWidgetPredicate(
              (w) => w is UiIconButton && w.label == 'Cancel',
            ),
          );
        }
        await t.pumpAndSettle();
        expect(h.location, JourneysPaths.day(j.id, date));
        expect(t.state(find.byType(DayViewerScreen)), same(viewer));
        expect(selectedPhoto(), older.id);
      }

      // The server knows I posted before my local photo is available.
      ownUpdates.add([
        _partner(latest),
        const MemberToday(
          userId: 'u1',
          displayName: 'An',
          role: MemberRole.member,
          checkedInHidden: true,
        ),
      ]);
      await t.pumpAndSettle();
      expect(reply, findsNothing);
      expect(selectedPhoto(), older.id);
    },
  );

  testWidgets(
    'a local pending or unavailable own photo occupies the reply slot',
    (t) async {
      final j = testJourney(kind: JourneyKind.group, maxMembers: 2);
      final partner = viewerPhoto(id: 'partner', user: 'u2');
      final snapshot = GroupDailySnapshot.build(
        journey: j,
        today: testToday,
        allCheckIns: [partner],
        members: [_me, _partner(partner)],
        myUserId: _me.userId,
      );
      final photos = StreamController<List<CheckIn>>.broadcast();
      addTearDown(photos.close);
      await pumpDayViewer(
        t,
        journey: j,
        couple: snapshot,
        localOnly: false,
        photoStream: () => photos.stream,
      );
      final reply = find.text('Gửi ảnh của bạn');
      expect(reply, findsNothing);
      photos.add([]);
      await t.pumpAndSettle();
      expect(reply, findsOneWidget);
      photos.add([viewerPhoto(id: 'pending', uploaded: false)]);
      await t.pumpAndSettle();
      expect(reply, findsNothing);
      expect(
        t.widget<JourneyPhoto>(dayKey('journey-day-photo')).checkIn.id,
        partner.id,
      );
      photos.addError(StateError('history unavailable'));
      await t.pumpAndSettle();
      expect(reply, findsNothing);
    },
  );

  testWidgets(
    'reply requires an active membership, today and a visible couple partner',
    (t) async {
      final couple = testJourney(kind: JourneyKind.group, maxMembers: 2);
      Future<void> expectNoReply({
        Journey? journey,
        LocalDate date = testToday,
        bool activeMember = true,
        bool hidden = false,
        bool blocked = false,
      }) async {
        final j = journey ?? couple;
        final partner = viewerPhoto(id: 'partner', date: date, user: 'u2');
        final snapshot = GroupDailySnapshot.build(
          journey: j,
          today: testToday,
          allCheckIns: [partner],
          myUserId: _me.userId,
          members: [
            _me,
            if (hidden)
              const MemberToday(
                userId: 'u2',
                displayName: 'Bình',
                role: MemberRole.member,
                checkedInHidden: true,
              )
            else
              _partner(partner),
          ],
          blockedIds: {if (blocked) 'u2'},
        );
        await pumpDayViewer(
          t,
          journey: j,
          date: date,
          activeMember: activeMember,
          localOnly: false,
          couple: snapshot,
        );
        expect(find.text('Gửi ảnh của bạn'), findsNothing);
      }

      await expectNoReply(activeMember: false);
      await expectNoReply(
        journey: couple.copyWith(status: JourneyStatus.ended),
      );
      await expectNoReply(date: testToday.addDays(-1));
      await expectNoReply(date: testToday.addDays(1));
      await expectNoReply(hidden: true);
      await expectNoReply(blocked: true);
      await expectNoReply(journey: testJourney(kind: JourneyKind.group));
    },
  );
}
