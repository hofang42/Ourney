import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show kDebugMode, setEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/overlays/reminder_banner.dart';
import '../../../app/providers.dart';
import '../../../app/redirect.dart' show AuthStatus;
import '../../../personas/persona_contract.dart' show personaSkinOf;
import '../../../shared/time_zones.dart';
import '../../../ui/ui.dart' show uiSkinIdFor;
import '../../update/data/update_providers.dart';
import '../domain/reminder_plan.dart';
import '../l10n/generated/reminders_localizations.dart';
import 'notification_gateway.dart';
import 'reminder_settings.dart';

/// Notification ids owned by the reminders feature:
/// `[kReminderIdBase, kReminderIdBase + kMaxPendingNotifications)`. Other
/// features must not use this range; anything else pending is left alone.
const int kReminderIdBase = 41000;

bool _isReminderId(int id) =>
    id >= kReminderIdBase && id < kReminderIdBase + kMaxPendingNotifications;

const Duration _readTimeout = Duration(seconds: 5);

/// Wall clock used for planning. Override in tests.
final remindersClockProvider = Provider<Clock>((ref) => const Clock());

/// Device IANA zone (the user's wall clock for reminder times). Override in
/// tests: it uses a platform channel.
final reminderDeviceTimezoneProvider = FutureProvider<String>((ref) async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    // e.g. Asia/Saigon -> Asia/Ho_Chi_Minh; unknown -> logged guess.
    if (info.identifier.isNotEmpty) {
      return resolveTimeZone(info.identifier).name;
    }
  } on Object {
    // Unsupported platform or channel missing: fall through.
  }
  return guessTimeZoneForOffset(DateTime.now().timeZoneOffset).name;
}, retry: (_, _) => null);

/// Builds the plan from the repositories and settings, then replaces the
/// pending reminder notifications with it (FR-G1, FR-G2).
///
/// Call [reschedule] on app start/resume and after every check-in, journey
/// change or settings change. A data read failure keeps the last confirmed
/// schedule. During native replacement, requests can already have changed
/// even if the gateway later reports an error.
class ReminderScheduler {
  ReminderScheduler(this._ref);

  final Ref _ref;
  Future<void> _last = Future.value();

  // All containers write the same OS notification IDs. A replacement can
  // read its data immediately, but must apply after any native write that
  // the previous container already dispatched.
  static Future<void>? _pendingApply;

  // Publish the same schedule to the foreground banner and settings preview
  // only after the gateway has finished replacing its pending requests.
  final _lastSchedule = ValueNotifier<_ReminderSchedule?>(null);

  NotificationGateway get _gateway => _ref.read(notificationGatewayProvider);
  bool get _stopped => !_ref.mounted || _ref.read(appUpdateWorkPausedProvider);

  Future<void> reschedule() {
    final next = _last.then((_) => _reschedule());
    _last = next.catchError((Object _) {});
    return _last;
  }

  Future<void> _reschedule() async {
    try {
      if (_stopped) return;
      final gateway = _gateway;
      await gateway.initialize();
      if (_stopped) return;
      final deviceTz = await _ref.read(reminderDeviceTimezoneProvider.future);
      if (_stopped) return;
      final granted = await gateway.isPermissionGranted();
      if (_stopped) return;
      final schedule = granted
          ? await _buildSchedule(deviceTz)
          : _ReminderSchedule(deviceTz);
      if (schedule == null || _stopped) return;
      await _applyInOrder(gateway, schedule);
    } on Object catch (e, st) {
      if (!_ref.mounted) return;
      debugPrint('reminders: reschedule skipped: $e');
      if (kDebugMode && e is! UnimplementedError) {
        debugPrintStack(stackTrace: st);
      }
    }
  }

  Future<_ReminderSchedule?> _buildSchedule(String deviceTimezone) async {
    // Signed out: nothing of the previous account may still fire (its cache
    // is being wiped).
    if (_ref.read(authStatusProvider) == AuthStatus.signedOut) {
      return _ReminderSchedule(deviceTimezone);
    }
    ensureTimeZonesLoaded();
    final settings = _ref.read(reminderSettingsProvider);
    final streakAlerts = _ref.read(streakAlertsEnabledProvider);
    final journeys = await _ref
        .read(journeyRepositoryProvider)
        .watchActive()
        .first
        .timeout(_readTimeout);
    if (_stopped) return null;
    final inputs = <JourneyReminderInput>[];
    for (final j in journeys) {
      if (j.status != JourneyStatus.active || j.whenProgress) continue;
      final time = effectiveReminderSettingFor(j, settings).activeTime;
      if (time == null && !streakAlerts) continue;
      final input = await _inputFor(j, time);
      if (input == null || _stopped) return null;
      inputs.add(input);
    }
    final now = _ref.read(remindersClockProvider).now();
    final checkedInUntil = <String, DateTime>{};
    for (final j in inputs) {
      final today = localDateIn(j.timezone, now);
      if (j.checkedInDates.contains(today)) {
        checkedInUntil[j.journeyId] = streakDeadlineUtc(
          journeyTimezone: j.timezone,
          journeyDate: today,
        );
      }
    }
    return _ReminderSchedule(
      deviceTimezone,
      checkedInUntil: checkedInUntil,
      notifications: planReminders(
        now: now,
        deviceTimezone: deviceTimezone,
        journeys: inputs,
        streakAlerts: streakAlerts,
      ),
    );
  }

