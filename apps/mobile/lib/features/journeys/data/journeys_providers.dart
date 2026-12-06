import 'dart:async';

import 'package:flutter/widgets.dart' show Alignment, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show ProviderBase, ProviderException;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/journey_clock.dart';
import '../../../app/providers.dart';
import '../../../data/group_daily_checkins_provider.dart';
import '../../../data/sync/outbox.dart' show isTransient;

import '../../../shared/time_zones.dart';
import '../../safety/data/safety_providers.dart'
    show blockedUserIdsProvider, hiddenCheckInIdsProvider;
import '../domain/journey_progress.dart';
import '../domain/timeline_window.dart';

export '../../../app/journey_clock.dart';

/// Shared-preferences key the camera reads to preselect a journey (FR-C1).
/// "Check in now" on the journey screen writes it before opening `/capture`.
const String lastJourneyPrefsKey = 'camera.lastJourneyId';

/// Query parameter added to `/capture` by "Check in now" (same value as
/// [lastJourneyPrefsKey]).
const String captureJourneyParam = 'journeyId';

/// Per-journey starting weight (kg) chosen during the weight-loss onboarding
/// wizard. Kept in local preferences so it stays private to this device
/// (`0012_journey_edit.sql`: `journeys.dna` is readable by every member).
const String journeyStartingWeightPrefPrefix = 'journeys.startingWeight.';

String journeyStartingWeightPrefKey(String journeyId) =>
    '$journeyStartingWeightPrefPrefix$journeyId';

/// Per-journey preference for the camera's day-1 ghost alignment guide.
const String journeyGhostGuidePrefPrefix = 'camera.ghostGuide.';

String journeyGhostGuidePrefKey(String journeyId) =>
    '$journeyGhostGuidePrefPrefix$journeyId';

/// Private shelf preference on this device, scoped to its member and journey.
const _shelfCoverPrefix = 'journeys.shelfCover.';
typedef ShelfCoverKey = ({String memberId, String journeyId});
String shelfCoverPrefKey(ShelfCoverKey key) =>
    '$_shelfCoverPrefix${Uri.encodeComponent(key.memberId)}/${Uri.encodeComponent(key.journeyId)}';

typedef ShelfCover = ({String photoId, Alignment alignment});

final shelfCoverProvider = Provider.autoDispose
    .family<ShelfCover?, ShelfCoverKey>((ref, key) {
      final value = ref
          .watch(sharedPreferencesProvider)
          .get(shelfCoverPrefKey(key));
      if (value is String) return (photoId: value, alignment: Alignment.center);
      if (value case [final String id, final String x, final String y]) {
        final dx = double.tryParse(x);
        final dy = double.tryParse(y);
        if (dx != null && dx.isFinite && dy != null && dy.isFinite) {
          return (
            photoId: id,
            alignment: Alignment(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0)),
          );
        }
        return (photoId: id, alignment: Alignment.center);
      }
      return null;
    });

final shelfCoverIdProvider = Provider.autoDispose
    .family<String?, ShelfCoverKey>(
      (ref, key) => ref.watch(shelfCoverProvider(key))?.photoId,
    );

typedef JourneyCoverPhoto = ({CheckIn photo, Alignment alignment});

/// Running journeys use an explicit cover. Finished albums can also use the
/// latest eligible photo when the selection is absent or no longer visible.
final journeyCoverPhotoProvider = Provider.autoDispose
    .family<JourneyCoverPhoto?, ({String journeyId, bool useLatest})>((
      ref,
      request,
    ) {
      final id = request.journeyId;
      final membership = ref.watch(myMembershipProvider(id));
      if (membership.isLoading || membership.hasError) return null;
      final member = membership.value;
      final viewer =
          ref.watch(currentUserIdProvider) ??
          (ref.watch(appConfigProvider).localOnly ? member?.userId : null);
      if (member == null ||
          !member.isActive ||
          member.journeyId != id ||
          member.userId != viewer) {
        return null;
      }

      final saved = member.role == MemberRole.owner
          ? ref.watch(
              shelfCoverProvider((memberId: member.userId, journeyId: id)),
            )
          : null;
      if (saved == null && !request.useLatest) return null;
      final history = ref.watch(myCheckInsProvider(id));
      if (history.isLoading || history.hasError) return null;
      final hidden = ref.watch(hiddenCheckInIdsProvider);
      CheckIn? latest;
      for (final photo in history.requireValue) {
        if (photo.journeyId != id ||
            photo.userId != viewer ||
            photo.moderated ||
            hidden.contains(photo.id) ||
            (photo.photoPath.isEmpty && photo.localPhotoFile == null)) {
          continue;
        }
        if (saved != null && photo.id == saved.photoId) {
          return (photo: photo, alignment: saved.alignment);
        }
        if (request.useLatest &&
            (latest == null || compareCheckIns(latest, photo) < 0)) {
          latest = photo;
        }
      }
      return latest == null
          ? null
          : (photo: latest, alignment: Alignment.center);
    });

