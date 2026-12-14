import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/config.dart';
import 'package:ourney/app/overlays/reminder_banner.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney/features/reminders/domain/reminder_plan.dart';
import 'package:ourney_core/ourney_core.dart';

import 'reminders_fakes.dart';

enum _Failure { secondSchedule, pendingIds, cancel }

class _Gateway extends FakeNotificationGateway {
  _Gateway() : super(granted: true);

  _Failure? fail;
  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();

  @override
  Future<void> schedule(NotificationRequest request) async {
    if (fail == _Failure.secondSchedule && request.id == kReminderIdBase + 1) {
      writeStarted.complete();
      await releaseWrite.future;
      throw StateError('Second notification could not be scheduled');
    }
    await super.schedule(request);
  }

  @override
  Future<List<int>> pendingIds() async {
    if (fail == _Failure.pendingIds) {
      throw StateError('Cannot list pending IDs');
    }
    return super.pendingIds();
  }

  @override
  Future<void> cancel(int id) async {
    await super.cancel(id);
    if (fail == _Failure.cancel) throw StateError('Cancellation reply lost');
  }
}

class _BannerJourneyRepository extends FakeReminderJourneyRepository {
  _BannerJourneyRepository() : super([reminderJourney()]);

  Completer<List<Journey>>? nextRead;

  @override
  Stream<List<Journey>> watchActive() {
    final held = nextRead;
    if (held == null) return super.watchActive();
    nextRead = null;
    return Stream.fromFuture(held.future);
  }
}

void main() {
  testWidgets(
    'an already fired foreground timer cannot display a superseded alarm',
    (tester) async {
      final journeys = _BannerJourneyRepository();
      final gateway = _Gateway();
      const initial = ReminderSetting(enabled: true, time: ReminderTime(20, 0));
      final base = await reminderHarness(
        gateway: gateway,
        prefs: {
          ReminderPrefs.journey('j1'): initial.encode(),
          ReminderPrefs.streakAlerts: false,
        },
      );
      addTearDown(base.container.dispose);
      final container = ProviderContainer(
        overrides: [
          journeyRepositoryProvider.overrideWithValue(journeys),
          checkInRepositoryProvider.overrideWithValue(base.checkIns),
          sharedPreferencesProvider.overrideWithValue(base.prefs),
          notificationGatewayProvider.overrideWithValue(gateway),
          reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
          remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
          reminderLocaleProvider.overrideWithValue(const Locale('en')),
          appConfigProvider.overrideWithValue(const AppConfig.localOnly()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ReminderLifecycleHook(child: SizedBox()),
        ),
      );
      await tester.pumpAndSettle();
      final held = Completer<List<Journey>>();
      journeys.nextRead = held;
      await tester.pump(const Duration(hours: 10));
      expect(journeys.nextRead, isNull);
      expect(container.read(reminderBannerProvider), isNull);
      await container
          .read(reminderSettingsProvider.notifier)
          .save('j1', initial.copyWith(time: const ReminderTime(18, 0)));
      gateway.fail = _Failure.pendingIds;
      await container.read(reminderSchedulerProvider).reschedule();
      held.complete(journeys.journeys);
      await tester.pump();
      expect(container.read(reminderBannerProvider), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final failure in _Failure.values) {
    testWidgets(
      'partial native update at ${failure.name} withholds the reminder until retry',
      (tester) async {
        final gateway = _Gateway();
        const initial = ReminderSetting(
          enabled: true,
          time: ReminderTime(20, 0),
        );
        final h = await reminderHarness(
          gateway: gateway,
          prefs: {
            ReminderPrefs.journey('j1'): initial.encode(),
            ReminderPrefs.streakAlerts: false,
          },
        );
        addTearDown(h.container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: ReminderLifecycleHook(
              child: remindersApp(h, locale: const Locale('en')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scheduler = h.container.read(reminderSchedulerProvider);
        final twenty = DateTime.utc(2026, 10, 16, 13);
        final eighteen = DateTime.utc(2026, 10, 16, 11);
        expect(gateway.scheduled[kReminderIdBase]?.fireAt, twenty);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('reminders-preview-j1')))
              .data,
          contains('8:00 PM on this device'),
        );

        // A journal read failed before a native request. The old plan is still accurate.
        h.journeys.fail = true;
        await scheduler.reschedule();
        await tester.pump();
        expect(gateway.scheduled[kReminderIdBase]?.fireAt, twenty);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('reminders-preview-j1')))
              .data,
          contains('8:00 PM on this device'),
        );
        h.journeys.fail = false;

        await h.container
            .read(reminderSettingsProvider.notifier)
            .save('j1', initial.copyWith(time: const ReminderTime(18, 0)));
        const extra = kReminderIdBase + 40;
        if (failure == _Failure.cancel) {
          gateway.scheduled[extra] = NotificationRequest(
            id: extra,
            fireAt: twenty,
            title: 'obsolete',
            body: '',
            payload: 'j1',
          );
        }
        gateway.fail = failure;
        final applying = scheduler.reschedule();
        if (failure == _Failure.secondSchedule) {
          await gateway.writeStarted.future;
          expect(gateway.scheduled[kReminderIdBase]?.fireAt, eighteen);
          expect(
            gateway.scheduled[kReminderIdBase + 1]?.fireAt,
            twenty.add(const Duration(days: 1)),
          );
          await tester.pump();
          try {
            expect(
              find.text('Next reminder time unavailable.'),
              findsOneWidget,
            );
          } finally {
            gateway.releaseWrite.complete();
            await applying;
          }
        }
        await applying;
        await tester.pumpAndSettle();
        expect(gateway.scheduled[kReminderIdBase]?.fireAt, eighteen);
        expect(gateway.scheduled.containsKey(extra), isFalse);
        expect(find.text('Next reminder time unavailable.'), findsOneWidget);
        expect(find.text('No upcoming reminder scheduled.'), findsNothing);
        await tester.pump(const Duration(hours: 10));
        await tester.pump();
        expect(h.container.read(reminderBannerProvider), isNull);

        gateway.fail = null;
        await scheduler.reschedule();
        await tester.pumpAndSettle();
        expect(gateway.scheduled, hasLength(14));
        expect(
          gateway.scheduled.values.every(
            (request) => request.fireAt.hour == 11,
          ),
          isTrue,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('reminders-preview-j1')))
              .data,
          contains('6:00 PM on this device'),
        );
        await tester.pump(const Duration(hours: 8));
        await tester.pump();
        expect(h.container.read(reminderBannerProvider)?.journeyId, 'j1');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
