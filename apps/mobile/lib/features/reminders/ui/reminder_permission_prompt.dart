import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../onboarding/permission_sheets.dart' show showNotificationSheet;
import '../data/notification_gateway.dart';
import '../data/reminder_permission.dart';
import '../data/reminder_scheduler.dart';
import '../data/reminder_settings.dart';
import '../domain/reminder_plan.dart';
import '../l10n/generated/reminders_localizations.dart';

/// In-context notification offer (V2 `PermissionSheet kind="notification"`,
/// prototype `create.tsx` reminder toggle and the first check-in).
///
/// Reminders are switched on outside the reminders screen (the quiz's
/// reminder time is saved when a journey is created; the 21:00 streak alert
/// is on by default), but the OS permission used to be asked only from
/// `/reminders`. Without it the scheduler plans nothing, so no reminder was
/// ever delivered. Call this right after such a moment:
///
/// * does nothing when notifications are already allowed, the OS prompt was
///   already shown once, the sheet was already offered, or the plugin is not
///   available (tests, unsupported platforms);
/// * otherwise shows the sheet once (FR-A3: the person sees why first) and,
///   on "Allow", the OS prompt, then rebuilds the schedule.
///
/// A null [time] introduces the conditional evening alert in journey time.
/// Returns whether notifications are allowed afterwards. Never throws.
Future<bool> offerReminderPermission(
  BuildContext context,
  WidgetRef ref, {
  required ReminderTime? time,
}) async {
  final prefs = ref.read(sharedPreferencesProvider);
  final gateway = ref.read(notificationGatewayProvider);
  // Read before any await: the caller may navigate away meanwhile.
  final scheduler = ref.read(reminderSchedulerProvider);
  bool granted;
  try {
    granted = await gateway.isPermissionGranted();
  } on Object {
    return false; // Plugin unavailable: nothing to offer.
  }
  if (granted) return true;
  final alreadyAsked =
      (prefs.getBool(ReminderPrefs.permissionAsked) ?? false) ||
      (prefs.getBool(ReminderPrefs.promptOffered) ?? false);
  if (alreadyAsked || !context.mounted) return false;

  await prefs.setBool(ReminderPrefs.promptOffered, true);
  if (!context.mounted) return false;
  final l10n = RemindersL10n.of(context);
  final allow = await showNotificationSheet(
    context,
    timeLabel: (time ?? kStreakAlertTime).toString(),
    copy: time == null
        ? (
            title: l10n.reminders_streakAlertTitle,
            body: l10n.reminders_eveningPermissionBody,
          )
        : null,
  );
  if (!allow || !context.mounted) return false;
  final permission = await requestReminderPermission(ref);
  // Not awaited: callers wait for the answer (the check-in success screen
  // holds its auto-close on it), not for the schedule to be rebuilt.
  unawaited(scheduler.reschedule());
  return permission == NotificationPermission.granted;
}

/// An eligible check-in can introduce the journey's daily time or the
/// independent evening reminder. Skipping leaves the one-time offer available.
Future<bool> offerCheckInReminderPermission(
  BuildContext context,
  WidgetRef ref,
  Journey journey, {
  required Iterable<CheckIn> checkIns,
  required DateTime now,
  required Membership? membership,
}) async {
  if (journey.status != JourneyStatus.active || journey.whenProgress) {
    return false;
  }
  final time = ref
      .read(reminderSettingsProvider.notifier)
      .ofJourney(journey)
      .activeTime;
  final evening = ref.read(streakAlertsEnabledProvider);
  if (time == null && !evening) return false;
  final prefs = ref.read(sharedPreferencesProvider);
  if ((prefs.getBool(ReminderPrefs.permissionAsked) ?? false) ||
      (prefs.getBool(ReminderPrefs.promptOffered) ?? false)) {
    return false;
  }

  // The device zone only affects a configured daily time.
  final zone = time == null
      ? journey.timezone
      : await ref.read(reminderDeviceTimezoneProvider.future);
  if (!context.mounted) return false;
  final input = JourneyReminderInput.fromJourney(
    journey,
    reminderTime: time,
    checkedInDates: checkIns.map((c) => c.localDate),
    streakDates: checkIns
        .where((c) => countsTowardStreak(journey, c))
        .map((c) => c.localDate),
    joinedLocalDate: membership == null
        ? null
        : localDateIn(journey.timezone, membership.joinedAt),
  );
  final planned = planReminders(
    now: now,
    deviceTimezone: zone,
    journeys: [input],
    streakAlerts: evening,
  );
  if (planned.isEmpty) return false;
  final daily = planned.any((n) => n.kind == PlannedKind.reminder);
  return offerReminderPermission(context, ref, time: daily ? time : null);
}