const _firstWeekSkipPrefix = 'journeys.firstWeekSkipped.';
String firstWeekSkipKey(String memberId, String journeyId) =>
    '$_firstWeekSkipPrefix${Uri.encodeComponent(memberId)}/${Uri.encodeComponent(journeyId)}';

/// Per-journey local preferences wiped on sign-out / account reset.
bool isPerJourneyAccountPrefKey(String key) =>
    key.startsWith(_firstWeekSkipPrefix) ||
    key.startsWith(_shelfCoverPrefix) ||
    key.startsWith(journeyStartingWeightPrefPrefix) ||
    key.startsWith(journeyGhostGuidePrefPrefix);

/// Repository streams must not retry on their own: the repositories already
/// handle offline/sync, and retry timers would leak into widget tests.
Duration? _noRetry(int _, Object _) => null;

/// IANA name of the device time zone: the default for new journeys.
/// Override in tests (it uses a platform channel).
final deviceTimezoneProvider = FutureProvider<String>((ref) async {
  final id = await ref.watch(_deviceZoneIdProvider.future);
  // Stored on the journey: always canonical (Asia/Saigon ->
  // Asia/Ho_Chi_Minh); an unknown name uses the logged best guess.
  if (id != null) return resolveTimeZone(id).name;
  return guessTimeZoneForOffset(DateTime.now().timeZoneOffset).name;
}, retry: _noRetry);

/// Raw platform zone id, registered for the tz fast path without touching the
/// tz database (null when unsupported).
final _deviceZoneIdProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    if (info.identifier.isNotEmpty) {
      registerDeviceTimeZone(info.identifier);
      return info.identifier;
    }
  } on Object {
    // Unsupported platform or channel missing.
  }
  return null;
}, retry: _noRetry);

/// Registers the device zone and decodes the tz database once the first frame
/// is out, so no later lookup pays for it (watched by the app root; the
/// camera's first frame uses the fast path of `journeyLocalDate`).
final timeZoneWarmupProvider = Provider<void>((ref) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      // Registers the device zone; a hung or failed platform call must not
      // hold the decode back, so it is not awaited.
      unawaited(
        ref
            .read(_deviceZoneIdProvider.future)
            .then((_) {}, onError: (Object _) {}),
      );
      // Let a couple of frames pass before the synchronous decode.
      final binding = WidgetsBinding.instance;
      await binding.endOfFrame;
      await binding.endOfFrame;
      ensureTimeZonesLoaded();
    }());
  });
}, retry: _noRetry);

/// Auto-end bookkeeping: ids with a request in flight (or done) and, after a
/// refusal, the next quarter-hour tick at which the id may be tried again.
class _SettleState {
  final requested = <String>{};
  final retryAt = <String, DateTime>{};
}

final _settleRequestedProvider = Provider<_SettleState>(
  (ref) => _SettleState(),
);

/// Days after the last day during which the server still takes late check-ins
/// (`0006_social.sql`: `local_date >= today - 3`, only while `active`).
const int lateCheckInGraceDays = 3;

