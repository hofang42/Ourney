import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart' show routerProvider;
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/onboarding/onboarding_providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import 'app/test_helpers.dart';
import 'features/journeys/journeys_fakes.dart';
import 'features/reminders/reminders_fakes.dart' show FakeNotificationGateway;

Finder keyOf(String key) => find.byKey(ValueKey(key));

Future<void> tapKey(WidgetTester tester, String key) async {
  final target = keyOf(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('deferred 07:00 reminder can be enabled from Settings', (
    tester,
  ) async {
    final gateway = FakeNotificationGateway();
    final h = await pumpJourneys(
      tester,
      location: '/journeys/new',
      extraOverrides: [
        journeySuggestionProvider.overrideWithValue(
          const OnboardingQuiz(
            goal: QuizGoal.workout,
            company: QuizCompany.solo,
            reminder: '07:00',
          ).suggestion,
        ),
        notificationGatewayProvider.overrideWithValue(gateway),
        reminderDeviceTimezoneProvider.overrideWith((ref) async => testTz),
        remindersClockProvider.overrideWithValue(Clock.fixed(testNow)),
      ],
    );
    await tapKey(tester, 'create-choose');
    await tapKey(tester, 'dna-choice-sport-run');
    await tapKey(tester, 'create-next');
    await tapKey(tester, 'dna-choice-measure-km');
    for (var i = 0; i < 4; i++) {
      await tapKey(tester, 'create-next');
    }
    await tester.tap(keyOf('journey-create'));
    // The creation animation repeats until the permission sheet closes.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(h.journeys.created.single.reminderTime, '07:00');
    await tester.tap(keyOf('notification-later'));
    await tester.pumpAndSettle();
    final prefs = h.container.read(sharedPreferencesProvider);
    expect(prefs.getBool(ReminderPrefs.promptOffered), isTrue);
    expect(prefs.getBool(ReminderPrefs.permissionAsked), isNull);

    await h.go(tester, '/profile/settings');
    await tapKey(tester, 'settings-reminders');
    expect(h.location, '/reminders');
    const enable = 'reminders-enable-notifications';

    expect(
      tester.widget<UiSwitchRow>(keyOf('reminders-toggle-new-1')).value,
      isTrue,
    );
    expect(find.bySemanticsLabel('Bật thông báo'), findsOneWidget);
    await tapKey(tester, enable);
    await tapKey(tester, 'reminders-permission-later');
    expect(gateway.requests, 0);
    expect(gateway.scheduled, isEmpty);
    await tapKey(tester, enable);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(gateway.requests, 0);
    await tapKey(tester, enable);
    await tapKey(tester, 'reminders-permission-continue');
    expect(gateway.requests, 1);
    expect(keyOf(enable), findsNothing);
    expect(gateway.scheduled.values.first.fireAt, DateTime.utc(2026, 10, 17));
    expect(
      h.container.read(reminderSettingsProvider)['new-1']?.time.toString(),
      '07:00',
    );
  });

  for (final time in <String?>[null, '12:00']) {
    testWidgets(
      'English solo suggestion survives reopening Create and restarting (time=$time)',
      (tester) async {
        final gateway = FakeNotificationGateway(granted: true);
        final repo = FakeJourneyRepository();
        final overrides = [
          journeyRepositoryProvider.overrideWithValue(repo),
          checkInRepositoryProvider.overrideWithValue(FakeCheckInRepository()),
          journeysClockProvider.overrideWithValue(Clock.fixed(testNow)),
          deviceTimezoneProvider.overrideWith((ref) => testTz),
          remindersClockProvider.overrideWithValue(Clock.fixed(testNow)),
          notificationGatewayProvider.overrideWithValue(gateway),
          reminderDeviceTimezoneProvider.overrideWith((ref) async => testTz),
        ];
        var c = await pumpOurneyApp(
          tester,
          onboarded: false,
          overrides: overrides,
        );
        await tapKey(tester, 'onboarding-goal-english');
        await tapKey(tester, 'onboarding-quiz-next');
        await tapKey(tester, 'onboarding-who-solo');
        await tapKey(tester, 'onboarding-quiz-next');
        if (time == null) {
          await tester.tap(find.text('Chưa đặt giờ nhắc'));
          await tester.pumpAndSettle();
        } else {
          await tapKey(tester, 'onboarding-reminder-$time');
          await tapKey(tester, 'onboarding-quiz-next');
        }
        Future<void> openCreate() async {
          c.read(routerProvider).go('/journeys/new');
          await tester.pumpAndSettle();
          expect(
            tester.widget<UiButton>(keyOf('create-choose')).label,
            'Chọn Học',
          );
          expect(
            c.read(onboardingQuizProvider),
            OnboardingQuiz(
              goal: QuizGoal.english,
              company: QuizCompany.solo,
              reminder: time,
            ),
          );
        }

        await openCreate();
        c.read(routerProvider).go('/journeys');
        await tester.pumpAndSettle();
        await openCreate();
        final prefs = c.read(sharedPreferencesProvider);
        final snapshot = {for (final k in prefs.keys) k: prefs.get(k)!};
        await tester.pumpWidget(const SizedBox.shrink());
        c = await pumpOurneyApp(
          tester,
          onboarded: false,
          initialPrefs: snapshot,
          overrides: overrides,
        );
        expect(c.read(onboardingCompleteProvider), isTrue);
        await openCreate();
        await tapKey(tester, 'create-choose');
        await tapKey(tester, 'dna-choice-goal-ielts');
        await tapKey(tester, 'create-next');
        await tapKey(tester, 'dna-choice-minutes-15');
        await tapKey(tester, 'create-next');
        await tester.enterText(keyOf('dna-trophy'), 'IELTS');
        for (var i = 0; i < 4; i++) {
          await tapKey(tester, 'create-next');
        }
        await tapKey(tester, 'journey-create');
        final draft = repo.created.single;
        expect(draft.templateId, TemplateId.englishDaily);
        expect(draft.kind, JourneyKind.solo);
        expect(draft.reminderTime, time);
        final setting = c.read(reminderSettingsProvider)['new-1'];
        expect(setting?.activeTime?.toString(), time);
        if (time == null) {
          expect(gateway.scheduled, isEmpty);
        } else {
          expect(
            gateway.scheduled.values.map((r) => r.payload),
            contains('new-1'),
          );
        }
      },
    );
  }
}