  Future<JourneyReminderInput?> _inputFor(Journey j, ReminderTime? time) async {
    final uid = _ref.read(currentUserIdProvider);
    Membership? membership;
    try {
      membership = await _ref
          .read(journeyRepositoryProvider)
          .watchMyMembership(j.id)
          .first
          .timeout(_readTimeout);
    } on Object {
      membership = null; // Fall back to the journey start.
    }
    if (_stopped) return null;
    final checkIns = await _ref
        .read(checkInRepositoryProvider)
        .watchForJourney(j.id, userId: uid)
        .first
        .timeout(_readTimeout);
    if (_stopped) return null;
    return JourneyReminderInput.fromJourney(
      j,
      checkedInDates: [
        for (final c in checkIns)
          if (uid == null || c.userId == uid) c.localDate,
      ],
      streakDates: [
        for (final c in checkIns)
          if ((uid == null || c.userId == uid) && countsTowardStreak(j, c))
            c.localDate,
      ],
      joinedLocalDate: membership == null
          ? null
          : localDateIn(j.timezone, membership.joinedAt),
      reminderTime: time,
    );
  }

  Future<void> _applyInOrder(
    NotificationGateway gateway,
    _ReminderSchedule schedule,
  ) async {
    final previous = _pendingApply;
    final done = Completer<void>();
    _pendingApply = done.future;
    try {
      if (previous != null) await previous;
      if (_stopped) return;
      final applied = await _apply(
        gateway,
        schedule.notifications,
        deviceTimezone: schedule.deviceTimezone,
      );
      if (applied && !_stopped) _lastSchedule.value = schedule;
    } finally {
      if (identical(_pendingApply, done.future)) _pendingApply = null;
      done.complete();
    }
  }

  Future<bool> _apply(
    NotificationGateway gateway,
    List<PlannedNotification> planned, {
    required String deviceTimezone,
  }) async {
    final l10n = lookupRemindersL10n(_ref.read(reminderLocaleProvider));
    for (var i = 0; i < planned.length && i < kMaxPendingNotifications; i++) {
      if (_stopped) return false;
      final p = planned[i];
      final isAlert = p.kind == PlannedKind.streakAlert;
      final String body;
      if (isAlert) {
        final deadline = p.deadlineLocalTime(deviceTimezone);
        body = deadline == const ReminderTime(0, 0)
            ? l10n.reminders_alertBody(p.journeyTitle)
            : l10n.reminders_alertBodyAt(p.journeyTitle, deadline.toString());
      } else {
        body = l10n.reminders_notifBody(p.journeyTitle);
      }
      // The receiver may apply a write even when its acknowledgement fails.
      // Publishing resumes only after the entire replacement succeeds.
      _lastSchedule.value = null;
      await gateway.schedule(
        NotificationRequest(
          id: kReminderIdBase + i,
          fireAt: p.fireAt,
          title: isAlert
              ? l10n.reminders_alertTitle
              : l10n.reminders_notifTitle,
          body: body,
          payload: p.journeyId,
        ),
      );
    }
    // Schedule first, then drop only the ids the new plan no longer uses: a
    // failure in between leaves the old reminders (replaced by id) instead
    // of an empty schedule.
    final used = {
      for (var i = 0; i < planned.length && i < kMaxPendingNotifications; i++)
        kReminderIdBase + i,
    };
    if (_stopped) return false;
    final pending = await gateway.pendingIds();
    for (final id in pending.where(_isReminderId)) {
      if (_stopped) return false;
      if (!used.contains(id)) {
        _lastSchedule.value = null;
        await gateway.cancel(id);
      }
    }
    return true;
  }
}

class _ReminderSchedule {
  const _ReminderSchedule(
    this.deviceTimezone, {
    this.notifications = const [],
    this.checkedInUntil = const {},
  });