/// [j] as it really is at [now]: a fixed-term journey past its end date is
/// shown `ended` at once (display state only, B-B7 / A-B14). The repository
/// closes it (server and other members) only once the late-upload window of
/// [lateCheckInGraceDays] is over and nothing of it is waiting in the outbox:
/// ending earlier would make the server reject the queued uploads.
Journey settleJourney(Ref ref, Journey j, DateTime now) {
  final today = journeyLocalDate(j.timezone, now);
  final settled = j.settledOn(today);
  if (identical(settled, j)) return j;
  if (!j.isPastEndOn(today.addDays(-lateCheckInGraceDays))) return settled;
  final userId = ref.read(currentUserIdProvider);
  if (userId != null && userId != j.ownerId) return settled;
  // The state object is captured now: `ref` may be disposed by the time the
  // request settles (autoDispose list providers).
  final state = ref.read(_settleRequestedProvider);
  final retryAt = state.retryAt[j.id];
  if (retryAt != null && now.isBefore(retryAt)) return settled;
  if (state.requested.add(j.id)) {
    // The repository refuses (`syncPending` / offline) while uploads are
    // pending; the id is released and retried at the next quarter-hour tick,
    // never forcing an outbox flush from here (that would burn the retry
    // budget of failing uploads).
    unawaited(
      ref
          .read(journeyRepositoryProvider)
          .end(j.id, background: true)
          .then(
            (_) {},
            onError: (Object e) {
              // Only transient refusals retry; ended/forbidden/notFound stay
              // requested (the repository will not accept them later).
              final code = rootError(e) is OurneyException
                  ? (rootError(e) as OurneyException).error
                  : OurneyErrorCode.offline;
              if (code == OurneyErrorCode.syncPending || isTransient(code)) {
                state.requested.remove(j.id);
                state.retryAt[j.id] = now.add(untilNextQuarterHour(now));
              }
            },
          ),
    );
  }
  return settled;
}

/// Journeys shown on the Journeys tab (active, ended and archived ones the
/// repository still lists). The database stream is subscribed once; the clock
/// only re-maps its last value.
final journeysListProvider = StreamProvider.autoDispose<List<Journey>>((ref) {
  ref.watch(currentUserIdProvider);
  return mapWithNow(
    ref,
    ref.watch(journeyRepositoryProvider).watchActive(),
    (all, now) => [for (final j in all) settleJourney(ref, j, now)],
  );
}, retry: _noRetry);

/// Journeys the caller archived on this device (Hub shelf "Archived").
final archivedJourneysProvider = StreamProvider.autoDispose<List<Journey>>((
  ref,
) {
  ref.watch(currentUserIdProvider);
  return ref.watch(journeyRepositoryProvider).watchArchived();
}, retry: _noRetry);

/// Suggestions from locally stored trips, including ended and archived trips.
final recentTripPlacesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  ref.watch(currentUserIdProvider);
  final all = await ref.watch(journeyRepositoryProvider).allMine();
  final trips =
      all.where((journey) => journey.templateId == TemplateId.travel).toList()
        ..sort((a, b) {
          final byDate = b.startDate.compareTo(a.startDate);
          return byDate == 0 ? a.id.compareTo(b.id) : byDate;
        });
  return [
    for (final trip in trips)
      if (trip.dna?['place'] case final String place) place,
  ];
}, retry: _noRetry);

/// Ids of the journeys the caller pinned (per-user, also local-only). The
/// list provider already orders pinned journeys first.
final pinnedJourneyIdsProvider = StreamProvider.autoDispose<Set<String>>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(journeyRepositoryProvider).watchPinnedJourneyIds();
}, retry: _noRetry);

final journeyByIdProvider = StreamProvider.autoDispose.family<Journey?, String>(
  (ref, id) => mapWithNow(
    ref,
    ref.watch(journeyRepositoryProvider).watch(id),
    (j, now) => j == null ? null : settleJourney(ref, j, now),
  ),
  retry: _noRetry,
);

final myMembershipProvider = StreamProvider.autoDispose
    .family<Membership?, String>((ref, id) {
      ref.watch(currentUserIdProvider);
      return ref.watch(journeyRepositoryProvider).watchMyMembership(id);
    }, retry: _noRetry);

typedef _PhotoHistory = Map<String, CheckIn>;

/// A previous value during refresh or error must never grant photo access.
AsyncValue<_PhotoHistory?>? _pendingPhotos(AsyncValue<Object?> state) {
  if (state.isLoading) return const AsyncLoading();
  if (state.hasError) return AsyncError(state.error!, state.stackTrace!);
  return null;
}

