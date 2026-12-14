import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../shared/time_zones.dart';
import '../../../ui/ui.dart';
import '../../journeys/l10n/generated/journeys_localizations.dart';
import '../data/notification_gateway.dart';
import '../data/reminder_permission.dart';
import '../data/reminder_scheduler.dart';
import '../data/reminder_settings.dart';
import '../domain/reminder_plan.dart';
import '../l10n/generated/reminders_localizations.dart';

export '../data/reminder_settings.dart' show reminderJourneysProvider;

/// `/reminders`: per-journey daily reminder (on/off + time) and the 21:00
/// streak alert switch (FR-G1, FR-G2). The notification permission is asked
/// here, when the user turns on the first reminder (FR-A3).
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  late final AppLifecycleListener _lifecycle;
  Future<bool>? _permissionFlow;

  @override
  void initState() {
    super.initState();
    // Coming back from system settings: re-check the permission.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(reminderPermissionProvider);
        unawaited(_reschedule());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _reschedule() =>
      ref.read(reminderSchedulerProvider).reschedule();

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.capture);
    }
  }

  /// In-context permission flow. Returns false when the user backs out of
  /// the rationale dialog (the switch then stays off).
  Future<bool> _ensurePermissionAsked() =>
      _permissionFlow ??= _askPermission().whenComplete(() {
        _permissionFlow = null;
      });

  Future<bool> _askPermission() async {
    final permission = await ref.read(reminderPermissionProvider.future);
    if (permission != NotificationPermission.notDetermined) return true;
    if (!mounted) return false;
    final l10n = RemindersL10n.of(context);
    final proceed = await showUiPermissionSheet(
      context: context,
      sheetKey: const ValueKey('reminders-permission-dialog'),
      primaryKey: const ValueKey('reminders-permission-continue'),
      secondaryKey: const ValueKey('reminders-permission-later'),
      glyph: const OurneyIcon(name: 'bell', flat: true),
      title: l10n.reminders_permissionTitle,
      body: l10n.reminders_permissionMessage,
      primaryLabel: l10n.reminders_permissionContinue,
      secondaryLabel: l10n.reminders_permissionNotNow,
    );
    if (!proceed || !mounted) return false;
    final result = await requestReminderPermission(ref);
    if (result == NotificationPermission.notDetermined && mounted) {
      showUiToast(context, AppLocalizations.of(context).common_errorGeneric);
    }
    return true;
  }

  Future<void> _enableNotifications() async {
    final scheduler = ref.read(reminderSchedulerProvider);
    if (await _ensurePermissionAsked()) await scheduler.reschedule();
  }

  Future<void> _toggle(Journey journey, {required bool on}) async {
    final controller = ref.read(reminderSettingsProvider.notifier);
    final current = controller.ofJourney(journey);
    if (on && !await _ensurePermissionAsked()) return;
    if (mounted) await _saveSetting(journey, current.copyWith(enabled: on));
  }

  Future<void> _pickTime(Journey journey) async {
    final l10n = RemindersL10n.of(context);
    final controller = ref.read(reminderSettingsProvider.notifier);
    final current = controller.ofJourney(journey);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: current.time.hour,
        minute: current.time.minute,
      ),
      helpText: l10n.reminders_pickTimeHelp,
    );
    if (picked == null || !mounted) return;
    await _saveSetting(
      journey,
      current.copyWith(time: ReminderTime(picked.hour, picked.minute)),
    );
  }

  Future<void> _saveSetting(Journey journey, ReminderSetting setting) async {
    final scheduler = ref.read(reminderSchedulerProvider);
    await ref.read(reminderSettingsProvider.notifier).save(journey.id, setting);
    // The device uses the saved local override even while owner metadata syncs.
    await Future.wait([
      scheduler.reschedule(),
      _syncToJourney(journey, setting),
    ]);
  }

  Future<void> _syncToJourney(Journey journey, ReminderSetting next) async {
    try {
      final me = ref.read(currentUserIdProvider);
      if (me != null && journey.ownerId != me) return;
      final repo = ref.read(journeyRepositoryProvider);
      if (next.enabled) {
        final hhmm =
            '${next.time.hour.toString().padLeft(2, '0')}:'
            '${next.time.minute.toString().padLeft(2, '0')}';
        if (journey.reminderTime != hhmm) {
          await repo.update(journey.id, JourneyUpdate(reminderTime: hhmm));
        }
      } else if (journey.reminderTime != null) {
        await repo.update(
          journey.id,
          const JourneyUpdate(clear: {'reminder_time'}),
        );
      }
    } on Object {
      // Best-effort sync to journey metadata; local reminder setting is saved.
    }
  }

  Future<void> _setStreakAlerts(bool enabled) async {
    if (enabled && !await _ensurePermissionAsked()) return;
    if (!mounted) return;
    final scheduler = ref.read(reminderSchedulerProvider);
    await ref.read(streakAlertsEnabledProvider.notifier).set(enabled: enabled);
    await scheduler.reschedule();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = RemindersL10n.of(context);
    final journeys = ref.watch(reminderJourneysProvider);
    final settings = ref.watch(reminderSettingsProvider);
    final streakAlerts = ref.watch(streakAlertsEnabledProvider);
    final permission = ref.watch(reminderPermissionProvider).value;
    final anyJourneyOn =
        journeys.asData?.value.any(
          (j) =>
              !j.whenProgress &&
              effectiveReminderSettingFor(j, settings).enabled,
        ) ??
        settings.values.any((s) => s.enabled);
    final anyOn =
        anyJourneyOn ||
        (streakAlerts &&
            (journeys.value?.any((j) => !j.whenProgress) ?? false));
    final ui = context.ui;

    return KeyedSubtree(
      key: const ValueKey('reminders-screen'),
      child: UiScaffold(
        scroll: false,
        padTop: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiBackHeader(
              onBack: _close,
              backLabel: MaterialLocalizations.of(context).backButtonTooltip,
              title: l10n.reminders_title,
            ),
            Expanded(
              child: journeys.when(
                loading: () => Center(
                  child: UiSpinner(
                    semanticsLabel: AppLocalizations.of(context).common_loading,
                  ),
                ),
                error: (_, _) => UiEmptyState(
                  key: const ValueKey('reminders-error'),
                  glyph: const OurneyIcon(name: 'cloud-off', flat: true),
                  title: l10n.reminders_loadError,
                  actionLabel: l10n.reminders_retry,
                  onAction: () => ref.invalidate(reminderJourneysProvider),
                ),
                data: (list) => list.isEmpty
                    ? UiEmptyState(
                        key: const ValueKey('reminders-empty'),
                        glyph: const OurneyIcon(name: 'bell', flat: true),
                        title: l10n.reminders_emptyTitle,
                        body: l10n.reminders_emptyMessage,
                        actionLabel: l10n.reminders_emptyCreate,
                        actionKey: const ValueKey('reminders-empty-create'),
                        primaryAction: true,
                        onAction: () => context.push(AppRoutes.journeyNew),
                      )
                    : ListView(
                        padding: const EdgeInsets.only(top: UiSpace.sm),
                        children: [
                          Text(
                            l10n.reminders_intro,
                            style: UiText.muted(color: ui.inkMuted),
                          ),
                          if (anyOn &&
                              permission ==
                                  NotificationPermission.notDetermined) ...[
                            const SizedBox(height: UiSpace.md),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: UiButton.secondary(
                                key: const ValueKey(
                                  'reminders-enable-notifications',
                                ),
                                label: l10n.reminders_enableNotifications,
                                glyph: const OurneyIcon(
                                  name: 'bell',
                                  flat: true,
                                ),
                                expand: false,
                                onPressed: _enableNotifications,
                              ),
                            ),
                          ],
                          if (permission == NotificationPermission.denied &&
                              anyOn) ...[
                            const SizedBox(height: UiSpace.lg),
                            _DeniedBanner(
                              onOpenSettings: () async {
                                try {
                                  await ref
                                      .read(notificationGatewayProvider)
                                      .openSettings();
                                } on Object {
                                  if (context.mounted) {
                                    showUiToast(
                                      context,
                                      AppLocalizations.of(context)
                                          .common_errorGeneric,
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                          const SizedBox(height: UiSpace.xl),
                          UiListHeading(title: l10n.reminders_journeysHeader),
                          const SizedBox(height: UiSpace.xs),
                          UiCard(
                            radius: UiRadius.card,
                            shadowOffset: UiShadow.small,
                            padding: const EdgeInsets.symmetric(
                              horizontal: UiSpace.md,
                            ),
                            child: Column(
                              children: [
                                for (final j in list)
                                  if (j.whenProgress)
                                    UiRow(
                                      title: j.title,
                                      subtitle: Text(
                                        JourneysL10n.of(context)
                                            .journeys_whenProgress,
                                      ),
                                      showChevron: false,
                                    )
                                  else
                                    _JourneyReminderTile(
                                      journey: j,
                                      setting: effectiveReminderSettingFor(
                                        j,
                                        settings,
                                      ),
                                      streakAlerts: streakAlerts,
                                      permission: permission,
                                      onToggle: (on) => _toggle(j, on: on),
                                      onPickTime: () => _pickTime(j),
                                    ),
                                if (list.any((j) => !j.whenProgress))
                                  UiSwitchRow(
                                    key: const ValueKey(
                                      'reminders-streak-alert',
                                    ),
                                    label: l10n.reminders_streakAlertTitle,
                                    subtitle:
                                        l10n.reminders_streakAlertSubtitle,
                                    value: streakAlerts,
                                    divider: false,
                                    onChanged: _setStreakAlerts,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String formatReminderTime(BuildContext context, ReminderTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: time.hour, minute: time.minute),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

class _JourneyReminderTile extends StatelessWidget {
  const _JourneyReminderTile({
    required this.journey,
    required this.setting,
    required this.streakAlerts,
    required this.permission,
    required this.onToggle,
    required this.onPickTime,
  });

  final Journey journey;
  final ReminderSetting setting;
  final bool streakAlerts;
  final NotificationPermission? permission;
  final ValueChanged<bool> onToggle;
  final VoidCallback onPickTime;

  @override
  Widget build(BuildContext context) {
    final l10n = RemindersL10n.of(context);
    final ui = context.ui;
    final time = formatReminderTime(context, setting.time);
    return Container(
      key: ValueKey('reminders-journey-${journey.id}'),
      padding: const EdgeInsets.symmetric(vertical: UiSpace.md),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: uiJourneyGlyph(
                  journey.emoji,
                  journey.templateId,
                  size: 26,
                  color: ui.ink,
                ),
              ),
              const SizedBox(width: UiSpace.md),
              Expanded(
                child: UiSwitchRow(
                  key: ValueKey('reminders-toggle-${journey.id}'),
                  label: journey.title,
                  semanticsLabel: l10n.reminders_toggleLabel(journey.title),
                  subtitle: setting.enabled
                      ? l10n.reminders_timeOn(time)
                      : l10n.reminders_timeOff,
                  value: setting.enabled,
                  divider: false,
                  onChanged: onToggle,
                ),
              ),
            ],
          ),
          if (setting.enabled) ...[
            const SizedBox(height: UiSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: UiButton.secondary(
                key: ValueKey('reminders-time-${journey.id}'),
                label: l10n.reminders_changeTime(time),
                glyph: const OurneyIcon(name: 'clock', flat: true),
                compact: true,
                expand: false,
                onPressed: onPickTime,
              ),
            ),
          ],
          if ((setting.enabled || streakAlerts) &&
              permission != NotificationPermission.notDetermined)
            _NextReminderPreview(
              journey: journey,
              permission: permission,
              dailyEnabled: setting.enabled,
            ),
        ],
      ),
    );
  }
}

class _NextReminderPreview extends ConsumerWidget {
  const _NextReminderPreview({
    required this.journey,
    required this.permission,
    required this.dailyEnabled,
  });

  final bool dailyEnabled;

  final Journey journey;
  final NotificationPermission? permission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (permission == null) return const SizedBox.shrink();
    final l10n = RemindersL10n.of(context);
    final String message;
    if (permission != NotificationPermission.granted) {
      message = l10n.reminders_previewNeedsPermission;
    } else {
      final preview = ref.watch(nextReminderPreviewProvider(journey.id));
      final time = switch (preview) {
        null => l10n.reminders_previewUnavailable,
        (next: final next?, :final deviceTimezone, checkedInToday: _) =>
          _formatNext(context, next, deviceTimezone),
        _ =>
          dailyEnabled
              ? l10n.reminders_previewNone
              : l10n.reminders_previewEveningNone,
      };
      message = preview?.checkedInToday == true
          ? '${l10n.reminders_previewCheckedIn}\n$time'
          : time;
    }
    return Padding(
      padding: const EdgeInsets.only(top: UiSpace.sm),
      child: Semantics(
        container: true,
        child: Text(
          message,
          semanticsLabel: '${journey.title}\n$message',
          key: ValueKey('reminders-preview-${journey.id}'),
          style: UiText.muted(color: context.ui.inkMuted),
        ),
      ),
    );
  }

  String _formatNext(
    BuildContext context,
    PlannedNotification next,
    String deviceZone,
  ) {
    final l10n = RemindersL10n.of(context);
    final material = MaterialLocalizations.of(context);
    final device = tz.TZDateTime.from(next.fireAt, resolveTimeZone(deviceZone));
    final journey = tz.TZDateTime.from(
      next.fireAt,
      resolveTimeZone(next.journeyTimezone),
    );
    String time(DateTime local) =>
        formatReminderTime(context, ReminderTime(local.hour, local.minute));
    final formatDevice = switch (next.kind) {
      PlannedKind.reminder => l10n.reminders_previewDevice,
      PlannedKind.streakAlert => l10n.reminders_previewEveningDevice,
    };
    final onDevice = formatDevice(
      material.formatMediumDate(device),
      time(device),
    );
    if (device.timeZoneOffset == journey.timeZoneOffset) return onDevice;
    final journeyTime = DateUtils.isSameDay(device, journey)
        ? time(journey)
        : '${time(journey)} (${material.formatMediumDate(journey)})';
    return l10n.reminders_previewJourney(onDevice, journeyTime);
  }
}

class _DeniedBanner extends StatelessWidget {
  const _DeniedBanner({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = RemindersL10n.of(context);
    final ui = context.ui;
    return UiCard(
      key: const ValueKey('reminders-denied'),
      radius: UiRadius.card,
      color: ui.fill,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OurneyIcon(name: 'bell-off', flat: true, color: ui.danger),
              const SizedBox(width: UiSpace.sm),
              Expanded(
                child: Text(
                  l10n.reminders_deniedTitle,
                  style: UiText.body(color: ui.ink, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: UiSpace.sm),
          Text(
            l10n.reminders_deniedMessage,
            style: UiText.muted(color: ui.inkMuted),
          ),
          const SizedBox(height: UiSpace.md),
          UiButton.secondary(
            key: const ValueKey('reminders-open-settings'),
            label: l10n.reminders_openSettings,
            glyph: const OurneyIcon(name: 'settings', flat: true),
            onPressed: onOpenSettings,
          ),
        ],
      ),
    );
  }
}
