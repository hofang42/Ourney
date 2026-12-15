import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_clock.dart';
import 'package:ourney/features/checkin/checkin_success.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/checkin/routes.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';

import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart' show testPrefs;
import '../reminders/reminders_fakes.dart' show FakeNotificationGateway;
import 'fakes.dart';

Finder keyOf(String key) => find.byKey(ValueKey(key));

class _SavedCheckIns extends FakeCheckInRepository {
  @override
  Future<CheckIn> submit(CheckInDraft draft) async {
    final photo = await super.submit(draft);
    existing.add(photo);
    return photo;
  }
}

void main() {
  for (final (progress, lastDay, evening) in [
    (true, false, true),
    (false, false, false),
    (false, true, true),
    (false, true, false),
  ]) {
    testWidgets(
      'check-in preserves the next eligible permission offer (whenProgress=$progress lastDay=$lastDay evening=$evening)',
      (tester) async {
        final gateway = FakeNotificationGateway();
        final checkIns = _SavedCheckIns();
        final first = testJourney(durationDays: lastDay ? 16 : 30).copyWith(
          reminderTime: lastDay && evening ? null : '08:00',
          dna: progress ? {'cadence': 'progress'} : null,
        );
        final eligible = testJourney(
          id: 'eligible',
          durationDays: lastDay ? 16 : 30,
        ).copyWith(reminderTime: evening ? null : '18:15');
        final prefs = await testPrefs({
          ReminderPrefs.streakAlerts: evening,
          // The local off switch overrides the first journey's synced time.
          if (!progress && !lastDay)
            ReminderPrefs.journey(first.id): ReminderSetting.off.encode(),
        });
        final container = ProviderContainer(
          overrides: [
            ...baseOverrides(
              prefs: prefs,
              journeys: FakeJourneyRepository(journeys: [first, eligible]),
              checkIns: checkIns,
            ),
            photoCompressorProvider.overrideWithValue(FakePhotoCompressor()),
            checkinClockProvider.overrideWithValue(FakeCheckinClock()),
            notificationGatewayProvider.overrideWithValue(gateway),
            remindersClockProvider.overrideWithValue(Clock.fixed(testNowUtc)),
            reminderDeviceTimezoneProvider.overrideWith(
              (ref) async => 'Asia/Tokyo',
            ),
          ],
        );
        addTearDown(container.dispose);
        CapturedPhoto photo(String id) => CapturedPhoto(
          journeyId: id,
          path: '/tmp/$id.jpg',
          capturedAt: id == eligible.id && lastDay
              ? testNowUtc.subtract(const Duration(days: 1))
              : testNowUtc,
        );
        await tester.pumpWidget(
          routedTestApp(
            container: container,
            routes: checkinRoutes,
            initialLocation: '/checkin',
            initialExtra: photo(first.id),
            locale: evening ? const Locale('en') : const Locale('vi'),
            log: RouteLog(),
          ),
        );
        Future<void> post() async {
          await tester.pumpAndSettle();
          await tester.ensureVisible(keyOf('checkin-post'));
          await tester.tap(keyOf('checkin-post'));
          await tester.pumpAndSettle();
          expect(keyOf('checkin-success'), findsOneWidget);
        }

        await post();
        expect(keyOf('notification-sheet'), findsNothing);
        expect(keyOf('checkin-reminder-invite'), findsNothing);
        expect(prefs.getBool(ReminderPrefs.promptOffered), isNull);
        expect(gateway.requests, 0);
        expect(checkIns.existing.single.journeyId, first.id);
        await tester.pump(CheckinSuccessView.autoCloseDelay);
        await tester.pumpAndSettle();
        final capture = keyOf('stub-capture');
        expect(capture, findsOneWidget);
        GoRouter.of(tester.element(capture))
            .go('/checkin', extra: photo(eligible.id));
        await post();
        expect(checkIns.submitted.map((draft) => draft.journeyId), [
          first.id,
          eligible.id,
        ]);
        expect(keyOf('notification-sheet'), findsNothing);
        expect(prefs.getBool(ReminderPrefs.promptOffered), isNull);
        expect(gateway.requests, 0);
        await tester.tap(keyOf('checkin-reminder-invite'));
        await tester.pumpAndSettle();
        expect(keyOf('notification-sheet'), findsOneWidget);
        if (evening) {
          expect(find.text('Evening photo reminder'), findsOneWidget);
          expect(find.textContaining('9 PM journey time'), findsOneWidget);
          expect(find.textContaining('gentle daily reminder'), findsNothing);
        } else {
          expect(find.textContaining('18:15'), findsOneWidget);
        }
        expect(prefs.getBool(ReminderPrefs.promptOffered), isTrue);
        expect(gateway.requests, 0);
        await tester.tap(keyOf('notification-turn-on'));
        await tester.pumpAndSettle();
        await tester.pump(CheckinSuccessView.autoCloseDelay);
        await tester.pumpAndSettle();
        expect(capture, findsOneWidget);
        expect(gateway.requests, 1);
        expect(
          gateway.scheduled.values.where((r) => r.payload == first.id),
          isEmpty,
        );
        final next = gateway.scheduled.values.firstWhere(
          (r) => r.payload == eligible.id,
        );
        expect(
          next.fireAt,
          DateTime.utc(
            2026,
            10,
            lastDay ? 16 : 17,
            evening ? 14 : 9,
            evening ? 0 : 15,
          ),
        );
      },
    );
  }
}
