import 'package:ourney_core/ourney_core.dart';

import 'photo_dates.dart';

/// Where a durable import job stands. A job only moves forward.
enum ImportPhase {
  /// Photos are being compressed and copied into app storage.
  preparing('preparing'),

  /// Every photo is prepared; the journey is created on the server.
  creating('creating'),

  /// The journey exists; each photo becomes one check-in.
  uploading('uploading'),

  /// Nothing left to do (photos that could not be saved stay marked).
  done('done');

  const ImportPhase(this.wire);
  final String wire;

  static ImportPhase fromWire(String wire) =>
      values.firstWhere((v) => v.wire == wire, orElse: () => preparing);
}

enum ImportPhotoState {
  pending('pending'),
  saved('saved'),
  failed('failed');

  const ImportPhotoState(this.wire);
  final String wire;

  static ImportPhotoState fromWire(String wire) =>
      values.firstWhere((v) => v.wire == wire, orElse: () => pending);
}

/// Why one photo could not be saved (shown as a reason, never raw text).
enum ImportFailure {
  /// The picked file is gone or cannot be decoded.
  unreadable('unreadable'),

  /// The device or the server was unreachable.
  offline('offline'),

  /// The server refused the photo's date.
  badDate('bad_date'),

  /// The server refused the journey itself (name, dates, skin).
  invalid('invalid'),

  /// Anything else.
  unknown('unknown');

  const ImportFailure(this.wire);
  final String wire;

  static ImportFailure? fromWire(String? wire) => wire == null
      ? null
      : values.firstWhere((v) => v.wire == wire, orElse: () => unknown);
}

/// One photo of an import job. Its [id] is also the id of the check-in it
/// becomes, so a retry can never add a second copy.
class ImportJobPhoto {
  const ImportJobPhoto({
    required this.id,
    required this.position,
    required this.date,
    required this.secondsOfDay,
    this.caption,
    this.sourcePath,
    this.photoFile,
    this.thumbFile,
    this.offsetMinutes,
    this.source,
    this.dedupeKey,
    this.approvedRange,
    this.state = ImportPhotoState.pending,
    this.failure,
  });

  final String id;
  final int position;

  final String? caption;

  /// The picked original; kept until the photo is saved (a resume re-reads it).
  final String? sourcePath;

  /// Compressed JPEG + thumbnail in app storage, once prepared.
  final String? photoFile;
  final String? thumbFile;
  final LocalDate date;
  final int secondsOfDay;
  final int? offsetMinutes;

  /// The date source used by the draft. Older jobs have no stored source.
  final PhotoDateSource? source;

  /// Content key of the picked photo, to spot a re-pick of the same one.
  final String? dedupeKey;

  /// Bounds explicitly approved for this photo, replayed before submission.
  final ImportDateRange? approvedRange;
  final ImportPhotoState state;
  final ImportFailure? failure;

  bool get needsReplacement =>
      state == ImportPhotoState.failed && failure == ImportFailure.unreadable;

  bool get prepared => photoFile != null && thumbFile != null;
}

class ImportJob {
  const ImportJob({
    required this.id,
    required this.title,
    required this.emoji,
    required this.templateId,
    required this.firstDate,
    required this.lastDate,
    required this.timezone,
    required this.createdAt,
    required this.photos,
    required this.ownerId,
    this.layout,
    this.coverPhotoId,
    this.continues = false,
    this.phase = ImportPhase.preparing,
    this.paused = false,
    this.createFailure,
  });

  /// The account that started the job: nobody else may run it.
  final String ownerId;

  /// The person paused saving; only they resume it.
  final bool paused;

  /// Why creating the journey failed last time (null: not failed).
  final ImportFailure? createFailure;

  /// The journey's client id: the server's create is idempotent on it.
  final String id;
  final String title;
  final String emoji;
  final TemplateId templateId;
  final LocalDate firstDate;
  final LocalDate lastDate;
  final String timezone;
  final PersonaSkinId? layout;

  /// The photo whose check-in becomes the journey's story cover.
  final String? coverPhotoId;

  final bool continues;
  final ImportPhase phase;
  final DateTime createdAt;
  final List<ImportJobPhoto> photos;

  int get saved =>
      photos.where((p) => p.state == ImportPhotoState.saved).length;
  int get failed =>
      photos.where((p) => p.state == ImportPhotoState.failed).length;
  int get pending =>
      photos.where((p) => p.state == ImportPhotoState.pending).length;

  bool reviewDate(ImportJobPhoto photo) =>
      phase == ImportPhase.done &&
      saved > 0 &&
      photo.state == ImportPhotoState.failed &&
      photo.failure == ImportFailure.badDate;

  /// Even after the last row is checkpointed, an interrupted upload still
  /// needs to record completion (or present the remaining failures).
  bool get needsRun =>
      !paused &&
      (pending > 0 ||
          phase == ImportPhase.creating ||
          phase == ImportPhase.uploading);

  /// Every photo is saved: nothing is kept for a later retry.
  bool get complete => photos.every((p) => p.state == ImportPhotoState.saved);

  /// An unreadable photo can be replaced later, including at either end of
  /// the timeline. Its retained date must be inside the created journey.
  ImportedJourneyDraft get draft => ImportedJourneyDraft(
    id: id,
    title: title,
    emoji: emoji,
    templateId: templateId,
    firstDate: firstDate,
    lastDate: lastDate,
    timezone: timezone,
    layout: layout,
    continues: continues,
  );
}
