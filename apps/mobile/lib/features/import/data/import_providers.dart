import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart' show JourneyStory;

import '../../../app/gallery_recovery.dart';
import '../../../app/providers.dart';
import '../../checkin/photo_compressor.dart';
import '../../journeys/data/journeys_providers.dart';
import '../../profile/share_privacy_sync.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../update/data/update_providers.dart';
import 'import_files.dart';
import 'import_job.dart';
import 'import_job_runner.dart';
import 'import_job_store.dart';

/// The one runner of import jobs (the screen and the launch resume share it,
/// so a job is never run twice at once).
final importJobRunnerProvider = Provider<ImportJobRunner>((ref) {
  var session = Object();
  ref.listen(currentUserIdProvider, (previous, next) {
    if (previous != next) session = Object();
  });
  final runner = ImportJobRunner(
    store: ref.watch(importJobStoreProvider),
    files: ref.watch(importFilesProvider),
    currentUserId: () =>
        ref.read(currentUserIdProvider) ??
        (ref.read(appConfigProvider).localOnly ? 'local' : null),
    compress: (path) => ref.read(photoCompressorProvider).compress(path),
    createJourney: (draft) =>
        ref.read(sharingRepositoryProvider).createImported(draft),
    photoRange: (id, date, {approved}) => ref
        .read(sharingRepositoryProvider)
        .importedPhotoRange(id, date, approved: approved),
    submit: (draft) async {
      await ref.read(checkInRepositoryProvider).submit(draft);
    },
    updateCover: (id, checkInId) async {
      final owner = ref.read(currentUserIdProvider);
      if (owner == null) return;
      final repo = ref.read(sharingRepositoryProvider);
      // The story could have been edited while a failed cover awaited retry.
      final state = await repo.watchShareState(id).first;
      if (!ref.mounted ||
          ref.read(currentUserIdProvider) != owner ||
          ref.read(appUpdateWorkPausedProvider)) {
        return;
      }
      await repo.updateStory(
        id,
        JourneyStory(
          title: state.story.title,
          intro: state.story.intro,
          lessons: state.story.lessons,
          coverCheckInId: checkInId,
        ),
      );
    },
    discardFiles: (paths) => ref.read(draftFilesProvider).discard(paths),
    now: () => ref.read(journeysClockProvider).now(),
    sessionToken: () => session,
    policyPaused: () => !ref.mounted || ref.read(appUpdateWorkPausedProvider),
    onJourneyCreated: (journey) async {
      // The Settings share-privacy switches apply to the new membership.
      unawaited(applySharePrivacyToJourney(ref.read, journey.id));
    },
    onFinished: (job) async {
      // A journey that is still going gets its reminders planned.
      if (job.continues) {
        unawaited(ref.read(reminderSchedulerProvider).reschedule());
      }
    },
  );
  ref.onDispose(runner.active.dispose);
  return runner;
});

/// A job that was stored when the screen opened: [importJobProvider] follows
/// it. Null once deleted.
final importJobProvider = StreamProvider.autoDispose.family<ImportJob?, String>(
  (ref, id) => ref.watch(importJobStoreProvider).watch(id),
  retry: (_, _) => null,
);

/// Finishes jobs a kill interrupted. Watched once from the app root; it only
/// runs for a signed-in person with a server (retell needs one).
final importResumeProvider = Provider<void>((ref) {
  if (ref.watch(appUpdateWorkPausedProvider)) return;
  if (ref.watch(appConfigProvider).localOnly) return;
  if (ref.watch(currentUserIdProvider) == null) return;
  final ImportJobRunner runner;
  try {
    runner = ref.read(importJobRunnerProvider);
  } on Object {
    // The store is not wired (tests without a data layer).
    return;
  }
  final recovery = ref.read(galleryRecoveryProvider);
  final session = recovery.session;
  Future<void> resume() async {
    await recovery.ready;
    if (!ref.mounted || session != recovery.session) return;
    if (recovery.pending?.albumDraft?['job'] case final String id) {
      runner.protectEditorFiles(id);
    }
    await runner.resumeAll();
  }

  unawaited(
    resume().catchError((Object e) {
      debugPrint('import: resume failed: $e');
    }),
  );
});
