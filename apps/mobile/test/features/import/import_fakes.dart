import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:ourney/features/import/data/import_files.dart';
import 'package:ourney/features/import/data/import_job.dart';
import 'package:ourney/features/import/data/import_job_store.dart';
import 'package:ourney/features/import/data/import_photo_picker.dart';
import 'package:ourney/features/import/data/photo_dates.dart';
import 'package:ourney_core/ourney_core.dart';

/// A photo the fake library holds. [taken] is the EXIF capture time (wall
/// clock); [name] and [modified] supply fallback dates.
ImportPhoto fakePhoto(
  String path, {
  DateTime? taken,
  DateTime? modified,
  int? size,
  String? fingerprint,
  int? offsetMinutes,
  String? name,
  bool likelyScreenshot = false,
}) => ImportPhoto(
  path: path,
  // Defaults to a plausible, old file time so tests are not "cache copies".
  modified: modified ?? DateTime(2020, 1, 1, 10),
  exif: taken == null
      ? null
      : ExifMoment(
          date: LocalDate(taken.year, taken.month, taken.day),
          secondsOfDay: taken.hour * 3600 + taken.minute * 60 + taken.second,
          offsetMinutes: offsetMinutes,
        ),
  size: size,
  fingerprint: fingerprint,
  name: name,
  likelyScreenshot: likelyScreenshot,
);

class FakeImportPicker implements ImportPhotoPicker {
  FakeImportPicker(this.photos, {this.fail = false});

  /// What the next picks return (the same list each time).
  List<ImportPhoto> photos;
  bool fail;
  int picks = 0;
  int? lastLimit;
  int replacementPicks = 0;

  @override
  Future<XFile?> pickReplacement() async {
    replacementPicks++;
    return photos.isEmpty ? null : XFile(photos.first.path);
  }

  @override
  Future<List<XFile>> pickFiles({required int limit}) async {
    picks++;
    lastLimit = limit;
    if (fail) throw StateError('picker boom');
    return [for (final p in photos) XFile(p.path)];
  }

  @override
  Future<List<ImportPhoto>> describePhotos(
    List<XFile> files, {
    void Function(int done, int total)? onProgress,
  }) async => [
    for (final file in files)
      photos.where((p) => p.path == file.path).firstOrNull ??
          fakePhoto(file.path),
  ];
}

/// In-memory [ImportJobStore] (shared across a test's "app restarts").
class InMemoryImportJobStore implements ImportJobStore {
  final Map<String, ImportJob> jobs = {};
  final _changes = StreamController<String>.broadcast();

  @override
  Future<void> create(ImportJob job) async {
    jobs[job.id] = job;
    _changes.add(job.id);
  }

  @override
  Future<ImportJob?> get(String id) async => jobs[id];

