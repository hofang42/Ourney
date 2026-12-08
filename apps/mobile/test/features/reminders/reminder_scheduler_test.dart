import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/locale_override.dart';
import 'package:ourney/app/overlays/reminder_banner.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney/features/reminders/domain/reminder_plan.dart';
import 'package:ourney/features/reminders/l10n/generated/reminders_localizations.dart';
import 'package:ourney/shared/time_zones.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:timezone/timezone.dart' as tz;

import 'reminders_fakes.dart';

const today = LocalDate(2026, 10, 16);

Map<String, Object> reminderOn(String id, [String time = '20:00']) => {
  ReminderPrefs.journey(id): ReminderSetting(
    enabled: true,
    time: ReminderTime.tryParse(time)!,
  ).encode(),
};

void main() {
  setUpAll(ensureTimeZonesLoaded);

  group('LocalNotificationGateway Android icon & accent color', () {
    test(
      'initializes and schedules with ic_stat_ourney and #FF8A3D accent color',
      () async {
        final plugin = _RecordingNotificationsPlugin();
        final gateway = LocalNotificationGateway(
          plugin: plugin,
          channelName: 'Nhắc check-in',
          channelDescription: 'Nhắc chụp ảnh hành trình mỗi ngày',
        );

        await gateway.schedule(
          NotificationRequest(
            id: kReminderIdBase,
            fireAt: DateTime.utc(2026, 10, 16, 13),
            title: 'Đến giờ check-in rồi',
            body: 'Tập mỗi ngày',
            payload: 'j1',
          ),
        );

        expect(plugin.initializedSettings?.android, isNotNull);
        expect(
          plugin.initializedSettings!.android!.defaultIcon,
          'ic_stat_ourney',
        );
        expect(
          plugin.initializedSettings!.android!.defaultIcon,
          kReminderSmallIcon,
        );

        final androidDetails = plugin.lastScheduledDetails?.android;
        expect(androidDetails, isNotNull);
        expect(androidDetails!.channelId, kReminderChannelId);
        expect(androidDetails.icon, 'ic_stat_ourney');
        expect(androidDetails.color, const Color(0xFFFF8A3D));
        expect(androidDetails.largeIcon, isNull);
      },
    );
  });

  group('ReminderSetting / prefs', () {
    test('round-trips through JSON and tolerates garbage', () {
      const s = ReminderSetting(enabled: true, time: ReminderTime(7, 30));
      expect(ReminderSetting.decode(s.encode()), s);
      expect(ReminderSetting.decode(null), ReminderSetting.off);
      expect(ReminderSetting.decode('nope'), ReminderSetting.off);
      expect(ReminderSetting.decode('[1]'), ReminderSetting.off);
      expect(
        ReminderSetting.decode('{"on": true, "time": "99:00"}'),
        const ReminderSetting(enabled: true, time: kDefaultReminderTime),
      );
      expect(s.activeTime, const ReminderTime(7, 30));
      expect(s.copyWith(enabled: false).activeTime, isNull);
    });

    test('journey keys exclude the reserved ones', () {
      expect(ReminderPrefs.journeyIdOf('reminders.abc'), 'abc');
      expect(ReminderPrefs.journeyIdOf(ReminderPrefs.streakAlerts), isNull);
      expect(ReminderPrefs.journeyIdOf(ReminderPrefs.permissionAsked), isNull);
      expect(ReminderPrefs.journeyIdOf('camera.lastJourneyId'), isNull);
      expect(ReminderPrefs.journeyIdOf('reminders.'), isNull);
    });

    test('settings controller loads and saves under reminders.<id>', () async {
      final h = await reminderHarness(
        prefs: {...reminderOn('a', '07:15'), 'camera.lastJourneyId': 'x'},
      );
      addTearDown(h.container.dispose);
      final settings = h.container.read(reminderSettingsProvider);
      expect(settings.keys, ['a']);
      expect(settings['a']!.time, const ReminderTime(7, 15));

      await h.container
          .read(reminderSettingsProvider.notifier)
          .save(
            'b',
            const ReminderSetting(enabled: true, time: ReminderTime(6, 0)),
          );
      expect(h.prefs.getString('reminders.b'), contains('06:00'));
      await h.container.read(reminderSettingsProvider.notifier).forget('a');
      expect(h.prefs.getString('reminders.a'), isNull);
      expect(h.container.read(reminderSettingsProvider).keys, ['b']);
    });

    test('streak alerts default on and persist', () async {
      final h = await reminderHarness();
      addTearDown(h.container.dispose);
      expect(h.container.read(streakAlertsEnabledProvider), isTrue);
      await h.container
          .read(streakAlertsEnabledProvider.notifier)
          .set(enabled: false);
      expect(h.prefs.getBool(ReminderPrefs.streakAlerts), isFalse);
    });
  });

  group('ReminderScheduler', () {
    test(
      'without permission nothing is scheduled and old reminders go',
      () async {
        final gateway = FakeNotificationGateway()..foreign.add(1);
        final h = await reminderHarness(
          gateway: gateway,
          prefs: reminderOn('j1'),
        );
        addTearDown(h.container.dispose);
        gateway.scheduled[kReminderIdBase + 3] = _dummy(kReminderIdBase + 3);

        await h.container.read(reminderSchedulerProvider).reschedule();

        expect(gateway.scheduled, isEmpty);
        expect(gateway.foreign, {1}, reason: 'other ids are not ours');
      },
    );

    test(
      'schedules 14 localized reminders with the journey as payload',
      () async {
        final gateway = FakeNotificationGateway(granted: true)..foreign.add(7);
        final h = await reminderHarness(
          gateway: gateway,
          prefs: {...reminderOn('j1'), ReminderPrefs.streakAlerts: false},
        );
        addTearDown(h.container.dispose);

        await h.container.read(reminderSchedulerProvider).reschedule();

        expect(gateway.scheduled, hasLength(14));
        expect(gateway.foreign, {7});
        final first = gateway.scheduled[kReminderIdBase]!;
        expect(first.payload, 'j1');
        expect(first.title, 'Đến giờ check-in rồi');
        expect(first.body, contains('Tập mỗi ngày'));
        // 20:00 in Ho Chi Minh = 13:00Z.
        expect(first.fireAt, DateTime.utc(2026, 10, 16, 13));
        expect(
          gateway.scheduled.keys.every(
            (id) => id >= kReminderIdBase && id < kReminderIdBase + 64,
          ),
          isTrue,
        );
      },
    );

    test(
      'changing cadence replaces pending reminders for just that journey',
      () async {
        final daily = reminderJourney(id: 'daily');
        final site = reminderJourney(id: 'site');
        final h = await reminderHarness(
          gateway: FakeNotificationGateway(granted: true),
          journeys: [site, daily],
          prefs: {...reminderOn(site.id), ...reminderOn(daily.id)},
        );
        addTearDown(h.container.dispose);
        for (final j in [site, daily]) {
          h.checkIns.byJourney[j.id] = [
            reminderCheckIn(j.id, today.addDays(-1)),
          ];
        }
        final scheduler = h.container.read(reminderSchedulerProvider);
        await scheduler.reschedule();
        List<DateTime> times(String id) => [
          for (final request in h.gateway.scheduled.values)
            if (request.payload == id) request.fireAt,
        ]..sort();
        final originalSite = times(site.id);
        final originalDaily = times(daily.id);
        expect(originalSite, contains(DateTime.utc(2026, 10, 16, 14)));
        h.journeys.journeys = [
          site.copyWith(dna: {'cadence': 'progress'}),
          daily,
        ];
        await scheduler.reschedule();
        expect(times(site.id), isEmpty);
        expect(times(daily.id), originalDaily);
        h.journeys.journeys = [site, daily];
        await scheduler.reschedule();
        expect(times(site.id), originalSite);
        expect(times(daily.id), originalDaily);
      },
    );

    test('a check-in today removes today and adds tomorrow\'s alert', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
      );
      addTearDown(h.container.dispose);
      h.checkIns.byJourney['j1'] = [reminderCheckIn('j1', today.addDays(-1))];

      await h.container.read(reminderSchedulerProvider).reschedule();
      final before = gateway.scheduled.values.toList()
        ..sort((a, b) => a.fireAt.compareTo(b.fireAt));
      expect(before.first.fireAt, DateTime.utc(2026, 10, 16, 13));
      final alert = before[1];
      expect(alert.title, 'Hôm nay bạn muốn lưu tấm nào?');
      expect(alert.body, 'Tập mỗi ngày: một tấm hôm nay là đủ rồi.');
      expect(alert.fireAt, DateTime.utc(2026, 10, 16, 14)); // 21:00 local

      h.checkIns.byJourney['j1'] = [
        reminderCheckIn('j1', today.addDays(-1)),
        reminderCheckIn('j1', today),
      ];
      await h.container.read(reminderSchedulerProvider).reschedule();
      final after = gateway.scheduled.values.toList()
        ..sort((a, b) => a.fireAt.compareTo(b.fireAt));
      expect(after, hasLength(14)); // 13 reminders + tomorrow's alert
      expect(after.first.fireAt, DateTime.utc(2026, 10, 17, 13));
      expect(after[1].body, 'Tập mỗi ngày: một tấm hôm nay là đủ rồi.');
    });

    test('only the user\'s own check-ins count when signed in', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: {...reminderOn('j1'), ReminderPrefs.streakAlerts: false},
        overrides: [currentUserIdProvider.overrideWithBuild((ref, _) => 'u1')],
      );
      addTearDown(h.container.dispose);
      h.checkIns.byJourney['j1'] = [reminderCheckIn('j1', today, user: 'u2')];
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled, hasLength(14));
    });

    test('late joiners get nothing before their join date', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final j = reminderJourney(start: const LocalDate(2026, 10, 1));
      final h = await reminderHarness(
        journeys: [j],
        gateway: gateway,
        prefs: {...reminderOn('j1'), ReminderPrefs.streakAlerts: false},
      );
      addTearDown(h.container.dispose);
      h.journeys.memberships['j1'] = Membership(
        journeyId: 'j1',
        userId: 'u1',
        role: MemberRole.member,
        status: MemberStatus.active,
        joinedAt: DateTime.utc(2026, 10, 20, 2), // 09:00 local on the 20th
      );
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled, hasLength(10)); // 20..29
    });

    test('ended journeys and journeys without reminders are skipped', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        journeys: [
          reminderJourney(id: 'ended', status: JourneyStatus.ended),
          reminderJourney(id: 'off'),
        ],
        gateway: gateway,
        prefs: {...reminderOn('ended'), ReminderPrefs.streakAlerts: false},
      );
      addTearDown(h.container.dispose);
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled, isEmpty);
    });

    test('never more than 64 pending', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final ids = ['a', 'b', 'c', 'd', 'e'];
      final h = await reminderHarness(
        journeys: [for (final id in ids) reminderJourney(id: id)],
        gateway: gateway,
        prefs: {for (final id in ids) ...reminderOn(id)},
      );
      addTearDown(h.container.dispose);
      for (final id in ids) {
        h.checkIns.byJourney[id] = [reminderCheckIn(id, today.addDays(-1))];
      }
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled, hasLength(64));
    });

    test('a data layer failure keeps the previous schedule', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
        failJourneys: true,
      );
      addTearDown(h.container.dispose);
      gateway.scheduled[kReminderIdBase] = _dummy(kReminderIdBase);
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled.keys, [kReminderIdBase]);
    });

    test('an unwired repository is not an error', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
        unwiredJourneys: true,
      );
      addTearDown(h.container.dispose);
      await expectLater(
        h.container.read(reminderSchedulerProvider).reschedule(),
        completes,
      );
      expect(gateway.scheduled, isEmpty);
    });

    test(
      'disposing during a check-in read drops active and queued work',
      () async {
        final gateway = FakeNotificationGateway(granted: true);
        final replacement = await reminderHarness(
          journeys: [reminderJourney(id: 'new')],
          gateway: gateway,
          prefs: reminderOn('new'),
        );
        addTearDown(replacement.container.dispose);
        final blocked = _DelayedCheckIns();
        final old = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(
              replacement.container.read(appConfigProvider),
            ),
            sharedPreferencesProvider.overrideWithValue(replacement.prefs),
            journeyRepositoryProvider.overrideWithValue(
              FakeReminderJourneyRepository([
                reminderJourney(id: 'old').copyWith(reminderTime: '17:00'),
              ]),
            ),
            checkInRepositoryProvider.overrideWithValue(blocked),
            reminderDeviceTimezoneProvider.overrideWith((ref) async => hcm),
            notificationGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(old.dispose);
        final messages = <String>[];
        final previousPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message != null) messages.add(message);
        };
        addTearDown(() => debugPrint = previousPrint);

        final scheduler = old.read(reminderSchedulerProvider);
        final active = scheduler.reschedule();
        await blocked.started.future;
        final queued = scheduler.reschedule();
        old.dispose();
        await replacement.container
            .read(reminderSchedulerProvider)
            .reschedule();
        final alarms = Map.of(gateway.scheduled);
        expect(alarms, hasLength(14));
        expect(alarms.values.map((r) => r.payload), everyElement('new'));
        blocked.release.complete();
        await Future.wait([active, queued]);
        expect(gateway.scheduled, alarms);
        expect(gateway.initializeCalls, 2);
        expect(
          messages.where((m) => m.startsWith('reminders: reschedule skipped:')),
          isEmpty,
        );
      },
    );

    test('a replacement applies after an already dispatched native write', () async {
      final gateway = _DelayedFirstWrite();
      final old = await reminderHarness(
        journeys: [reminderJourney(id: 'old')],
        gateway: gateway,
        prefs: reminderOn('old'),
      );
      addTearDown(old.container.dispose);
      final ready = Completer<void>();
      final replacement = await reminderHarness(
        journeys: [reminderJourney(id: 'new')],
        gateway: gateway,
        prefs: reminderOn('new'),
        clock: Clock(() {
          if (!ready.isCompleted) ready.complete();
          return reminderNow;
        }),
      );
      addTearDown(replacement.container.dispose);
      final oldWork = old.container
          .read(reminderSchedulerProvider)
          .reschedule();
      await gateway.started.future;
      old.container.dispose();
      final newWork = replacement.container
          .read(reminderSchedulerProvider)
          .reschedule();
      await ready.future;
      // Give the ready plan a turn to apply while the old native call is held.
      await Future<void>.delayed(Duration.zero);
      gateway.release.complete();
      await Future.wait([oldWork, newWork]);
      expect(gateway.scheduled, hasLength(14));
      expect(
        gateway.scheduled.values.map((r) => r.payload),
        everyElement('new'),
      );
    });

    test('concurrent reschedules are serialised', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
      );
      addTearDown(h.container.dispose);
      final scheduler = h.container.read(reminderSchedulerProvider);
      await Future.wait([
        scheduler.reschedule(),
        scheduler.reschedule(),
        scheduler.reschedule(),
      ]);
      expect(gateway.scheduled, hasLength(14));
    });

    test('English device gets English texts', () async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
        locale: const Locale('en'),
      );
      addTearDown(h.container.dispose);
      await h.container.read(reminderSchedulerProvider).reschedule();
      expect(gateway.scheduled[kReminderIdBase]!.title, 'Time to check in');
    });

    test(
      'UX-27: streak alert notification and banner deadline use journey-timezone midnight in device timezone',
      () async {
        final gateway = FakeNotificationGateway(granted: true);
        // Journey is in Asia/Ho_Chi_Minh (UTC+7), device is in Asia/Tokyo (UTC+9):
        // journey midnight (00:00 UTC+7) is 02:00 device time.
        final h = await reminderHarness(
          gateway: gateway,
          prefs: reminderOn('j1'),
          locale: const Locale('en'),
          deviceTimezone: 'Asia/Tokyo',
        );
        addTearDown(h.container.dispose);
        h.checkIns.byJourney['j1'] = [reminderCheckIn('j1', today.addDays(-1))];

        await h.container.read(reminderSchedulerProvider).reschedule();
        final alerts = gateway.scheduled.values
            .where((n) => n.title == 'What photo do you want to save today?')
            .toList();
        expect(alerts, hasLength(1));
        expect(
          alerts.single.body,
          contains('(new journey day starts at 02:00)'),
        );
      },
    );

    test(
      'gentle streak-alert copy (vi + en) contains no loss, midnight, or deadline wording',
      () {
        final forbidden = RegExp(
          r'mất|midnight|nửa đêm|\bends\b|\buntil\b|keeps it going|chuỗi|streak|còn kịp',
          caseSensitive: false,
        );
        for (final locale in [const Locale('vi'), const Locale('en')]) {
          final l10n = lookupRemindersL10n(locale);
          final samples = {
            'reminders_alertTitle': l10n.reminders_alertTitle,
            'reminders_alertBody': l10n.reminders_alertBody('Weight loss'),
            'reminders_alertBodyAt': l10n.reminders_alertBodyAt(
              'Weight loss',
              '02:00',
            ),
            'reminders_streakAlertTitle': l10n.reminders_streakAlertTitle,
            'reminders_streakAlertSubtitle': l10n.reminders_streakAlertSubtitle,
            'reminders_permissionMessage': l10n.reminders_permissionMessage,
            'reminders_channelDescription': l10n.reminders_channelDescription,
          };
          for (final entry in samples.entries) {
            expect(
              forbidden.hasMatch(entry.value),
              isFalse,
              reason:
                  '${locale.languageCode} ${entry.key} must be gentle: "${entry.value}"',
            );
          }
        }
      },
    );

    test(
      'F-32: schedules reminders from synced journey.reminderTime when local prefs have no entry',
      () async {
        final gateway = FakeNotificationGateway(granted: true);
        final syncedJourney = Journey(
          id: 'j-synced',
          ownerId: 'u1',
          kind: JourneyKind.solo,
          templateId: TemplateId.custom,
          title: 'Đọc sách',
          emoji: '📖',
          startDate: const LocalDate(2026, 10, 1),
          durationDays: 30,
          timezone: hcm,
          visibility: JourneyVisibility.private,
          status: JourneyStatus.active,
          reminderTime: '19:30',
        );
        final h = await reminderHarness(
          journeys: [syncedJourney],
          gateway: gateway,
          // No `reminders.j-synced` in SharedPreferences (e.g. after re-sign-in).
          prefs: {ReminderPrefs.streakAlerts: false},
        );
        addTearDown(h.container.dispose);

        await h.container.read(reminderSchedulerProvider).reschedule();

        expect(gateway.scheduled, hasLength(14));
        // 19:30 in Ho Chi Minh (UTC+7) = 12:30Z.
        expect(
          gateway.scheduled[kReminderIdBase]!.fireAt,
          DateTime.utc(2026, 10, 16, 12, 30),
        );

        // Turning it off locally overrides the synced journey.reminderTime.
        await h.container
            .read(reminderSettingsProvider.notifier)
            .save(
              'j-synced',
              const ReminderSetting(
                enabled: false,
                time: ReminderTime(19, 30),
              ),
            );
        await h.container.read(reminderSchedulerProvider).reschedule();
        expect(gateway.scheduled, isEmpty);
      },
    );
  });

  group('ReminderLifecycleHook', () {
    testWidgets(
      'UX-27: resume reads the OS zone for scheduled and visible reminders',
      (tester) async {
        final gateway = FakeNotificationGateway(granted: true);
        var zone = 'Asia/Tokyo';
        final zonesRead = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        const channel = MethodChannel('flutter_timezone');
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'getLocalTimezone') throw MissingPluginException();
          zonesRead.add(zone);
          return zone;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final h = await reminderHarness(
          gateway: gateway,
          // 09:00 Asia/Tokyo (00:00Z) is already past reminderNow (03:00Z),
          // so the next planned notification is today's 21:00 ICT streak alert (14:00Z).
          prefs: reminderOn('j1', '09:00'),
          locale: const Locale('en'),
          deviceTimezone: null,
        );
        addTearDown(h.container.dispose);
        h.checkIns.byJourney['j1'] = [reminderCheckIn('j1', today.addDays(-1))];

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: const ReminderLifecycleHook(child: SizedBox()),
          ),
        );
        await tester.pumpAndSettle();

        NotificationRequest alert() => gateway.scheduled.values.singleWhere(
          (n) => n.title == 'What photo do you want to save today?',
        );
        final fireAt = alert().fireAt;
        expect(alert().body, contains('(new journey day starts at 02:00)'));

        Future<void> resumeIn(String newZone) async {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          zone = newZone;
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
        }

        await resumeIn('Asia/Singapore');
        expect(zonesRead, ['Asia/Tokyo', 'Asia/Singapore']);
        expect(
          h.container.read(reminderDeviceTimezoneProvider).value,
          'Asia/Singapore',
        );
        expect(alert().fireAt, fireAt);
        expect(alert().body, contains('(new journey day starts at 01:00)'));

        await tester.pump(const Duration(hours: 11));
        await tester.pump();

        final banner = h.container.read(reminderBannerProvider);
        expect(banner, isNotNull);
        expect(banner!.kind, ReminderBannerKind.streak);
        expect(banner.deadline, '01:00');

        await resumeIn('Asia/Bangkok');
        expect(alert().fireAt, fireAt);
        expect(alert().body, contains('one photo today is plenty.'));
        expect(alert().body, isNot(contains('starts at')));
        expect(h.container.read(reminderBannerProvider)?.deadline, '00:00');
      },
    );
    testWidgets('reschedules on start and on resume, routes taps', (
      tester,
    ) async {
      final gateway = FakeNotificationGateway(granted: true)..launch = 'j1';
      final h = await reminderHarness(
        gateway: gateway,
        prefs: reminderOn('j1'),
      );
      addTearDown(h.container.dispose);
      final opened = <String>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: ReminderLifecycleHook(
            onOpenJourney: opened.add,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, ['j1']);
      expect(gateway.scheduled, isNotEmpty);

      gateway.scheduled.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(gateway.scheduled, isNotEmpty);

      gateway.onTap!('j2');
      expect(opened, ['j1', 'j2']);
    });

    testWidgets('the language picked in the app rewrites pending texts '
        '(bug.md 1.4, notification_gateway.dart:218)', (tester) async {
      final gateway = FakeNotificationGateway(granted: true);
      final h = await reminderHarness(
        gateway: gateway,
        // Picked in-app earlier; the test device itself is English.
        prefs: {...reminderOn('j1'), LocaleOverride.prefsKey: 'vi'},
        locale: null,
      );
      addTearDown(h.container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: const ReminderLifecycleHook(child: SizedBox()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        gateway.scheduled[kReminderIdBase]!.title,
        isNot('Time to check in'),
      );

      await h.container
          .read(localeOverrideProvider.notifier)
          .set(const Locale('en'));
      await tester.pumpAndSettle();
      expect(gateway.scheduled[kReminderIdBase]!.title, 'Time to check in');
    });
  });
}

class _DelayedCheckIns extends FakeReminderCheckInRepository {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Stream<List<CheckIn>> watchForJourney(
    String journeyId, {
    String? userId,
  }) async* {
    started.complete();
    await release.future;
    yield [];
  }
}

class _DelayedFirstWrite extends FakeNotificationGateway {
  _DelayedFirstWrite() : super(granted: true);

  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> schedule(NotificationRequest request) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    await super.schedule(request);
  }
}

class _RecordingNotificationsPlugin implements FlutterLocalNotificationsPlugin {
  InitializationSettings? initializedSettings;
  NotificationDetails? lastScheduledDetails;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    initializedSettings = settings;
    return true;
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    lastScheduledDetails = notificationDetails;
  }

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

NotificationRequest _dummy(int id) => NotificationRequest(
  id: id,
  fireAt: DateTime.utc(2026, 10, 20),
  title: 'old',
  body: 'old',
  payload: 'old',
);
