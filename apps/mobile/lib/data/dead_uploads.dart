import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:ourney_core/ourney_core.dart';

import 'data_context.dart';
import 'db/app_database.dart';
import 'local_store.dart' show checkInKey, reactionKey;
import 'sync/outbox.dart';

enum DeadUploadAction { retry, keepPhotoOnly, discard }

class DeadUpload {
  const DeadUpload({
    required this.queueId,
    required this.checkInId,
    required this.journeyId,
    required this.userId,
    required this.localDate,
    this.thumbnailFile,
    this.caption,
    this.reason = OurneyErrorCode.unknown,
    this.captionPolicy = false,
  });

  final int queueId;
  final String checkInId;
  final String journeyId;
  final String userId;
  final LocalDate localDate;
  final String? thumbnailFile;
  final String? caption;
  final OurneyErrorCode reason;
  final bool captionPolicy;

  bool get isContentPolicy => reason == OurneyErrorCode.contentPolicy;
  (int, String, String) get identity => (queueId, checkInId, userId);

  bool allows(DeadUploadAction action) => switch (action) {
    DeadUploadAction.retry => !captionPolicy,
    DeadUploadAction.keepPhotoOnly => captionPolicy,
    DeadUploadAction.discard => true,
  };
}

class DeadUploads {
  DeadUploads(this._ctx);

  final DataContext _ctx;
  AppDatabase get _db => _ctx.db;

  // The queue can change on retry, and a pull can mark a check-in uploaded
  // without touching its dead queue row. Observe both with the same query
  // used to authorize mutations.
  Selectable<TypedResult> _eligible(
    String me,
    String? journeyId, {
    Iterable<int>? ids,
  }) {
    final q = _db.uploadQueue;
    final c = _db.checkIns;
    final kind = q.kind.equals(OutboxKind.upsertCheckIn.wire);
    // Older queues may contain multiple attempts for one photo. Review the
    // newest failure, and only if there is no live upload for the photo.
    final failedPhotos = _db.selectOnly(q)
      ..addColumns([q.id.max()])
      ..where(kind)
      ..groupBy([q.entityKey], having: q.dead.cast<int>().min().equals(1));
    final query =
        _db.select(q).join([
            innerJoin(
              c,
              q.entityKey.equalsExp(Constant(checkInKey('')) + c.id),
            ),
          ])
          ..where(
            q.id.isInQuery(failedPhotos) &
                c.uploaded.equals(false) &
                c.userId.equals(me),
          )
          ..orderBy([OrderingTerm.asc(q.id)]);
    if (journeyId != null) query.where(c.journeyId.equals(journeyId));
    if (ids != null) query.where(q.id.isIn(ids));
    return query;
  }

  static final _wireCode = RegExp(r'^OurneyException\(([a-z_]+)[:)]');

  DeadUpload? _item(TypedResult row) {
    final q = row.readTable(_db.uploadQueue);
    final c = row.readTable(_db.checkIns);
    try {
      if ((jsonDecode(q.payload) as Map)['id'] != c.id) return null;
    } on Object {
      return null;
    }
    final error = q.lastError ?? '';
    final reason = OurneyErrorCode.fromWire(
      _wireCode.firstMatch(error)?.group(1) ?? error,
    );
    return DeadUpload(
      queueId: q.id,
      checkInId: c.id,
      userId: c.userId,
      journeyId: c.journeyId,
      localDate: c.localDate,
      thumbnailFile: _ctx.files.fileFor(c.thumbPath).path,
      caption: c.caption,
      reason: reason,
      captionPolicy:
          reason == OurneyErrorCode.contentPolicy && _captionCanCausePolicy(c),
    );
  }

  Stream<List<DeadUpload>> watch({String? journeyId}) {
    final me = _ctx.userId;
    if (_ctx.outbox == null || me == null) return Stream.value(const []);
    return _eligible(me, journeyId).watch().map(
      (rows) => [
        if (_ctx.userId == me)
          for (final row in rows) ?_item(row),
      ],
    );
  }

