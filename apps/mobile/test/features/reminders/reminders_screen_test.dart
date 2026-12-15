import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney/features/reminders/domain/reminder_plan.dart';
import 'package:ourney_core/ourney_core.dart';

import 'reminders_fakes.dart';

Finder byKey(String key) => find.byKey(ValueKey(key));

String previewText(WidgetTester tester, [String id = 'j1']) =>
    tester.widget<Text>(byKey('reminders-preview-$id')).data!;

class _FailedFirstRequest extends FakeNotificationGateway {
  bool fail = true;

  @override
  Future<void> openSettings() async => throw StateError('Settings unavailable');

  @override
  Future<bool> requestPermission() async {
    if (fail) {
      fail = false;
      throw StateError('OS prompt unavailable');
    }
    return super.requestPermission();
  }
}

void main() {
  testWidgets('each scheduled preview names its own journey', (tester) async {
    final h = await reminderHarness(
      gateway: FakeNotificationGateway(granted: true),
      journeys: [
        reminderJourney().copyWithReminder('07:00'),
        reminderJourney(id: 'j2', title: 'Đi bộ').copyWithReminder('18:00'),
      ],
    );
    addTearDown(h.container.dispose);
    await h.container.read(reminderSchedulerProvider).reschedule();
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();

    for (final (id, title, time) in [
      ('j1', 'Tập mỗi ngày', '07:00'),
      ('j2', 'Đi bộ', '18:00'),
    ]) {
      final preview = previewText(tester, id);
      expect(preview, contains(time));
      expect(find.bySemanticsLabel('$title\n$preview'), findsOneWidget);
      expect(
        tester.getSemantics(byKey('reminders-preview-$id')).label,
        '$title\n$preview',
      );
    }
  });

  for (final vi in [true, false]) {
    testWidgets(
      'large text distinguishes evening alerts from daily reminders for each journey (vi=$vi)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await reminderHarness(
          gateway: FakeNotificationGateway(granted: true),
          journeys: [
            reminderJourney(),
            reminderJourney(id: 'j2', title: 'Walk'),
          ],
        );
        addTearDown(h.container.dispose);
        h.checkIns.byJourney['j1'] = [
          reminderCheckIn('j1', const LocalDate(2026, 10, 15)),
        ];
        await h.container.read(reminderSchedulerProvider).reschedule();
        await tester.pumpWidget(
          remindersApp(h, locale: Locale(vi ? 'vi' : 'en')),
        );
        await tester.pumpAndSettle();

        expect(h.gateway.scheduled.values.single.payload, 'j1');
        for (final (id, title, expected) in [
          (
            'j1',
            'Tập mỗi ngày',
            vi
                ? 'Lần nhắc chụp ảnh buổi tối tới'
                : 'Next evening photo reminder',
          ),
          (
            'j2',
            'Walk',
            vi
                ? 'Chưa có lịch nhắc chụp ảnh buổi tối cho hành trình này.'
                : 'No evening photo reminder scheduled for this journey.',
          ),
        ]) {
          final toggle = byKey('reminders-toggle-$id');
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          final semantics = tester.getSemantics(toggle);
          expect(
            semantics.label,
            vi ? 'Nhắc hằng ngày cho $title' : 'Daily reminder for $title',
          );
          expect(
            semantics,
            isSemantics(hasToggledState: true, isToggled: false),
          );
          expect(
            find.descendant(
              of: toggle,
              matching: find.text(
                vi ? 'Nhắc hằng ngày đang tắt' : 'Daily reminder off',
              ),
            ),
            findsOneWidget,
          );
          expect(byKey('reminders-time-$id'), findsNothing);

          final preview = byKey('reminders-preview-$id');
          await tester.ensureVisible(preview);
          await tester.pumpAndSettle();
          expect(previewText(tester, id), startsWith(expected));
          expect(
            tester.getSemantics(preview).label,
            '$title\n${previewText(tester, id)}',
          );
        }
        final evening = byKey('reminders-streak-alert');
        await tester.ensureVisible(evening);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(evening),
          isSemantics(hasToggledState: true, isToggled: true),
        );
        await tester.tap(evening);
        await tester.pumpAndSettle();
        expect(h.gateway.scheduled, isEmpty);
        expect(byKey('reminders-preview-j1'), findsNothing);
        expect(byKey('reminders-preview-j2'), findsNothing);
        expect(
          tester.getSemantics(evening),
          isSemantics(hasToggledState: true, isToggled: false),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('notification permission has one action for all journeys', (
    tester,
  ) async {
    final h = await reminderHarness(
      journeys: [
        reminderJourney(),
        reminderJourney(id: 'j2', title: 'Walk'),
      ],
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h, locale: const Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('Turn on notifications'), findsOneWidget);
    await tester.tap(find.text('Turn on notifications'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('reminders-permission-continue'));
    await tester.pumpAndSettle();
    expect(h.gateway.requests, 1);
    expect(find.text('Turn on notifications'), findsNothing);
  });

  testWidgets('a failed OS request leaves the saved time available to retry', (
    tester,
  ) async {
    final h = await reminderHarness(
      journeys: [reminderJourney().copyWithReminder('07:00')],
      gateway: _FailedFirstRequest(),
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    final enable = byKey('reminders-enable-notifications');
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.ensureVisible(enable);
      await tester.tap(enable);
      await tester.pumpAndSettle();
      await tester.tap(byKey('reminders-permission-continue'));
      await tester.pumpAndSettle();
      if (attempt == 0) {
        expect(byKey('ui-toast'), findsOneWidget);
        expect(byKey('reminders-open-settings'), findsNothing);
        expect(h.gateway.scheduled, isEmpty);
      }
    }
    expect(previewText(tester), contains('07:00'));
    expect(h.gateway.scheduled.values.first.fireAt, DateTime.utc(2026, 10, 17));
  });

  testWidgets('a failed Settings launch keeps the action and saved reminder', (
    tester,
  ) async {
    final h = await reminderHarness(
      journeys: [reminderJourney().copyWithReminder('07:00')],
      prefs: {ReminderPrefs.permissionAsked: true},
      gateway: _FailedFirstRequest(),
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    await tester.tap(byKey('reminders-open-settings'));
    await tester.pumpAndSettle();
    expect(byKey('ui-toast'), findsOneWidget);
    expect(byKey('reminders-open-settings'), findsOneWidget);
    expect(byKey('reminders-time-j1'), findsOneWidget);
    expect(h.gateway.requests, 0);
  });

  testWidgets('toggle row reads the localized toggle label', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await reminderHarness();
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Nhắc hằng ngày cho Tập mỗi ngày'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('first reminder: rationale, OS prompt, saved and scheduled', (
    tester,
  ) async {
    final h = await reminderHarness();
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();

    expect(find.text('Tập mỗi ngày'), findsOneWidget);
    expect(find.text('Nhắc hằng ngày đang tắt'), findsOneWidget);
    expect(h.gateway.requests, 0, reason: 'never asked on open (FR-A3)');

    await tester.tap(byKey('reminders-toggle-j1'));
    await tester.pumpAndSettle();
    expect(byKey('reminders-permission-dialog'), findsOneWidget);
    await tester.tap(byKey('reminders-permission-continue'));
    await tester.pumpAndSettle();

    expect(h.gateway.requests, 1);
    expect(h.prefs.getBool(ReminderPrefs.permissionAsked), isTrue);
    expect(
      ReminderSetting.decode(h.prefs.getString('reminders.j1')).enabled,
      isTrue,
    );
    expect(byKey('reminders-time-j1'), findsOneWidget);
    expect(h.gateway.scheduled.length, greaterThan(0));
    expect(byKey('reminders-denied'), findsNothing);
  });

  testWidgets('"not now" keeps the reminder off and asks nothing', (
    tester,
  ) async {
    final h = await reminderHarness();
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();

    await tester.tap(byKey('reminders-toggle-j1'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('reminders-permission-later'));
    await tester.pumpAndSettle();

    expect(h.gateway.requests, 0);
    expect(h.prefs.getString('reminders.j1'), isNull);
    expect(find.text('Nhắc hằng ngày đang tắt'), findsOneWidget);
  });

  testWidgets('denied permission: saved anyway, banner opens settings', (
    tester,
  ) async {
    final h = await reminderHarness(
      gateway: FakeNotificationGateway(grantOnRequest: false),
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();

    await tester.tap(byKey('reminders-toggle-j1'));
    await tester.pumpAndSettle();
    await tester.tap(byKey('reminders-permission-continue'));
    await tester.pumpAndSettle();

    expect(byKey('reminders-denied'), findsOneWidget);
    expect(find.text('Thông báo đang tắt'), findsOneWidget);
    expect(previewText(tester), 'Bật thông báo để nhận lời nhắc trên máy này.');
    expect(h.gateway.scheduled, isEmpty);
    expect(
      ReminderSetting.decode(h.prefs.getString('reminders.j1')).enabled,
      isTrue,
    );

    await tester.ensureVisible(byKey('reminders-open-settings'));
    await tester.tap(byKey('reminders-open-settings'));
    await tester.pumpAndSettle();
    expect(h.gateway.settingsOpened, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    h.gateway.granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(byKey('reminders-denied'), findsNothing);
    expect(h.gateway.scheduled, isNotEmpty);
    expect(previewText(tester), contains('20:00'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    h.gateway.granted = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(byKey('reminders-open-settings'), findsOneWidget);
    expect(h.gateway.scheduled, isEmpty);
    expect(h.gateway.requests, 1);
  });

  testWidgets('already asked and denied: no second prompt, banner shown', (
    tester,
  ) async {
    final h = await reminderHarness(
      prefs: {ReminderPrefs.permissionAsked: true},
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    // Streak alerts are on by default, so the banner already shows.
    expect(byKey('reminders-denied'), findsOneWidget);

    await tester.tap(byKey('reminders-toggle-j1'));
    await tester.pumpAndSettle();
    expect(byKey('reminders-permission-dialog'), findsNothing);
    expect(h.gateway.requests, 0);
  });

  testWidgets('granted: toggling off cancels the reminders', (tester) async {
    final h = await reminderHarness(
      gateway: FakeNotificationGateway(granted: true),
      prefs: {
        'reminders.j1': const ReminderSetting(
          enabled: true,
          time: kDefaultReminderTime,
        ).encode(),
        ReminderPrefs.streakAlerts: false,
      },
    );
    addTearDown(h.container.dispose);
    await h.container.read(reminderSchedulerProvider).reschedule();
    expect(h.gateway.scheduled, hasLength(14));

    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    expect(find.textContaining('20:00'), findsWidgets);

    await tester.tap(byKey('reminders-toggle-j1'));
    await tester.pumpAndSettle();
    expect(h.gateway.scheduled, isEmpty);
    expect(byKey('reminders-time-j1'), findsNothing);
    expect(byKey('reminders-preview-j1'), findsNothing);
  });

  for (final (zone, deviceTime, deviceDay) in [
    (hcm, '21:00', 16),
    ('Asia/Tokyo', '23:00', 16),
    ('Pacific/Auckland', '03:00', 17),
  ]) {
    testWidgets('next eligible evening alert on a device in $zone', (
      tester,
    ) async {
      final h = await reminderHarness(
        gateway: FakeNotificationGateway(granted: true),
        journeys: [
          reminderJourney(),
          reminderJourney(id: 'j2', title: 'Đi bộ'),
        ],
        deviceTimezone: zone,
      );
      addTearDown(h.container.dispose);
      h.checkIns.byJourney['j1'] = [
        reminderCheckIn('j1', const LocalDate(2026, 10, 15)),
      ];
      await h.container.read(reminderSchedulerProvider).reschedule();
      await tester.pumpWidget(remindersApp(h));
      await tester.pumpAndSettle();

      final pending = h.gateway.scheduled.values.single;
      expect(pending.payload, 'j1');
      expect(pending.fireAt, DateTime.utc(2026, 10, 16, 14));
      final material = MaterialLocalizations.of(
        tester.element(byKey('reminders-preview-j1')),
      );
      final date = material.formatMediumDate(DateTime(2026, 10, deviceDay));
      final preview = previewText(tester);
      expect(
        preview,
        startsWith(
          'Lần nhắc chụp ảnh buổi tối tới ($date): $deviceTime trên máy này',
        ),
      );
      if (zone == hcm) {
        expect(preview, isNot(contains('giờ hành trình')));
      } else if (deviceDay == 16) {
        expect(preview, endsWith('21:00 giờ hành trình'));
      } else {
        final journeyDate = material.formatMediumDate(DateTime(2026, 10, 16));
        expect(preview, endsWith('21:00 ($journeyDate) giờ hành trình'));
      }
      expect(
        previewText(tester, 'j2'),
        'Chưa có lịch nhắc chụp ảnh buổi tối cho hành trình này.',
      );
    });
  }

  testWidgets(
    'checked-in status follows the journey day and clears at its midnight',
    (tester) async {
      var now = DateTime.utc(2026, 10, 16, 16, 59); // 01:59 on Oct 17 in Tokyo.
      final h = await reminderHarness(
        gateway: FakeNotificationGateway(granted: true),
        prefs: {
          'reminders.j1': const ReminderSetting(
            enabled: true,
            time: kDefaultReminderTime,
          ).encode(),
        },
        deviceTimezone: 'Asia/Tokyo',
        clock: Clock(() => now),
      );
      addTearDown(h.container.dispose);
      h.checkIns.byJourney['j1'] = [
        reminderCheckIn('j1', const LocalDate(2026, 10, 16)),
      ];
      await h.container.read(reminderSchedulerProvider).reschedule();
      await tester.pumpWidget(remindersApp(h));
      await tester.pumpAndSettle();

      expect(
        h.gateway.scheduled[kReminderIdBase]!.fireAt,
        DateTime.utc(2026, 10, 17, 11),
      );
      expect(previewText(tester), contains('Bạn đã check-in'));
      expect(
        previewText(tester),
        contains('20:00 trên máy này · 18:00 giờ hành trình'),
      );
      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(previewText(tester), isNot(contains('đã check-in')));

      // Once the daily reminder fires, the evening alert is next on the same device.
      now = DateTime.utc(2026, 10, 17, 11);
      await tester.pump(const Duration(hours: 18));
      await tester.pump();
      expect(
        previewText(tester),
        contains('23:00 trên máy này · 21:00 giờ hành trình'),
      );
    },
  );

  testWidgets(
    'spring-forward preview shows the scheduled wall time for a skipped hour',
    (tester) async {
      final h = await reminderHarness(
        gateway: FakeNotificationGateway(granted: true),
        deviceTimezone: 'America/New_York',
        clock: Clock.fixed(DateTime.utc(2027, 3, 14, 5)),
        journeys: [reminderJourney(start: const LocalDate(2027, 3, 1))],
        prefs: {
          'reminders.j1': const ReminderSetting(
            enabled: true,
            time: ReminderTime(2, 30),
          ).encode(),
        },
      );
      addTearDown(h.container.dispose);
      await h.container.read(reminderSchedulerProvider).reschedule();
      await tester.pumpWidget(remindersApp(h));
      await tester.pumpAndSettle();

      expect(
        h.gateway.scheduled[kReminderIdBase]!.fireAt,
        DateTime.utc(2027, 3, 14, 7, 30),
      );
      expect(
        previewText(tester),
        contains('03:30 trên máy này · 14:30 giờ hành trình'),
      );
    },
  );

  testWidgets(
    'saving a new time replaces the device request and updates its preview',
    (tester) async {
      final h = await reminderHarness(
        gateway: FakeNotificationGateway(granted: true),
        prefs: {
          'reminders.j1': const ReminderSetting(
            enabled: true,
            time: kDefaultReminderTime,
          ).encode(),
        },
        deviceTimezone: 'Asia/Tokyo',
      );
      addTearDown(h.container.dispose);
      h.checkIns.byJourney['j1'] = [
        reminderCheckIn('j1', const LocalDate(2026, 10, 15)),
      ];
      await h.container.read(reminderSchedulerProvider).reschedule();
      await tester.pumpWidget(remindersApp(h, locale: const Locale('en')));
      await tester.pumpAndSettle();
      expect(
        h.gateway.scheduled[kReminderIdBase]!.fireAt,
        DateTime.utc(2026, 10, 16, 11),
      );
      expect(previewText(tester), startsWith('Next daily reminder'));
      expect(previewText(tester), contains('8:00 PM on this device'));

      await tester.tap(byKey('reminders-time-j1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '11');
      await tester.enterText(find.byType(TextField).last, '30');
      final sync = Completer<void>();
      h.journeys.updateDelay = sync.future;
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // The chosen daily time (23:30) is now later than the 23:00 evening alert.
      expect(previewText(tester), startsWith('Next evening photo reminder'));
      expect(
        h.gateway.scheduled[kReminderIdBase]!.fireAt,
        DateTime.utc(2026, 10, 16, 14),
      );
      expect(
        h.gateway.scheduled[kReminderIdBase + 1]!.fireAt,
        DateTime.utc(2026, 10, 16, 14, 30),
      );
      expect(
        previewText(tester),
        contains('11:00 PM on this device · 9:00 PM journey time'),
      );
      expect(h.journeys.updates.single.$2.reminderTime, '23:30');
      sync.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('time picker opens from the time button', (tester) async {
    final h = await reminderHarness(
      gateway: FakeNotificationGateway(granted: true),
      prefs: {
        'reminders.j1': const ReminderSetting(
          enabled: true,
          time: kDefaultReminderTime,
        ).encode(),
      },
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h, locale: const Locale('en')));
    await tester.pumpAndSettle();
    await tester.tap(byKey('reminders-time-j1'));
    await tester.pumpAndSettle();
    expect(find.text('Check-in reminder time'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      ReminderSetting.decode(h.prefs.getString('reminders.j1')).time,
      kDefaultReminderTime,
    );
  });

  testWidgets('streak alert switch persists', (tester) async {
    final h = await reminderHarness(
      gateway: FakeNotificationGateway(granted: true),
    );
    addTearDown(h.container.dispose);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    await tester.ensureVisible(byKey('reminders-streak-alert'));
    await tester.tap(byKey('reminders-streak-alert'));
    await tester.pumpAndSettle();
    expect(h.prefs.getBool(ReminderPrefs.streakAlerts), isFalse);
  });

  testWidgets('no journeys -> empty state', (tester) async {
    final empty = await reminderHarness(journeys: []);
    addTearDown(empty.container.dispose);
    await tester.pumpWidget(remindersApp(empty));
    await tester.pumpAndSettle();
    expect(byKey('reminders-empty'), findsOneWidget);
  });

  testWidgets('load failure -> error state', (tester) async {
    final failing = await reminderHarness(failJourneys: true);
    addTearDown(failing.container.dispose);
    await tester.pumpWidget(remindersApp(failing, locale: const Locale('en')));
    await tester.pumpAndSettle();
    expect(byKey('reminders-error'), findsOneWidget);
  });

  testWidgets('no overflow at 2x text scale', (tester) async {
    final h = await reminderHarness(
      prefs: {
        'reminders.j1': const ReminderSetting(
          enabled: true,
          time: kDefaultReminderTime,
        ).encode(),
        ReminderPrefs.permissionAsked: true,
      },
    );
    addTearDown(h.container.dispose);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(remindersApp(h));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'F-32: RemindersScreen displays synced journey.reminderTime and syncs owner edits back to journey',
    (tester) async {
      final syncedJourney = reminderJourney(id: 'j1').copyWithReminder('08:15');
      final h = await reminderHarness(
        journeys: [syncedJourney],
        gateway: FakeNotificationGateway(granted: true),
        // No local SharedPreferences entry for j1.
        prefs: {ReminderPrefs.permissionAsked: true},
      );
      addTearDown(h.container.dispose);

      await tester.pumpWidget(remindersApp(h));
      await tester.pumpAndSettle();

      // Should show as enabled at 08:15 from journey.reminderTime.
      expect(find.textContaining('08:15'), findsWidgets);
      expect(byKey('reminders-time-j1'), findsOneWidget);

      // Toggling off saves local override AND clears journey.reminderTime.
      await tester.tap(byKey('reminders-toggle-j1'));
      await tester.pumpAndSettle();

      expect(
        ReminderSetting.decode(h.prefs.getString('reminders.j1')).enabled,
        isFalse,
      );
      expect(h.journeys.updates, hasLength(1));
      expect(h.journeys.updates.single.$1, 'j1');
      expect(h.journeys.updates.single.$2.clear, contains('reminder_time'));
    },
  );
}

extension on Journey {
  Journey copyWithReminder(String? reminderTime) => Journey(
    id: id,
    ownerId: ownerId,
    kind: kind,
    templateId: templateId,
    title: title,
    emoji: emoji,
    startDate: startDate,
    durationDays: durationDays,
    timezone: timezone,
    visibility: visibility,
    status: status,
    reminderTime: reminderTime,
  );
}
