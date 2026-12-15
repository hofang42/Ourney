part of 'checkin_drafts.dart';

/// A small manifest per journey beside the original camera photo. Store only
/// a relative filename so a changed application-support path is harmless.
class CheckinDraftStorage {
  CheckinDraftStorage(Directory root, this.userId, {String? libraryOwner})
    : _libraryOwner = libraryOwner ?? userId,
      _dir = Directory(p.join(root.path, _key(userId)));

  final String userId;
  // Local-only data has a private account UUID, while gallery routes use
  // the 'local' session owner. Derive it from the active session on every read.
  final String _libraryOwner;
  final Directory _dir;
  static String _key(String id) => base64Url.encode(utf8.encode(id));
  File _manifest(String journey) =>
      File(p.join(_dir.path, '${_key(journey)}.json'));

  bool owns(String path) => p.equals(p.dirname(path), _dir.path);

  Future<String> copyPhoto(String path) async {
    await _dir.create(recursive: true);
    final file = File(p.join(_dir.path, '${const Uuid().v4()}.jpg'));
    try {
      await File(path).copy(file.path);
      return file.path;
    } on FileSystemException {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  // Withdrawals may arrive while another photo occupies the camera editor.
  // Give each its own manifest and offer them after the main draft.
  File _withdrawnManifest(String journeyId, String path) =>
      File(p.join(_dir.path, '${_key(journeyId)}.${p.basename(path)}.json'));

  Iterable<File> _withdrawnFiles(String journey) {
    final prefix = '${_key(journey)}.';
    return _dir.listSync().whereType<File>().where(
      (f) =>
          p.basename(f.path).startsWith(prefix) && f.path.endsWith('.jpg.json'),
    );
  }

  File? _withdrawnFor(String journey, String path) {
    if (!owns(path) || !_dir.existsSync()) return null;
    // The manifest keeps its original name after a photo replacement.
    for (final file in _withdrawnFiles(journey)) {
      if (_read(file, journey)?.photo.path == path) return file;
    }
    return null;
  }

  bool isWithdrawn({required String journeyId, required String path}) =>
      _withdrawnFor(journeyId, path) != null;

  CheckinDraft? read(String journey) {
    final main = _read(_manifest(journey), journey);
    if (main != null || !_dir.existsSync()) return main;
    try {
      for (final f in _withdrawnFiles(journey)) {
        final draft = _read(f, journey);
        if (draft != null) return draft;
      }
    } on FileSystemException {
      // A temporarily inaccessible directory must not prevent camera launch.
    }
    return null;
  }

  CheckinDraft? _read(File file, String journey) {
    if (!file.existsSync()) return null;
    try {
      final row = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final name = row['photo'] as String;
      if (!RegExp(r'^[a-f0-9-]{36}\.jpg$').hasMatch(name)) return null;
      final extras = row['extras'] as Map<String, dynamic>;
      return (
        photo: CapturedPhoto(
          journeyId: journey,
          path: p.join(_dir.path, name),
          fromLibrary: row['fromLibrary'] == true,
          libraryOwner: row['fromLibrary'] == true ? _libraryOwner : null,
          frontCamera: row['frontCamera'] == true,
          capturedAt: DateTime.parse(row['capturedAt'] as String),
          initialMetricValue: (row['initialMetricValue'] as num?)?.toDouble(),
        ),
        caption: row['caption'] as String,
        metric: row['metric'] as String,
        extras: (
          mood: extras['mood'] as String?,
          minutes: extras['minutes'] as int?,
          customMinutes: extras['customMinutes'] as bool,
          hearts: extras['hearts'] as int?,
          cook: extras['cook'] as String?,
          paceDigits: extras['paceDigits'] as String,
          place: extras['place'] as String,
          dish: extras['dish'] as String,
          km: extras['km'] as String,
        ),
      );
    } on Object {
      // A partial or unreadable record must not prevent opening the camera.
      return null;
    }
  }

  void save(
    CheckinDraft draft, {
    bool withdrawn = false,
    CapturedPhoto? replacing,
  }) {
    if (!owns(draft.photo.path)) return;
    final journey = draft.photo.journeyId;
    final file = withdrawn
        ? _withdrawnManifest(journey, draft.photo.path)
        : _withdrawnFor(journey, replacing?.path ?? draft.photo.path) ??
              _manifest(journey);
    final temporary = File('${file.path}.tmp');
    final e = draft.extras;
    final json = jsonEncode({
      'photo': p.basename(draft.photo.path),
      'fromLibrary': draft.photo.fromLibrary,
      'frontCamera': draft.photo.frontCamera,
      'capturedAt': draft.photo.capturedAt.toUtc().toIso8601String(),
      'initialMetricValue': draft.photo.initialMetricValue,
      'caption': draft.caption,
      'metric': draft.metric,
      'extras': {
        'mood': e.mood,
        'minutes': e.minutes,
        'customMinutes': e.customMinutes,
        'hearts': e.hearts,
        'cook': e.cook,
        'paceDigits': e.paceDigits,
        'place': e.place,
        'dish': e.dish,
        'km': e.km,
      },
    });
    temporary.writeAsStringSync(json, flush: true);
    temporary.renameSync(file.path);
  }

  bool remove(CapturedPhoto photo) {
    if (!owns(photo.path)) return false;
    final file =
        _withdrawnFor(photo.journeyId, photo.path) ??
        _manifest(photo.journeyId);
    if (_read(file, photo.journeyId)?.photo.path != photo.path) return false;
    file.deleteSync();
    return true;
  }

  void clear() {
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  }
}
