import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../data/group_daily_checkins_provider.dart' show compareCheckIns;
import '../../profile/settings_providers.dart' show blurPhotosOnShareProvider;
import '../../sharing/data/sharing_providers.dart' show shareStateProvider;
import '../domain/journey_time.dart';
import 'journeys_providers.dart';

typedef FirstWeekRecap = ({List<CheckIn> photos, String memberId, bool blur});

/// The first three distinct photo dates in the journey's opening seven days.
/// The same live selection drives the invitation, preview and local save.
final firstWeekRecapProvider = Provider.autoDispose
    .family<FirstWeekRecap?, String>((ref, id) {
      final journey = ref.watch(journeyByIdProvider(id)).asData?.value;
      final member = ref.watch(myMembershipProvider(id)).asData?.value;
      if (journey == null ||
          journey.status != JourneyStatus.active ||
          member == null ||
          !member.isActive ||
          member.role != MemberRole.owner ||
          member.userId != journey.ownerId ||
          member.journeyId != id) {
        return null;
      }

      final history = ref.watch(visibleJourneyPhotosProvider(id)).asData?.value;
      if (history == null) return null;
      final today = journeyLocalDate(
        journey.timezone,
        ref.watch(journeysNowProvider),
      );
      final candidates = <LocalDate, List<CheckIn>>{};
      for (final photo in history.values) {
        if (photo.userId != member.userId ||
            (photo.photoPath.isEmpty && (photo.localPhotoFile ?? '').isEmpty) ||
            photo.localDate.isAfter(today)) {
          continue;
        }
        final offset = journey.startDate.daysUntil(photo.localDate);
        if (offset >= 0 && offset < 7) {
          (candidates[photo.localDate] ??= []).add(photo);
        }
      }
      if (candidates.length < 3) return null;
      // A device archive can still have an active server status.
      final running = ref.watch(journeysListProvider);
      if (running.isLoading ||
          !running.hasValue ||
          running.hasError ||
          !running.requireValue.any((j) => j.id == id)) {
        return null;
      }
      var hidden = const <String>{};
      if (ref.watch(appConfigProvider).hasBackend) {
        final sharing = ref.watch(shareStateProvider(id));
        if (sharing.isLoading ||
            sharing.hasError ||
            sharing.value?.journeyId != id) {
          return null;
        }
        hidden = sharing.requireValue.hiddenCheckInIds;
      }
      final photos = <CheckIn>[];
      for (final date in candidates.keys.toList()..sort()) {
        final visible =
            candidates[date]!.where((c) => !hidden.contains(c.id)).toList()
              ..sort(compareCheckIns);
        if (visible.isNotEmpty) photos.add(visible.first);
        if (photos.length == 3) break;
      }
      if (photos.length < 3) return null;
      return (
        memberId: member.userId,
        photos: photos,
        blur:
            journey.hideMetricDefault ||
            member.blurMedia ||
            ref.watch(blurPhotosOnShareProvider),
      );
    });

final firstWeekSkippedProvider = Provider.autoDispose.family<bool, String>(
  (ref, key) => ref.watch(sharedPreferencesProvider).get(key) == true,
);
