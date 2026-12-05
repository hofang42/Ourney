import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/data_providers.dart';
import '../../../data/db/app_database.dart';

typedef PhotoPinScope = ({String photoId, String journeyId, String memberId});

final photoPinStoreProvider = Provider(
  (ref) => PhotoPinStore(ref.watch(dataEnvironmentProvider).db),
);
final photoPinProvider = StreamProvider.autoDispose
    .family<PhotoPinRow?, PhotoPinScope>(
      (ref, scope) => ref.watch(photoPinStoreProvider).watch(scope),
    );

class PhotoPinStore {
  PhotoPinStore(this.db);
  final AppDatabase db;

  JoinedSelectStatement<HasResultSet, dynamic> _ownedPhoto(
    PhotoPinScope scope,
  ) {
    final c = db.checkIns;
    final m = db.memberships;
    return db.select(c).join([
      innerJoin(
        m,
        m.userId.equalsExp(c.userId) & m.journeyId.equalsExp(c.journeyId),
      ),
      leftOuterJoin(db.photoPins, db.photoPins.photoId.equalsExp(c.id)),
    ])..where(
      c.id.equals(scope.photoId) &
          c.userId.equals(scope.memberId) &
          c.journeyId.equals(scope.journeyId) &
          c.moderated.equals(false) &
          m.status.equals('active'),
    );
  }

  Stream<PhotoPinRow?> watch(PhotoPinScope scope) =>
      _ownedPhoto(scope)
          .watchSingleOrNull()
          .map((row) => row?.readTableOrNull(db.photoPins));

  Future<void> write(PhotoPinScope scope, PhotoPinRow? pin) =>
      db.transaction(() async {
        if (await _ownedPhoto(scope).getSingleOrNull() == null) {
          throw StateError('Photo unavailable');
        }
        if (pin == null) {
          await (db.delete(
            db.photoPins,
          )..where((t) => t.photoId.equals(scope.photoId))).go();
          return;
        }
        if (pin.photoId != scope.photoId ||
            pin.label.trim().isEmpty ||
            !pin.x.isFinite ||
            !pin.y.isFinite ||
            pin.x < 0 ||
            pin.x > 1 ||
            pin.y < 0 ||
            pin.y > 1) {
          throw ArgumentError('Invalid photo pin');
        }
        await db
            .into(db.photoPins)
            .insertOnConflictUpdate(pin.copyWith(label: pin.label.trim()));
      });
}