  final String deviceTimezone;
  final List<PlannedNotification> notifications;
  final Map<String, DateTime> checkedInUntil;
}

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) {
  final scheduler = ReminderScheduler(ref);
  ref.onDispose(scheduler._lastSchedule.dispose);
  return scheduler;
});

typedef ReminderPreview = ({
  PlannedNotification? next,
  String deviceTimezone,
  bool checkedInToday,
});

final nextReminderPreviewProvider = Provider.autoDispose
    .family<ReminderPreview?, String>((ref, journeyId) {
      final applied = ref.watch(reminderSchedulerProvider)._lastSchedule;
      applied.addListener(ref.invalidateSelf);
      ref.onDispose(() => applied.removeListener(ref.invalidateSelf));
      final schedule = applied.value;
      if (schedule == null) return null;

      final now = ref.watch(remindersClockProvider).now();
      final next = schedule.notifications
          .where((n) => n.journeyId == journeyId && n.fireAt.isAfter(now))
          .firstOrNull;
      final midnight = schedule.checkedInUntil[journeyId];
      final checkedIn = midnight != null && midnight.isAfter(now);
      var refreshAt = next?.fireAt;
      if (checkedIn && (refreshAt == null || midnight.isBefore(refreshAt))) {
        refreshAt = midnight;
      }
      if (refreshAt != null) {
        final timer = Timer(refreshAt.difference(now), ref.invalidateSelf);
        ref.onCancel(timer.cancel);
        ref.onResume(ref.invalidateSelf);
        ref.onDispose(timer.cancel);
      }
      return (
        next: next,
        deviceTimezone: schedule.deviceTimezone,
        checkedInToday: checkedIn,
      );
    });

/// Rebuilds the reminder schedule. Call after a check-in is saved (the day
/// is then skipped and the 21:00 alert moves to tomorrow), and whenever
/// journeys change. Never throws.
Future<void> rescheduleReminders(WidgetRef ref) =>
    ref.read(reminderSchedulerProvider).reschedule();

/// Wrap the app (e.g. in `MaterialApp.router(builder: ...)`) to reschedule
/// reminders on start and on every resume, and to route notification taps.
/// [onOpenJourney] receives the journey id of a tapped reminder (also when
/// the tap launched the app).
class ReminderLifecycleHook extends ConsumerStatefulWidget {
  const ReminderLifecycleHook({
    required this.child,
    this.onOpenJourney,
    super.key,
  });

  final Widget child;
  final void Function(String journeyId)? onOpenJourney;

  @override
  ConsumerState<ReminderLifecycleHook> createState() =>
      _ReminderLifecycleHookState();
}