  @override
  Future<List<ImportJob>> unfinished() async => [
    ...(jobs.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt))),
  ];

  @override
  Stream<ImportJob?> watch(String id) async* {
    yield jobs[id];
    await for (final changed in _changes.stream) {
      if (changed == id) yield jobs[id];
    }
  }

  ImportJob _with(
    ImportJob j, {
    ImportPhase? phase,
    List<ImportJobPhoto>? photos,
    bool? paused,
    ImportFailure? createFailure,
    bool clearCreateFailure = false,
  }) => ImportJob(
    ownerId: j.ownerId,
    paused: paused ?? j.paused,
    createFailure: clearCreateFailure ? null : createFailure ?? j.createFailure,
    id: j.id,
    title: j.title,
    emoji: j.emoji,
    templateId: j.templateId,
    firstDate: j.firstDate,
    lastDate: j.lastDate,
    timezone: j.timezone,
    createdAt: j.createdAt,
    layout: j.layout,
    coverPhotoId: j.coverPhotoId,
    continues: j.continues,
    phase: phase ?? j.phase,
    photos: photos ?? j.photos,
  );

  @override
  Future<void> setPhase(String id, ImportPhase phase) async {
    final j = jobs[id];
    if (j == null) return;
    jobs[id] = _with(j, phase: phase);
    _changes.add(id);
  }

  @override
  Future<void> setPaused(String id, {required bool paused}) async {
    final j = jobs[id];
    if (j == null) return;
    jobs[id] = _with(j, paused: paused);
    _changes.add(id);
  }

  @override
  Future<void> setCreateFailure(String id, ImportFailure? failure) async {
    final j = jobs[id];
    if (j == null) return;
    jobs[id] = _with(
      j,
      createFailure: failure,
      clearCreateFailure: failure == null,
    );
    _changes.add(id);
  }

  @override
  Future<void> updatePhoto(
    String jobId,
    String photoId, {
    ImportPhotoState? state,
    ImportFailure? failure,
    bool clearFailure = false,
    String? photoFile,
    String? thumbFile,
    bool clearFiles = false,
    bool clearSource = false,
    String? sourcePath,
  }) async {
    final j = jobs[jobId];
    if (j == null) return;
    jobs[jobId] = _with(
      j,
      photos: [
        for (final p in j.photos)
          if (p.id != photoId)
            p
          else
            ImportJobPhoto(
              id: p.id,
              caption: p.caption,
              position: p.position,
              date: p.date,
              secondsOfDay: p.secondsOfDay,
              offsetMinutes: p.offsetMinutes,
              source: p.source,
              dedupeKey: p.dedupeKey,
              approvedRange: p.approvedRange,
              sourcePath: clearSource ? null : sourcePath ?? p.sourcePath,
              photoFile: clearFiles ? null : photoFile ?? p.photoFile,
              thumbFile: clearFiles ? null : thumbFile ?? p.thumbFile,
              state: state ?? p.state,
              failure: clearFailure ? null : failure ?? p.failure,
            ),
      ],
    );
    _changes.add(jobId);
  }

  @override
  Future<bool> recoverPhoto({
    required String jobId,
    required String ownerId,
    required String photoId,
    String? sourcePath,
    ImportDateRange? approvedRange,
  }) async {
    final job = jobs[jobId];
    if (job == null ||
        job.ownerId != ownerId ||
        job.paused ||
        (job.phase != ImportPhase.done && job.phase != ImportPhase.preparing) ||
        !job.photos.any(
          (p) =>
              p.id == photoId &&
              (sourcePath == null ? job.reviewDate(p) : p.needsReplacement),
        )) {
      return false;
    }
    jobs[jobId] = _with(
      job,
      phase: job.phase == ImportPhase.done ? ImportPhase.uploading : job.phase,
      photos: [
        for (final p in job.photos)
          if (p.id != photoId)
            p
          else
            ImportJobPhoto(
              id: p.id,
              position: p.position,
              date: p.date,
              secondsOfDay: p.secondsOfDay,
              offsetMinutes: p.offsetMinutes,
              source: p.source,
              caption: p.caption,
              sourcePath: sourcePath ?? p.sourcePath,
              approvedRange: approvedRange,
              photoFile: sourcePath == null ? p.photoFile : null,
              thumbFile: sourcePath == null ? p.thumbFile : null,
              dedupeKey: sourcePath == null ? p.dedupeKey : null,
            ),
      ],
    );
    _changes.add(jobId);
    return true;
  }

  @override
  Future<void> delete(String id) async {
    jobs.remove(id);
    _changes.add(id);
  }
}

/// [ImportFiles] for widget tests whose picked paths are not real files: no
/// copy is made, the source path is the "kept" path.
class FakeImportFiles implements ImportFiles {
  final List<String> deletedJobs = [];

  @override
  Future<String> keep(String jobId, String photoId, String sourcePath) async =>
      sourcePath;

  @override
  Future<void> deleteJob(String jobId) async => deletedJobs.add(jobId);

  @override
  Future<void> sweep(Future<Set<String>> Function() keepJobIds) async {}
}
