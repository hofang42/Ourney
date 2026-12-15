// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'reminders_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class RemindersL10nEn extends RemindersL10n {
  RemindersL10nEn([String locale = 'en']) : super(locale);

  @override
  String get reminders_title => 'reminders.';

  @override
  String get reminders_intro =>
      'Choose a daily reminder time for each journey.';

  @override
  String get reminders_journeysHeader => 'Journeys';

  @override
  String reminders_toggleLabel(String journey) {
    return 'Daily reminder for $journey';
  }

  @override
  String reminders_timeOn(String time) {
    return 'Daily at $time on this device';
  }

  @override
  String get reminders_timeOff => 'Daily reminder off';

  @override
  String reminders_changeTime(String time) {
    return 'Change reminder time ($time)';
  }

  @override
  String get reminders_pickTimeHelp => 'Check-in reminder time';

  @override
  String reminders_previewDevice(String date, String time) {
    return 'Next daily reminder ($date): $time on this device';
  }

  @override
  String reminders_previewEveningDevice(String date, String time) {
    return 'Next evening photo reminder ($date): $time on this device';
  }

  @override
  String get reminders_previewEveningNone =>
      'No evening photo reminder scheduled for this journey.';

  @override
  String reminders_previewJourney(String device, String time) {
    return '$device · $time journey time';
  }

  @override
  String get reminders_previewCheckedIn =>
      'You\'ve checked in for today in this journey.';

  @override
  String get reminders_previewNone => 'No upcoming reminder scheduled.';

  @override
  String get reminders_previewNeedsPermission =>
      'Turn on notifications to receive reminders on this device.';

  @override
  String get reminders_previewUnavailable => 'Next reminder time unavailable.';

  @override
  String get reminders_streakAlertTitle => 'Evening photo reminder';

  @override
  String get reminders_eveningPermissionBody =>
      'Turn on notifications for a reminder at 9 PM journey time if you took a photo yesterday and haven’t taken one today.';

  @override
  String get reminders_streakAlertSubtitle =>
      'Reminds you at 9 PM journey time if you took a photo yesterday and haven’t taken one today. This also works when daily reminders are off.';

  @override
  String get reminders_emptyTitle => 'No journeys yet';

  @override
  String get reminders_emptyCreate => 'Create a journey';

  @override
  String get reminders_emptyMessage =>
      'Once you have a journey, set its reminder here.';

  @override
  String get reminders_unavailableJourney =>
      'The journey for this reminder is no longer available.';

  @override
  String get reminders_loadError =>
      'Couldn\'t load your journeys. Please try again later.';

  @override
  String get reminders_retry => 'Try again';

  @override
  String get reminders_deniedTitle => 'Notifications are off';

  @override
  String get reminders_deniedMessage =>
      'Your reminder times are saved, but notifications for Ourney need to be on in Settings for them to show up.';

  @override
  String get reminders_enableNotifications => 'Turn on notifications';

  @override
  String get reminders_openSettings => 'Open Settings';

  @override
  String get reminders_permissionTitle => 'Turn on notifications?';

  @override
  String get reminders_permissionMessage =>
      'Ourney can send reminders at the time you choose on this device and evening photo reminders in journey time. No ads.';

  @override
  String get reminders_permissionContinue => 'Continue';

  @override
  String get reminders_permissionNotNow => 'Not now';

  @override
  String get reminders_notifTitle => 'Time to check in';

  @override
  String reminders_notifBody(String journey) {
    return '$journey: snap today\'s photo.';
  }

  @override
  String get reminders_alertTitle => 'What photo do you want to save today?';

  @override
  String reminders_alertBody(String journey) {
    return '$journey: one photo today is plenty.';
  }

  @override
  String reminders_alertBodyAt(String journey, String time) {
    return '$journey: one photo today is plenty (new journey day starts at $time).';
  }

  @override
  String get reminders_channelName => 'Check-in reminders';

  @override
  String get reminders_channelDescription =>
      'Daily check-in reminders and gentle evening reminders.';
}
