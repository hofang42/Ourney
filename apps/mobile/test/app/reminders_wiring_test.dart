import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/journey_clock.dart';
import 'package:ourney/app/overlays/reminder_banner.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney_core/ourney_core.dart';

import '../features/reminders/reminders_fakes.dart';
import 'test_helpers.dart';

void main() {
  testWidgets('an incoming reminder time updates the open screen and alarms', (
    tester,
  ) async {
    final original = reminderJourney().copyWith(reminderTime: '18:30');
    final other = reminderJourney(id: 'j2').copyWith(reminderTime: '15:00');
    final repo = _LiveReminderRepository([original, other]);
    addTearDown(repo.changes.close);
    final gateway = FakeNotificationGateway(granted: true);
    final c = await pumpOurneyApp(
      tester,
      initialPrefs: {
        ReminderPrefs.streakAlerts: false,
        ReminderPrefs.journey('j2'): const ReminderSetting(
          enabled: true,
          time: kDefaultReminderTime,
        ).encode(),
      },
      overrides: [
        notificationGatewayProvider.overrideWithValue(gateway),
        journeyRepositoryProvider.overrideWithValue(repo),
        checkInRepositoryProvider.overrideWithValue(
          FakeReminderCheckInRepository(),
        ),
        reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
        remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
      ],
    );
    c.read(routerProvider).go(AppRoutes.reminders);
    await tester.pumpAndSettle();
    List<DateTime> alarms(String id) => [
      for (final n in gateway.scheduled.values)
        if (n.payload == id) n.fireAt,
    ]..sort();
    final originalAlarms = alarms('j1');
    final localAlarms = alarms('j2');
    expect(originalAlarms.first, DateTime.utc(2026, 10, 16, 11, 30));
    expect(localAlarms.first, DateTime.utc(2026, 10, 16, 13));
    expect(find.textContaining('18:30 trên máy này'), findsOneWidget);

    repo.publish([
      other.copyWith(reminderTime: '17:00'),
      original.copyWith(reminderTime: '19:45'),
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('19:45'), findsWidgets);
    expect(alarms('j1').first, DateTime.utc(2026, 10, 16, 12, 45));
    expect(find.textContaining('19:45 trên máy này'), findsOneWidget);
    expect(alarms('j1').where(originalAlarms.contains), isEmpty);
    expect(alarms('j2'), localAlarms);

    repo.publish([reminderJourney(), other]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminders-time-j1')), findsNothing);
    expect(alarms('j1'), isEmpty);
    expect(alarms('j2'), localAlarms);
  });

  testWidgets(
    'app start initialises reminders, opens camera for tapped journey, and explains a missing journey (DE-16)',
    (tester) async {
      final gateway = FakeNotificationGateway(granted: true)..launch = 'j1';
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          notificationGatewayProvider.overrideWithValue(gateway),
          journeysClockProvider.overrideWithValue(
            Clock.fixed(DateTime.utc(2026, 10, 16, 5)),
          ),
          journeyRepositoryProvider.overrideWithValue(
            FakeReminderJourneyRepository([reminderJourney()]),
          ),
          checkInRepositoryProvider.overrideWithValue(
            FakeReminderCheckInRepository(),
          ),
          reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
          remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
        ],
      );
      await tester.pumpAndSettle();
      Uri currentUri() =>
          c.read(routerProvider).routerDelegate.currentConfiguration.uri;

      expect(gateway.initializeCalls, greaterThan(0));
      // Launched from a notification for active journey j1: camera opens for j1.
      expect(currentUri().path, AppRoutes.capture);
      expect(currentUri().queryParameters['journeyId'], 'j1');

      // A removed journey cannot silently target the active journey instead.
      c.read(routerProvider).go(AppRoutes.journeys);
      await tester.pumpAndSettle();
      gateway.onTap!('j2');
      await tester.pumpAndSettle();
      expect(currentUri().path, AppRoutes.journeys);
      expect(
        find.text('Hành trình của lời nhắc này không còn khả dụng.'),
        findsOneWidget,
      );
    },
  );

  for (final count in [0, 1, 2]) {
    testWidgets('removed reminder with $count other journeys leaves camera', (
      tester,
    ) async {
      final gateway = FakeNotificationGateway(granted: true);
      final journeys = [
        for (var i = 0; i < count; i++) reminderJourney(id: 'other$i'),
      ];
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          notificationGatewayProvider.overrideWithValue(gateway),
          journeyRepositoryProvider.overrideWithValue(
            FakeReminderJourneyRepository(journeys),
          ),
          checkInRepositoryProvider.overrideWithValue(
            FakeReminderCheckInRepository(),
          ),
          journeysClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
        ],
      );
      await tester.pumpAndSettle();
      gateway.onTap!('gone');
      await tester.pumpAndSettle();
      expect(c.read(routerProvider).state.uri.path, AppRoutes.journeys);
      expect(
        find.text('Hành trình của lời nhắc này không còn khả dụng.'),
        findsOneWidget,
      );
    });
  }

  for (final archived in [false, true]) {
    testWidgets('ended reminder opens its album (archived=$archived)', (
      tester,
    ) async {
      final gateway = FakeNotificationGateway(granted: true);
      final ended = reminderJourney(id: 'ended', status: JourneyStatus.ended);
      final repo = FakeReminderJourneyRepository([
        reminderJourney(id: 'other'),
        if (!archived) ended,
      ])..archived = [if (archived) ended];
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          journeyRepositoryProvider.overrideWithValue(repo),
          notificationGatewayProvider.overrideWithValue(gateway),
          checkInRepositoryProvider.overrideWithValue(
            FakeReminderCheckInRepository(),
          ),
          journeysClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
        ],
      );
      await tester.pumpAndSettle();
      await c.read(activeJourneyIdProvider.notifier).select('other');
      gateway.onTap!('ended');
      await tester.pumpAndSettle();
      expect(c.read(routerProvider).state.uri.path, AppRoutes.journey('ended'));
      expect(find.byKey(const ValueKey('journey-detail')), findsOneWidget);
    });
  }

  for (final failFirst in [false, true]) {
    testWidgets(
      'latest banner tap wins over earlier notification (error=$failFirst)',
      (tester) async {
        final gateway = FakeNotificationGateway(granted: true);
        final repo = _DelayedReminderRepository([
          reminderJourney(id: 'a'),
          reminderJourney(id: 'b'),
        ]);
        final c = await pumpOurneyApp(
          tester,
          overrides: [
            notificationGatewayProvider.overrideWithValue(gateway),
            journeyRepositoryProvider.overrideWithValue(repo),
            checkInRepositoryProvider.overrideWithValue(
              FakeReminderCheckInRepository(),
            ),
            journeysClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
          ],
        );
        await tester.pumpAndSettle();
        c
            .read(reminderBannerProvider.notifier)
            .show(
              const ReminderBannerData(
                journeyId: 'b',
                journeyName: 'B',
                skinId: 'quiet',
                kind: ReminderBannerKind.daily,
              ),
            );
        await tester.pumpAndSettle();
        final first = Completer<List<Journey>>();
        repo.nextRead = first.future;
        gateway.onTap!('a');
        await tester.tap(find.byKey(const ValueKey('reminder-banner-open')));
        await tester.pumpAndSettle();
        expect(c.read(activeJourneyIdProvider), 'b');
        if (failFirst) {
          first.completeError(StateError('offline'));
        } else {
          first.complete(repo.journeys);
        }
        await tester.pumpAndSettle();
        expect(
          c.read(routerProvider).state.uri.queryParameters['journeyId'],
          'b',
        );
        expect(c.read(activeJourneyIdProvider), 'b');
        expect(find.byKey(const ValueKey('ui-toast')), findsNothing);
      },
    );
  }

  testWidgets(
    'repeat notification tap for j1 after selecting j2 re-selects j1 on camera (DE-16)',
    (tester) async {
      final gateway = FakeNotificationGateway(granted: true);
      final j1 = reminderJourney(id: 'j1', title: 'Alpha');
      final j2 = reminderJourney(id: 'j2', title: 'Beta');
      final c = await pumpOurneyApp(
        tester,
        overrides: [
          notificationGatewayProvider.overrideWithValue(gateway),
          journeysClockProvider.overrideWithValue(
            Clock.fixed(DateTime.utc(2026, 10, 16, 5)),
          ),
          journeyRepositoryProvider.overrideWithValue(
            FakeReminderJourneyRepository([j1, j2]),
          ),
          checkInRepositoryProvider.overrideWithValue(
            FakeReminderCheckInRepository(),
          ),
          reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
          remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
        ],
      );
      await tester.pumpAndSettle();

      // 1. Tap notification for j1 -> camera URI is /capture?journeyId=j1.
      gateway.onTap!('j1');
      await tester.pumpAndSettle();
      expect(c.read(activeJourneyIdProvider), 'j1');
      expect(find.textContaining('Alpha'), findsWidgets);

      // 2. User switches active journey to j2 while Capture branch URI is still /capture?journeyId=j1.
      await c.read(activeJourneyIdProvider.notifier).select('j2');
      await tester.pumpAndSettle();
      expect(c.read(activeJourneyIdProvider), 'j2');
      expect(find.textContaining('Beta'), findsWidgets);

      // 3. Tapping a second notification for j1 re-selects j1 on camera.
      gateway.onTap!('j1');
      await tester.pumpAndSettle();
      expect(c.read(activeJourneyIdProvider), 'j1');
      expect(find.textContaining('Alpha'), findsWidgets);
    },
  );

  testWidgets('foreground reminder timer triggers ReminderBannerHost (DE-16)', (
    tester,
  ) async {
    final gateway = FakeNotificationGateway(granted: true);
    final checkIns = FakeReminderCheckInRepository()
      ..byJourney['j1'] = [
        reminderCheckIn('j1', const LocalDate(2026, 10, 15)),
      ];
    await pumpOurneyApp(
      tester,
      overrides: [
        notificationGatewayProvider.overrideWithValue(gateway),
        journeysClockProvider.overrideWithValue(
          Clock.fixed(DateTime.utc(2026, 10, 16, 5)),
        ),
        journeyRepositoryProvider.overrideWithValue(
          FakeReminderJourneyRepository([reminderJourney()]),
        ),
        checkInRepositoryProvider.overrideWithValue(checkIns),
        reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
        remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReminderBanner), findsNothing);

    // Streak alert is planned at 21:00 local (11h after reminderNow 10:00 local).
    await tester.pump(const Duration(hours: 11));
    await tester.pumpAndSettle();
    expect(find.byType(ReminderBanner), findsOneWidget);
    expect(find.byKey(const ValueKey('reminder-banner-j1')), findsOneWidget);
  });

  testWidgets('the in-app reminder banner opens the camera of its journey '
      '(bug.md 1.4, app.dart:58)', (tester) async {
    final gateway = FakeNotificationGateway(granted: true);
    final c = await pumpOurneyApp(
      tester,
      overrides: [
        notificationGatewayProvider.overrideWithValue(gateway),
        journeysClockProvider.overrideWithValue(
          Clock.fixed(DateTime.utc(2026, 10, 16, 5)),
        ),
        journeyRepositoryProvider.overrideWithValue(
          FakeReminderJourneyRepository([reminderJourney()]),
        ),
        checkInRepositoryProvider.overrideWithValue(
          FakeReminderCheckInRepository(),
        ),
        reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
        remindersClockProvider.overrideWithValue(Clock.fixed(reminderNow)),
      ],
    );
    await tester.pumpAndSettle();
    c.read(routerProvider).go(AppRoutes.journeys);
    await tester.pumpAndSettle();
    c
        .read(reminderBannerProvider.notifier)
        .show(
          const ReminderBannerData(
            journeyId: 'j1',
            journeyName: 'A',
            skinId: 'quiet',
            kind: ReminderBannerKind.daily,
          ),
        );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminder-banner-open')));
    await tester.pumpAndSettle();
    final uri = c.read(routerProvider).routerDelegate.currentConfiguration.uri;
    expect(uri.path, AppRoutes.capture);
    expect(uri.queryParameters['journeyId'], 'j1');
  });
}

class _LiveReminderRepository extends FakeReminderJourneyRepository {
  _LiveReminderRepository(super.journeys);
  final changes = StreamController<List<Journey>>.broadcast();

  void publish(List<Journey> next) {
    journeys = next;
    changes.add(next);
  }

  @override
  Stream<List<Journey>> watchActive() async* {
    yield journeys;
    yield* changes.stream;
  }
}

class _DelayedReminderRepository extends FakeReminderJourneyRepository {
  _DelayedReminderRepository(super.journeys);

  Future<List<Journey>>? nextRead;

  @override
  Stream<List<Journey>> watchActive() {
    final next = nextRead;
    nextRead = null;
    return next == null ? super.watchActive() : Stream.fromFuture(next);
  }
}
