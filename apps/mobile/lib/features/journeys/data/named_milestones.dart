import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../data/data_providers.dart';
import '../../../data/db/app_database.dart';

typedef MilestoneScope = ({String memberId, String journeyId});

class NamedMilestone {
  const NamedMilestone({
    required this.id,
    required this.name,
    required this.photoIds,
  });

  final String id;
  final String name;
  final Set<String> photoIds;
}

final milestoneStoreProvider = Provider<MilestoneStore>(
  (ref) => MilestoneStore(ref.watch(dataEnvironmentProvider).db),
);

final namedMilestonesProvider = StreamProvider.autoDispose
    .family<List<NamedMilestone>, MilestoneScope>(
      (ref, scope) => ref.watch(milestoneStoreProvider).watch(scope),
    );

class MilestoneStore {
  MilestoneStore(this._db);

  final AppDatabase _db;

  Expression<bool> _inScope(MilestoneScope scope) {
    final table = _db.journeyMilestones;
    return table.journeyId.equals(scope.journeyId) &
        table.memberId.equals(scope.memberId);
  }

  /// One snapshot includes empty milestones and every committed assignment.
  Stream<List<NamedMilestone>> watch(MilestoneScope scope) {
    final milestones = _db.journeyMilestones;
    final photos = _db.milestonePhotos;
    final query =
        _db.select(milestones).join([
            leftOuterJoin(photos, photos.milestoneId.equalsExp(milestones.id)),
          ])
          ..where(_inScope(scope))
          ..orderBy([OrderingTerm.asc(milestones.rowId)]);
    return query.watch().map((rows) {
      final groups = rows.groupListsBy((row) => row.readTable(milestones));
      return List<NamedMilestone>.unmodifiable([
        for (final group in groups.entries)
          NamedMilestone(
            id: group.key.id,
            name: group.key.name,
            photoIds: Set.unmodifiable(
              group.value
                  .map((row) => row.readTableOrNull(photos)?.photoId)
                  .nonNulls,
            ),
          ),
      ]);
    });
  }

  String _name(String input) {
    final name = input.trim();
    if (name.isEmpty) throw ArgumentError.value(input, 'name');
    return name;
  }

  Future<String> create(MilestoneScope scope, String name, {String? photoId}) =>
      _db.transaction(() async {
        final id = const Uuid().v4();
        await _db
            .into(_db.journeyMilestones)
            .insert(
              JourneyMilestonesCompanion.insert(
                id: id,
                journeyId: scope.journeyId,
                memberId: scope.memberId,
                name: _name(name),
              ),
            );
        if (photoId != null) {
          await adjustPhotos(scope, id, add: {photoId}, remove: {});
        }
        return id;
      });

  Future<void> rename(MilestoneScope scope, String id, String name) async {
    final updated =
        await (_db.update(_db.journeyMilestones)
              ..where((t) => _inScope(scope) & t.id.equals(id)))
            .write(JourneyMilestonesCompanion(name: Value(_name(name))));
    if (updated == 0) throw StateError('Milestone unavailable');
  }

  /// Applies a delta to the latest set. Removal wins for overlapping IDs.
  Future<void> adjustPhotos(
    MilestoneScope scope,
    String id, {
    required Set<String> add,
    required Set<String> remove,
  }) {
    final additions = add.difference(remove).toList();
    final removals = remove.toList();
    return _db.transaction(() async {
      final milestone = await (_db.select(
        _db.journeyMilestones,
      )..where((t) => _inScope(scope) & t.id.equals(id))).getSingleOrNull();
      if (milestone == null) throw StateError('Milestone unavailable');

      // Bound each IN clause below SQLite's host parameter limit.
      final checkIns = _db.checkIns;
      for (final ids in additions.slices(500)) {
        // Uncached IDs can be visible through the current group roster.
        final foreign =
            await (_db.selectOnly(checkIns)
                  ..addColumns([checkIns.id])
                  ..where(
                    checkIns.journeyId.equals(scope.journeyId).not() &
                        checkIns.id.isIn(ids),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (foreign != null) throw StateError('Photo unavailable');
      }
      await _db.batch((batch) {
        final photos = _db.milestonePhotos;
        for (final ids in removals.slices(500)) {
          batch.deleteWhere(
            photos,
            (t) => t.milestoneId.equals(id) & t.photoId.isIn(ids),
          );
        }
        batch.insertAll(photos, [
          for (final photo in additions)
            MilestonePhotosCompanion.insert(milestoneId: id, photoId: photo),
        ], mode: InsertMode.insertOrIgnore);
      });
    });
  }
}