/// Current journey photos shared by caption search and exact-photo routes.
/// Null means access was denied. An empty map is an authorized empty history.
final visibleJourneyPhotosProvider = Provider.autoDispose
    .family<AsyncValue<_PhotoHistory?>, String>((ref, id) {
      final journey = ref.watch(journeyByIdProvider(id));
      final membership = ref.watch(myMembershipProvider(id));
      final waiting = _pendingPhotos(journey) ?? _pendingPhotos(membership);
      if (waiting != null) return waiting;
      final j = journey.value;
      final member = membership.value;
      final viewer =
          ref.watch(currentUserIdProvider) ??
          (ref.watch(appConfigProvider).localOnly ? member?.userId : null);
      if (j == null ||
          j.id != id ||
          viewer == null ||
          member == null ||
          !member.isActive ||
          member.journeyId != id ||
          member.userId != viewer) {
        return const AsyncData(null);
      }

      final hidden = ref.watch(hiddenCheckInIdsProvider);
      final photos = <String, CheckIn>{};
      if (isCoupleGroup(j)) {
        final roster = ref.watch(groupMembersTodaySafeProvider(id));
        if (_pendingPhotos(roster) case final pending?) return pending;
        if (!roster.requireValue.any((m) => m.userId == viewer)) {
          return const AsyncData(null);
        }
        final shared = ref.watch(groupAllCheckInsSafeProvider(id));
        final blocked = ref.watch(blockedUserIdsProvider);
        final pending = _pendingPhotos(shared) ?? _pendingPhotos(blocked);
        if (pending != null) return pending;
        final pair = ref.watch(groupDailySnapshotProvider(j));
        if (pair.partnerId != null &&
            !blocked.requireValue.contains(pair.partnerId)) {
          final allowed = ref.watch(visiblePartnerPhotoIdsProvider(j));
          if (_pendingPhotos(allowed) case final pending?) return pending;
          for (final day in pair.photosByDate.values) {
            for (final photo in day) {
              if (photo.userId == pair.partnerId &&
                  allowed.requireValue.contains(photo.id)) {
                photos[photo.id] = photo;
              }
            }
          }
        }
      }
      final mine = ref.watch(myCheckInsProvider(id));
      if (_pendingPhotos(mine) case final pending?) return pending;
      for (final photo in mine.requireValue) {
        if (photo.userId == viewer &&
            photo.journeyId == id &&
            !photo.moderated &&
            !hidden.contains(photo.id)) {
          photos[photo.id] = photo;
        }
      }
      return AsyncData(photos);
    });

void retryVisibleJourneyPhotos(WidgetRef ref, String id) {
  final journey = ref.read(journeyByIdProvider(id)).value;
  final sources = <ProviderBase<AsyncValue<Object?>>>[
    journeyByIdProvider(id),
    myMembershipProvider(id),
    myCheckInsProvider(id),
    if (journey != null && isCoupleGroup(journey)) ...[
      groupMembersTodaySafeProvider(id),
      groupAllCheckInsSafeProvider(id),
      blockedUserIdsProvider,
      visiblePartnerPhotoIdsProvider(journey),
    ],
  ];
  for (final source in sources) {
    if (ref.exists(source) && ref.read(source).hasError) ref.invalidate(source);
  }
}

/// The caller's own check-ins in a journey. Local-only mode has no user id;
/// then the membership's user id is used (or every check-in, which in
/// local-only mode are all the caller's: groups need the server).
final myCheckInsProvider = StreamProvider.autoDispose
    .family<List<CheckIn>, String>((ref, id) {
      final userId =
          ref.watch(currentUserIdProvider) ??
          ref.watch(myMembershipProvider(id)).value?.userId;
      return ref
          .watch(checkInRepositoryProvider)
          .watchForJourney(id, userId: userId);
    }, retry: _noRetry);

/// The caller's progress in a journey plus the month index of its timeline,
/// computed once per change of the journey, the membership, the check-ins or
/// of today (the 15-minute day ticker) instead of on every build of the
/// detail screen. Null until the check-ins have loaded.
final journeyTimelineIndexProvider = Provider.autoDispose
    .family<TimelineIndex?, String>((ref, id) {
      final journey = ref.watch(journeyByIdProvider(id)).value;
      final checkIns = ref.watch(myCheckInsProvider(id));
      if (journey == null || !checkIns.hasValue) return null;
      return TimelineIndex.build(
        JourneyProgress.compute(
          journey: journey,
          membership: ref.watch(myMembershipProvider(id)).value,
          checkIns: checkIns.value!,
          now: ref.watch(journeysNowProvider),
          couple: ref.watch(groupDailySnapshotProvider(journey)),
        ),
      );
    });

/// Unwraps Riverpod's [ProviderException] (a dependency in error state).
Object rootError(Object error) {
  var e = error;
  while (e is ProviderException) {
    e = e.exception;
  }
  return e;
}

/// True when the data layer is not wired yet (placeholder repositories
/// throw [UnimplementedError] until B1 lands).
bool isNotWired(Object error) => rootError(error) is UnimplementedError;
