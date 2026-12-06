import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import 'notification_gateway.dart';
import 'reminder_settings.dart';

/// Current notification permission. `notDetermined` until the prompt has
/// been shown once from the reminders screen (we never ask at app start,
/// FR-A3). Invalidate it after returning from system settings.
final reminderPermissionProvider =
    FutureProvider.autoDispose<NotificationPermission>((ref) async {
      final gateway = ref.watch(notificationGatewayProvider);
      try {
        if (await gateway.isPermissionGranted()) {
          return NotificationPermission.granted;
        }
      } on Object {
        // Plugin unavailable (e.g. unsupported platform): treat as not granted.
      }
      final asked =
          ref
              .watch(sharedPreferencesProvider)
              .getBool(ReminderPrefs.permissionAsked) ??
          false;
      return asked
          ? NotificationPermission.denied
          : NotificationPermission.notDetermined;
    }, retry: (_, _) => null);

/// Distinguishes a refusal from a failed request that can still be retried.
Future<NotificationPermission> requestReminderPermission(WidgetRef ref) async {
  final gateway = ref.read(notificationGatewayProvider);
  final prefs = ref.read(sharedPreferencesProvider);
  try {
    final granted = await gateway.requestPermission();
    await prefs.setBool(ReminderPrefs.permissionAsked, true);
    return granted
        ? NotificationPermission.granted
        : NotificationPermission.denied;
  } on Object {
    return NotificationPermission.notDetermined;
  } finally {
    // The OS dialog can outlive the calling screen.
    if (ref.context.mounted) ref.invalidate(reminderPermissionProvider);
  }
}
