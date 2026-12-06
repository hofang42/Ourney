import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:ourney_core/ourney_core.dart';

import 'data_context.dart';
import 'local_store.dart';
import 'mapping.dart';
import 'sync/outbox.dart';

enum WithdrawResult { withdrawn, sent, failed, unavailable, unconfirmed }

/// Keeping a private draft must complete before dropping its upload. Undo the
/// file write if SQLite rolls back (including a session change during a copy).
typedef KeepPrivatePhoto = Future<void Function()> Function(CheckIn photo);

class PendingGroupUploads {
  PendingGroupUploads(this.ctx);
  final DataContext ctx;

  Stream<bool> watch(String id) {
    final me = ctx.userId;
    if (me == null || ctx.outbox == null) return Stream.value(false);
    final db = ctx.db;
    final q = db.uploadQueue;
    final c = db.checkIns;
    final query =
        db.selectOnly(q).join([
            innerJoin(
              c,
              q.entityKey.equalsExp(Constant(checkInKey('')) + c.id),
            ),
            innerJoin(db.journeys, db.journeys.id.equalsExp(c.journeyId)),
          ])
          ..addColumns([q.id])
          ..where(
            c.id.equals(id) &
                q.kind.equals(OutboxKind.upsertCheckIn.wire) &
                q.dead.equals(false) &
                c.uploaded.equals(false) &
                c.userId.equals(me) &
                db.journeys.kind.equals('group'),
          );
    return query.watch().map((rows) => ctx.userId == me && rows.isNotEmpty);
  }

  Future<WithdrawResult> withdraw(
    CheckIn selection, {
    KeepPrivatePhoto? keep,
  }) async {
    final me = ctx.requireUserId();
    final epoch = ctx.sync?.sessionGeneration;
    final queue = ctx.outbox;
    if (queue == null || selection.userId != me) {
      return WithdrawResult.unavailable;
    }
    void checkSession() {
      if (ctx.userId != me || ctx.sync?.sessionGeneration != epoch) {
        throw const OurneyException(OurneyErrorCode.unauthenticated);
      }
    }

    final db = ctx.db;
    final id = selection.id;
    final journey = selection.journeyId;
    final key = checkInKey(id);
    return queue.exclusive(() async {
      void Function()? undoDraft;
      List<String> paths = [];
      late final WithdrawResult result;
      try {
        result = await db.transaction(() async {
          checkSession();
          final row =
              await (db.select(db.checkIns)..where(
                    (c) =>
                        c.id.equals(id) &
                        c.userId.equals(me) &
                        c.journeyId.equals(journey),
                  ))
                  .getSingleOrNull();
          final group =
              await (db.select(db.journeys)..where(
                    (j) => j.id.equals(journey) & j.kind.equals('group'),
                  ))
                  .getSingleOrNull();
          if (row == null || group == null) return WithdrawResult.unavailable;
          if (row.uploaded) return WithdrawResult.sent;
          final uploads =
              await (db.select(db.uploadQueue)..where(
                    (q) =>
                        q.entityKey.equals(key) &
                        q.kind.equals(OutboxKind.upsertCheckIn.wire),
                  ))
                  .get();
          if (uploads.isEmpty) return WithdrawResult.unavailable;
          final payloads = uploads
              .map((q) => jsonDecode(q.payload) as Map)
              .toList();
          if (payloads.any((p) => p['id'] != id)) {
            return WithdrawResult.unavailable;
          }
          if (payloads.any((p) => p['publicationStarted'] != false)) {
            // Includes older queue entries with no publication checkpoint.
            try {
              checkSession();
              final remote = await ctx.requireRemote().select(
                'check_ins',
                eq: {'id': id, 'journey_id': journey, 'user_id': me},
                limit: 1,
              );
              if (remote.isNotEmpty) return WithdrawResult.sent;
            } on OurneyException {
              return WithdrawResult.unconfirmed;
            }
          }
          if (uploads.every((q) => q.dead)) return WithdrawResult.failed;
          checkSession();
          if (keep != null) {
            undoDraft = await keep(
              checkInFromRow(
                row,
                localPhotoFile: ctx.files.fileFor(row.photoPath).path,
              ),
            );
          }
          await queue.cancel(
            key,
            kind: OutboxKind.upsertCheckIn,
            includeDead: true,
          );
          await queue.cancel(
            reactionKey(id),
            kind: OutboxKind.react,
            includeDead: true,
          );
          await db.forgetMilestonePhotos([id]);
          await (db.delete(
            db.reactions,
          )..where((r) => r.checkInId.equals(id))).go();
          await (db.delete(db.checkIns)..where((c) => c.id.equals(id))).go();
          paths = [row.photoPath, row.thumbPath, ?row.partnerPhotoPath];
          // The binary upload precedes publication. A prior attempt may have
          // left private objects in storage even when there is no visible row.
          await queue.enqueue(OutboxKind.deleteMedia, '$key:withdrawn', {
            'paths': paths,
          });
          checkSession();
          return WithdrawResult.withdrawn;
        });
      } on Object {
        undoDraft?.call();
        rethrow;
      }
      if (result == WithdrawResult.withdrawn) {
        try {
          await ctx.files.delete(paths);
        } on FileSystemException catch (error) {
          debugPrint('withdraw: removing local media failed: $error');
        }
        ctx.sync?.notifyChanged();
      }
      return result;
    });
  }
}
