import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/overlays/reminder_banner.dart';
import 'package:ourney/data/data_providers.dart' show pendingGroupPhotoProvider;
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_screen.dart';
import 'package:ourney/features/checkin/checkin_progress.dart';
import 'package:ourney/features/checkin/checkin_receipt.dart';

import '../../features/checkin/fakes.dart' as camera;
import '../../features/groups/groups_fakes.dart';

const _daily = ReminderBannerData(
  journeyId: 'g1',
  journeyName: 'Daily walk',
  kind: ReminderBannerKind.daily,
  skinId: 'minimal',
);

void main() {
  testWidgets(
    'a foreground reminder leaves the group menu usable after returning',
    (tester) async {
      final journey = groupJourney();
      final app = await pumpGroups(
        tester,
        location: '/groups/g1',
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {'g1': groupMembership(journey)},
        ),
        groups: FakeGroupRepository(
          today: {
            'g1': [memberToday(me, 'Linh')],
          },
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      final menu = find.byKey(const ValueKey('group-menu'));
      final menuTop = tester.getTopLeft(menu).dy;
      expect(menu.hitTestable(), findsOneWidget);

      app.container.read(reminderBannerProvider.notifier).show(_daily);
      await tester.pumpAndSettle();
      expect(menu.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await app.go(tester, '/groups');
      await app.go(tester, '/groups/g1');
      final reminder = find.byType(ReminderBanner);
      expect(tester.getRect(reminder).overlaps(tester.getRect(menu)), isFalse);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final timeline = find.byKey(const ValueKey('group-action-timeline'));
      expect(timeline.hitTestable(), findsOneWidget);
      await tester.tap(timeline);
      await tester.pumpAndSettle();
      expect(app.location, AppRoutes.journey('g1'));
      expect(reminder, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reminder-banner-dismiss')));
      await tester.pumpAndSettle();
      expect(reminder, findsNothing);
      await app.go(tester, '/groups/g1');
      expect(tester.getTopLeft(menu).dy, menuTop);
    },
  );

  for (final uploaded in [true, false]) {
    testWidgets(
      'narrow camera with save receipt and reminder (uploaded=$uploaded)',
      (tester) async {
        final journey = groupJourney(title: 'Walk');
        final app = await pumpGroups(
          tester,
          location: '/capture?journeyId=g1',
          journeys: FakeJourneyRepository(
            journeys: [journey],
            memberships: {'g1': groupMembership(journey)},
          ),
          overrides: [
            if (!uploaded)
              pendingGroupPhotoProvider(testCheckIn('g1', testToday).id)
                  .overrideWith((_) => Stream.value(true)),
            cameraSessionFactoryProvider.overrideWithValue(
              camera.FakeCameraSession.new,
            ),
          ],
        );
        tester.view.physicalSize = const Size(320, 568);
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
        tester.view.viewPadding = tester.view.padding;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();

        showCheckinSaveReceipt(
          tester.element(find.byType(CaptureScreen)),
          journey: journey,
          outcome: CheckInOutcome(
            checkIn: testCheckIn('g1', testToday, uploaded: uploaded),
            streakBefore: 1,
            streakAfter: 2,
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'camera with save receipt',
        );
        final cancel = find.byKey(const ValueKey('pending-photo-cancel'));
        expect(cancel.hitTestable(), uploaded ? findsNothing : findsOneWidget);
        for (final id in ['capture-gallery', 'capture-shutter']) {
          expect(find.byKey(ValueKey(id)).hitTestable(), findsOneWidget);
        }
        final controller = app.container.read(reminderBannerProvider.notifier);
        controller.show(
          const ReminderBannerData(
            journeyId: 'old',
            journeyName: 'Earlier reminder',
            kind: ReminderBannerKind.streak,
            skinId: 'minimal',
          ),
        );
        await tester.pumpAndSettle();
        controller.show(_daily);
        await tester.pumpAndSettle();

        final banner = find.byType(ReminderBanner);
        final receipt = find.byKey(const ValueKey('checkin-save-receipt'));
        expect(tester.getTopLeft(banner).dy, greaterThanOrEqualTo(24));
        expect(
          tester.getRect(banner).overlaps(tester.getRect(receipt)),
          isFalse,
        );
        expect(find.text('Earlier reminder'), findsNothing);
        expect(find.textContaining('Daily walk'), findsOneWidget);
        for (final action in [
          find.byKey(const ValueKey('reminder-banner-open')),
          find.byKey(const ValueKey('reminder-banner-dismiss')),
          find.byTooltip('Close'),
          find.byKey(const ValueKey('capture-gallery')),
          find.byKey(const ValueKey('capture-shutter')),
        ]) {
          expect(action.hitTestable(), findsOneWidget);
        }
        if (!uploaded) {
          expect(cancel.hitTestable(), findsOneWidget);
          await tester.tap(cancel);
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel('Keep a private draft'), findsOneWidget);
          Navigator.of(
            tester.element(find.byKey(const ValueKey('pending-photo-confirm'))),
          ).pop();
          await tester.pumpAndSettle();
          expect(cancel.hitTestable(), findsOneWidget);
        }
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(receipt, findsNothing);
        expect(banner, findsOneWidget);
        await tester.fling(banner, const Offset(0, -180), 800);
        await tester.pumpAndSettle();
        expect(banner, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