  static bool _captionCanCausePolicy(CheckInRow row) {
    if (row.caption == null) return false;
    try {
      final extras = jsonDecode(row.extras) as Map;
      return [
        'mood',
        'place',
        'dish',
        'cook',
      ].every((key) => extras[key] == null || extras[key] == '');
    } on Object {
      return false;
    }
  }

  /// A selection is a snapshot. Resolve it again after any running outbox
  /// pass and in the transaction that changes both the check-in and queue.
  Future<void> apply(
    DeadUploadAction action,
    String journeyId,
    List<DeadUpload> items,
  ) async {
    final queue = _ctx.outbox;
    final me = _ctx.userId;
    if (queue == null || me == null) return;
    final generation = _ctx.sync?.sessionGeneration;
    bool sameSession() =>
        _ctx.userId == me && _ctx.sync?.sessionGeneration == generation;
    final wanted = {
      for (final i in items)
        if (i.userId == me && i.journeyId == journeyId && i.allows(action))
          i.identity,
    };
    if (wanted.isEmpty) return;

    final changed = await queue.exclusive(() async {
      final removed = <CheckInRow>[];
      final changed = await _db.transaction(() async {
        final rows = await _eligible(
          me,
          journeyId,
          ids: wanted.map((id) => id.$1),
        ).get();
        if (!sameSession()) return false;
        final eligible = [
          for (final row in rows)
            if (_item(row) case final item?
                when wanted.contains(item.identity) && item.allows(action))
              row,
        ];
        if (eligible.isEmpty) return false;
        final ids = [for (final r in eligible) r.readTable(_db.checkIns).id];
        if (action == DeadUploadAction.discard) {
          removed.addAll(eligible.map((r) => r.readTable(_db.checkIns)));
          // Drop associated reactions as well, since their photo is gone.
          await _discardRows(ids);
        } else {
          if (action == DeadUploadAction.keepPhotoOnly) {
            await (_db.update(_db.checkIns)..where((t) => t.id.isIn(ids)))
                .write(const CheckInsCompanion(caption: Value(null)));
          }
          await queue.reviveDead([
            for (final r in eligible) r.readTable(_db.uploadQueue).id,
          ]);
        }
        // Roll back if auth changed across any of the writes.
        if (!sameSession()) {
          throw const OurneyException(OurneyErrorCode.unauthenticated);
        }
        return true;
      });
      // Only committed deletions own files. Finish before releasing the
      // outbox lock, which also serializes account-cache wipes.
      await _ctx.files.delete([
        for (final r in removed) ...[
          r.photoPath,
          r.thumbPath,
          if (r.partnerPhotoPath != null) r.partnerPhotoPath!,
        ],
      ]);
      return changed;
    });

    if (!changed || !sameSession()) return;
    if (action != DeadUploadAction.discard) {
      unawaited(queue.flush(force: true));
      return;
    }
    try {
      await _ctx.sync?.pullJourney(journeyId);
    } on Object catch (e) {
      debugPrint('dead uploads: re-pull of $journeyId failed: $e');
    }
  }

  Future<void> _discardRows(List<String> ids) async {
    await (_db.delete(_db.uploadQueue)..where(
          (q) =>
              (q.dead.equals(true) &
                  q.kind.equals(OutboxKind.upsertCheckIn.wire) &
                  q.entityKey.isIn(ids.map(checkInKey))) |
              (q.kind.equals(OutboxKind.react.wire) &
                  q.entityKey.isIn(ids.map(reactionKey))),
        ))
        .go();
    await _db.forgetMilestonePhotos(ids);
    await (_db.delete(_db.reactions)..where((t) => t.checkInId.isIn(ids))).go();
    await (_db.delete(_db.checkIns)..where((t) => t.id.isIn(ids))).go();
  }
}
