import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers.dart';

enum GalleryPurpose { checkin, importAlbum, importReplacement }

extension GalleryPurposeRouting on GalleryPurpose? {
  bool get forImport =>
      this == GalleryPurpose.importAlbum ||
      this == GalleryPurpose.importReplacement;
}

typedef GallerySession = ({String? owner, Object generation});
typedef RecoveredGallery = ({
  GalleryPurpose? purpose,
  String? journeyId,
  String? photoId,
  List<XFile> files,
  Map<String, dynamic>? albumDraft,
  bool readFailed,
  GallerySession session,
});

final lostGalleryFilesProvider = Provider<Future<List<XFile>> Function()>(
  (ref) => () async {
    if (!Platform.isAndroid) return const [];
    final lost = await ImagePicker().retrieveLostData();
    if (lost.exception case final error?) throw error;
    if (lost.isEmpty || lost.type == RetrieveType.video) {
      return const [];
    }
    return lost.files ?? [?lost.file];
  },
);

final galleryRecoveryProvider = Provider<GalleryRecovery>((ref) {
  final local = ref.watch(appConfigProvider).localOnly;
  final recovery = GalleryRecovery(
    ref.watch(sharedPreferencesProvider),
    ref.watch(lostGalleryFilesProvider),
    () => local ? 'local' : ref.read(currentUserIdProvider),
  );
  ref.listen(currentUserIdProvider, (previous, next) {
    if (previous != next) recovery.changeAccount();
  });
  return recovery;
});

/// Android keeps one unlabelled result for the entire plugin. Drain it before
/// a fresh launch can replace its context, even when two routes start together.
class GalleryRecovery {
  GalleryRecovery(this._prefs, this._retrieve, this._owner);

  static const prefsKey = 'gallery.pendingPick';
  final SharedPreferencesWithCache _prefs;
  final Future<List<XFile>> Function() _retrieve;
  final String? Function() _owner;
  Object _generation = Object();
  bool _picking = false;
  RecoveredGallery? _pending;
  bool _initialized = false;
  bool get initialized => _initialized;
  late final Future<void> ready = _restore().whenComplete(
    () => _initialized = true,
  );

  GallerySession get session => (owner: _owner(), generation: _generation);
  RecoveredGallery? get pending =>
      _pending?.session == session ? _pending : null;

  void changeAccount() {
    _generation = Object();
    _pending = null;
  }

  Future<void> _restore() async {
    final started = session;
    try {
      final raw = _prefs.get(prefsKey);
      List<XFile> files = const [];
      var readFailed = false;
      try {
        files = await _retrieve();
      } on Object catch (error) {
        readFailed = true;
        debugPrint('gallery: could not read picker result: $error');
      } finally {
        if (raw != null) await _prefs.remove(prefsKey);
      }
      if (started.owner == null || started != session) return;

      Object? intent;
      if (raw is String) {
        try {
          intent = jsonDecode(raw);
        } on FormatException {
          // Older or damaged context requires a fresh, explicit selection.
        }
      }
      if (intent case {'owner': final String owner}
          when owner != started.owner) {
        return;
      }
      final (purpose, journeyId, photoId) = switch (intent) {
        {'owner': String _, 'flow': 'checkin', 'journey': final String id}
            when id.isNotEmpty && files.length == 1 =>
          (GalleryPurpose.checkin, id, null),
        {
          'owner': String _,
          'flow': 'importReplacement',
          'journey': final String job,
          'photo': final String photo,
        }
            when job.isNotEmpty && photo.isNotEmpty && files.length == 1 =>
          (GalleryPurpose.importReplacement, job, photo),
        {'owner': String _, 'flow': 'importAlbum'} => (
          GalleryPurpose.importAlbum,
          null,
          null,
        ),
        _ => (null, null, null),
      };
      final draft = switch (intent) {
        {'albumDraft': final Map<String, dynamic> album}
            when purpose == GalleryPurpose.importAlbum =>
          album,
        _ => null,
      };
      if (files.isEmpty && draft == null) return;
      _pending = (
        albumDraft: draft,
        readFailed: readFailed,
        purpose: purpose,
        journeyId: journeyId,
        photoId: photoId,
        files: purpose == null ? const [] : files,
        session: started,
      );
    } on Object catch (error) {
      debugPrint('gallery: could not restore picker result: $error');
    }
  }

  /// Unknown origins are handled by the camera's choose-again prompt.
  RecoveredGallery? take({required bool forImport}) {
    final result = pending;
    if (result == null || result.purpose.forImport != forImport) {
      return null;
    }
    _pending = null;
    return result;
  }

  Future<T?> pick<T>(
    GalleryPurpose purpose,
    Future<T?> Function() launch, {
    String? journeyId,
    String? photoId,
    Map<String, dynamic>? albumDraft,
  }) async {
    final started = session;
    await ready;
    if (_picking ||
        pending != null ||
        started.owner == null ||
        started != session) {
      return null;
    }
    _picking = true;
    try {
      await _prefs.setString(
        prefsKey,
        jsonEncode({
          'owner': started.owner,
          'flow': purpose.name,
          'journey': ?journeyId,
          'photo': ?photoId,
          'albumDraft': ?albumDraft,
        }),
      );
      if (started != session) return null;
      final result = await launch();
      return started == session ? result : null;
    } finally {
      try {
        await _prefs.remove(prefsKey);
      } finally {
        _picking = false;
      }
    }
  }
}