class _ReminderLifecycleHookState extends ConsumerState<ReminderLifecycleHook>
    with WidgetsBindingObserver {
  Timer? _bannerTimer;
  late final ValueNotifier<_ReminderSchedule?> _plannedListenable;
  ({ReminderBannerData banner, LocalDate date, String journeyTimezone})?
  _shownStreak;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _plannedListenable = ref.read(reminderSchedulerProvider)._lastSchedule;
    _plannedListenable.addListener(_onPlanChanged);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final gateway = ref.read(notificationGatewayProvider);
      await gateway.initialize(onTap: _open);
      final launch = await gateway.launchPayload();
      if (launch != null) _open(launch);
    } on Object catch (e) {
      debugPrint('reminders: notifications unavailable: $e');
    }
    if (!mounted) return;
    await ref.read(reminderSchedulerProvider).reschedule();
  }

  void _open(String journeyId) {
    if (mounted) widget.onOpenJourney?.call(journeyId);
  }

  void _onPlanChanged() => _armNextBanner();

  void _armNextBanner([DateTime? afterUtc]) {
    _bannerTimer?.cancel();
    _bannerTimer = null;
    if (!mounted || !_foreground) return;
    final schedule = _plannedListenable.value;
    if (schedule == null || schedule.notifications.isEmpty) return;
    final now = ref.read(remindersClockProvider).now().toUtc();
    final cutoff = afterUtc != null && afterUtc.isAfter(now) ? afterUtc : now;
    PlannedNotification? next;
    for (final p in schedule.notifications) {
      final matches = afterUtc != null
          ? p.fireAt.isAfter(cutoff)
          : !p.fireAt.isBefore(cutoff);
      if (matches) {
        next = p;
        break;
      }
    }
    if (next == null) return;
    final delay = next.fireAt.difference(now);
    final target = next;
    _bannerTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () => unawaited(_showBannerFor(target, schedule)),
    );
  }

  Future<void> _showBannerFor(
    PlannedNotification p,
    _ReminderSchedule schedule,
  ) async {
    // An already fired timer can still be reading the journey or timezone
    // when a replacement starts.
    bool isCurrent() =>
        mounted && _foreground && identical(_plannedListenable.value, schedule);
    if (!isCurrent()) return;
    var skinId = 'quiet';
    var day = 1;
    var name = p.journeyTitle;
    var journeyTimezone = p.journeyTimezone;
    try {
      final activeJourneys = await ref
          .read(journeyRepositoryProvider)
          .watchActive()
          .first
          .timeout(_readTimeout);
      if (!isCurrent()) return;
      final now = ref.read(remindersClockProvider).now();
      Journey? journey;
      for (final j in activeJourneys) {
        if (j.id == p.journeyId) {
          journey = j;
          break;
        }
      }
      if (journey == null ||
          journey.whenProgress ||
          journey.status != JourneyStatus.active ||
          journey.isPastEndOn(localDateIn(journey.timezone, now))) {
        _armNextBanner(p.fireAt);
        return;
      }
      name = journey.title;
      journeyTimezone = journey.timezone;
      skinId = uiSkinIdFor(personaSkinOf(journey));
      final computedDay = journey.startDate.daysUntil(p.journeyDate) + 1;
      if (computedDay > 0) day = computedDay;
    } on Object {
      if (!isCurrent()) return;
    }
    final deadline = await _deadlineFor(journeyTimezone, p.journeyDate);
    if (!isCurrent()) return;
    final banner = ReminderBannerData(
      journeyId: p.journeyId,
      journeyName: name,
      skinId: skinId,
      kind: p.kind == PlannedKind.streakAlert
          ? ReminderBannerKind.streak
          : ReminderBannerKind.daily,
      day: day,
      deadline: deadline ?? '00:00',
    );
    ref.read(reminderBannerProvider.notifier).show(banner);
    _shownStreak = banner.kind == ReminderBannerKind.streak
        ? (
            banner: banner,
            date: p.journeyDate,
            journeyTimezone: journeyTimezone,
          )
        : null;
    _armNextBanner(p.fireAt);
  }

  Future<void> _refreshVisibleDeadline() async {
    final shown = _shownStreak;
    if (shown == null || ref.read(reminderBannerProvider) != shown.banner) {
      return;
    }
    final deadline = await _deadlineFor(shown.journeyTimezone, shown.date);
    final current = shown.banner;
    if (!mounted ||
        !_foreground ||
        deadline == null ||
        deadline == current.deadline ||
        ref.read(reminderBannerProvider) != current) {
      return;
    }
    final updated = ReminderBannerData(
      journeyId: current.journeyId,
      journeyName: current.journeyName,
      skinId: current.skinId,
      kind: current.kind,
      day: current.day,
      deadline: deadline,
    );
    _shownStreak = (
      banner: updated,
      date: shown.date,
      journeyTimezone: shown.journeyTimezone,
    );
    ref.read(reminderBannerProvider.notifier).show(updated);
  }

  Future<String?> _deadlineFor(String journeyTimezone, LocalDate date) async {
    try {
      final deviceTz = await ref.read(reminderDeviceTimezoneProvider.future);
      return streakDeadlineInDeviceZone(
        journeyTimezone: journeyTimezone,
        deviceTimezone: deviceTz,
        journeyDate: date,
      ).toString();
    } on Object {
      return null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _foreground = true;
        ref.invalidate(reminderDeviceTimezoneProvider);
        unawaited(ref.read(reminderSchedulerProvider).reschedule());
        unawaited(_refreshVisibleDeadline());
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _foreground = false;
        _bannerTimer?.cancel();
        _bannerTimer = null;
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _plannedListenable.removeListener(_onPlanChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Synced edits can change a reminder while this device stays open.
    ref.listen(reminderJourneysProvider, (previous, next) {
      final before = previous?.asData?.value;
      final after = next.asData?.value;
      if (before == null || after == null) return;
      final settings = ref.read(reminderSettingsProvider);
      Set<(String, ReminderTime?)> dailyReminders(List<Journey> rows) => {
        for (final j in rows)
          if (!j.whenProgress)
            (j.id, effectiveReminderSettingFor(j, settings).activeTime),
      };
      if (!setEquals(dailyReminders(before), dailyReminders(after))) {
        unawaited(ref.read(reminderSchedulerProvider).reschedule());
      }
    });
    // Pending notification texts are written at schedule time: rewrite them
    // in the language just picked in the app.
    ref.listen(reminderLocaleProvider, (prev, next) {
      if (prev != next) {
        unawaited(ref.read(reminderSchedulerProvider).reschedule());
      }
    });
    return widget.child;
  }
}
