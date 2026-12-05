import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/features/journeys/data/photo_pin.dart';

import 'data_test_helpers.dart';

void main() {
  test('pin writes require an active membership and a matching own photo, and cascade on deletion', () async {
    final db = memoryDb();
    final pins = PhotoPinStore(db);
    const scope = (memberId: 'me', journeyId: 'j', photoId: 'p');
    const pin = PhotoPinRow(photoId: 'p', x: .25, y: .75, label: ' Valve ');
    await db.customStatement(
      "INSERT INTO memberships(journey_id,user_id,role,status,joined_at) VALUES ('j','me','owner','active',0),('j','peer','member','active',0)",
    );
    await db.customStatement(
      "INSERT INTO check_ins(id,journey_id,user_id,local_date,captured_at,photo_path,thumb_path) VALUES ('p','j','me','2026-01-01',0,'photo','thumb')",
    );
    await pins.write(scope, pin);
    expect(await pins.watch(scope).first, pin.copyWith(label: 'Valve'));
    final bad = pin.copyWith(x: double.nan);
    await expectLater(pins.write(scope, bad), throwsArgumentError);
    for (final other in [
      (memberId: 'peer', journeyId: 'j', photoId: 'p'),
      (memberId: 'me', journeyId: 'other', photoId: 'p'),
    ]) {
      expect(await pins.watch(other).first, isNull);
      await expectLater(pins.write(other, null), throwsStateError);
    }
    await (db.update(db.memberships)..where((m) => m.userId.equals('me')))
        .write(const MembershipsCompanion(status: Value('left')));
    expect(await pins.watch(scope).first, isNull);
    await expectLater(pins.write(scope, pin), throwsStateError);
    await db.customStatement("DELETE FROM check_ins WHERE id='p'");
    expect(await db.select(db.photoPins).get(), isEmpty);
  });
}
