import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../app/providers.dart' show currentUserIdProvider;
import 'captured_photo.dart';
import 'photo_compressor.dart';
import 'post_extras.dart';

part 'checkin_draft_storage.dart';

typedef CheckinDraft = ({
  CapturedPhoto photo,
  String caption,
  String metric,
  PostExtrasDraft extras,
});

/// The data layer supplies a private directory scoped to the signed-in user.
final checkinDraftStorageProvider = Provider<CheckinDraftStorage?>((_) => null);

final checkinDraftsProvider = Provider<CheckinDrafts>((ref) {
  ref.watch(currentUserIdProvider);
  final drafts = CheckinDrafts(
    ref.watch(draftFilesProvider),
    ref.watch(checkinDraftStorageProvider),
  );
  ref.onDispose(drafts.dispose);
  return drafts;
});

class CheckinDrafts extends ChangeNotifier {
  CheckinDrafts(this._files, this._storage);

  final DraftFiles _files;
  final CheckinDraftStorage? _storage;
  final _loaded = <String>{};
  final _sessionOnly = <String>{};
  final _drafts = <String, CheckinDraft>{};
  bool _disposed = false;

  bool sessionOnly(String journeyId) => _sessionOnly.contains(journeyId);

  CapturedPhoto? photoFor(String journeyId) {
    if (_loaded.add(journeyId)) {
      final saved = _storage?.read(journeyId);
      if (saved != null) _drafts[journeyId] = saved;
    }
    return _drafts[journeyId]?.photo;
  }

  Future<String> retainCameraPhoto(String path) async {
    final storage = _storage;
    if (storage == null) return path;
    try {
      return await storage.copyPhoto(path);
    } finally {
      unawaited(_files.discard([path]));
    }
  }

  bool photoIsMissing(CapturedPhoto photo) =>
      _storage?.owns(photo.path) == true && !File(photo.path).existsSync();

  void finish(CapturedPhoto photo) => _storage?.remove(photo);

  /// Persist the open editor without offering its draft to another capture.
  void checkpoint(CheckinDraft draft) => _storage?.save(draft);

  /// Only reopening the saved camera photo transfers its draft to the editor.
  CheckinDraft? takeFor(CapturedPhoto photo) {
    if (photo.fromLibrary || photoFor(photo.journeyId)?.path != photo.path) {
      return null;
    }
    final draft = _drafts.remove(photo.journeyId);
    _notifyAfterLifecycle();
    return draft;
  }

  void discard(String journeyId) {
    final draft = _drafts.remove(journeyId);
    if (draft == null) return;
    finish(draft.photo);
    unawaited(_files.discard([draft.photo.path]));
    _notifyAfterLifecycle();
  }

  void clear() {
    _storage?.clear();
    final paths = [for (final draft in _drafts.values) draft.photo.path];
    _drafts.clear();
    if (paths.isNotEmpty) unawaited(_files.discard(paths));
    if (!_disposed) _notifyAfterLifecycle();
  }

  void save(CheckinDraft draft) {
    final photo = draft.photo;
    if (_disposed) {
      if (_storage?.owns(photo.path) != true) {
        unawaited(_files.discard([photo.path]));
      }
      return;
    }
    final previous = photoFor(photo.journeyId)?.path;
    _drafts[photo.journeyId] = draft;
    try {
      _storage?.save(draft);
      _sessionOnly.remove(photo.journeyId);
    } on FileSystemException {
      // Keep the editable session copy even when storage is full.
      _sessionOnly.add(photo.journeyId);
    }
    if (previous != null && previous != photo.path) {
      unawaited(_files.discard([previous]));
    }
    _notifyAfterLifecycle();
  }

  void _notifyAfterLifecycle() {
    // The editor transfers ownership during initState and dispose.
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    final paths = [for (final draft in _drafts.values) draft.photo.path];
    _drafts.clear();
    final temporary = paths.where((path) => _storage?.owns(path) != true);
    if (temporary.isNotEmpty) unawaited(_files.discard(temporary));
    super.dispose();
  }
}
