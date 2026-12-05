import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/data/mapping.dart';
import 'package:ourney_core/ourney_core.dart';

import 'data_test_helpers.dart';

void main() {
  test('create_journey params use wire names (never Enum.name)', () {
    final p = createJourneyParams(
      'id1',
      soloDraft(template: TemplateId.weightLoss),
    );
    expect(p['p_template_id'], 'weight_loss');
    expect(p['p_kind'], 'solo');
    expect(p['p_visibility'], 'private');
    expect(p['p_start_date'], '2026-10-10');
    expect(p['p_max_members'], 1);
    expect(
      p.keys,
      containsAll(<String>[
        'p_id',
        'p_kind',
        'p_template_id',
        'p_title',
        'p_emoji',
        'p_metric_name',
        'p_metric_unit',
        'p_hide_metric_default',
        'p_start_date',
        'p_duration_days',
        'p_timezone',
        'p_max_members',
        'p_visibility',
      ]),
    );

    final group = createJourneyParams(
      'id2',
      JourneyDraft(
        kind: JourneyKind.group,
        templateId: TemplateId.workout30,
        title: ' Nhóm ',
        emoji: '💪',
        startDate: const LocalDate(2026, 10, 16),
        timezone: vnZone,
        visibility: JourneyVisibility.private,
      ),
    );
    expect(group['p_template_id'], 'workout_30');
    expect(
      group['p_visibility'],
      'group',
      reason: 'normalised like the server',
    );
    expect(group['p_title'], 'Nhóm');
    expect(group['p_max_members'], maxGroupMembers);
  });

  test('server journey row round-trips through drift', () async {
    final db = memoryDb();
    final row = journeyRow(
      'j1',
      ownerId: 'u1',
      kind: 'group',
      visibility: 'group',
      inviteCode: 'ABCD1234',
    )..['template_id'] = 'english_daily'
      ..['dna'] = {'cadence': 'progress', 'goal': 'ielts'};
    await db.into(db.journeys).insert(journeyFromRemote(row));
    final j = journeyFromRow(await db.select(db.journeys).getSingle());
    expect(j.kind, JourneyKind.group);
    expect(j.templateId, TemplateId.englishDaily);
    expect(j.visibility, JourneyVisibility.group);
    expect(j.startDate, const LocalDate(2026, 10, 10));
    expect(j.endDate, const LocalDate(2026, 11, 8));
    expect(j.inviteCode, 'ABCD1234');
    expect(j.whenProgress, isTrue);
    expect(j.dna?['goal'], 'ielts');
  });

  test('unknown enum wire values are rejected', () {
    final row = journeyRow('j1', ownerId: 'u1')..['template_id'] = 'weightLoss';
    expect(() => journeyFromRemote(row), throwsFormatException);
  });

  test('server journey rows prefer readable URLs and accept legacy rows', () {
    final row = journeyRow('j1', ownerId: 'u1', visibility: 'link')
      ..['public_token'] = 'a' * 40;
    expect(journeyFromRemote(row).publicToken.value, 'a' * 40);
    row['public_slug'] = 'doc-sach-abcdefghijklmnop';
    expect(journeyFromRemote(row).publicToken.value, row['public_slug']);
    row['public_slug'] = null;
    expect(journeyFromRemote(row).publicToken.value, 'a' * 40);
  });

  test('check-in upsert body and numeric metric parsing', () {
    final remote = {
      'id': 'c1',
      'journey_id': 'j1',
      'user_id': 'u1',
      'local_date': '2026-10-16',
      'captured_at': '2026-10-16T02:00:00+00:00',
      'photo_path': checkInPhotoPath('j1', 'u1', 'c1'),
      'thumb_path': checkInThumbPath('j1', 'u1', 'c1'),
      'from_library': true,
      'caption': null,
      'metric_value': '70.5', // numeric may arrive as a string
      'updated_at': '2026-10-16T02:00:01+00:00',
      'deleted_at': null,
    };
    final c = checkInFromRemote(remote);
    expect(
      c.metricValue,
      const Value<double?>.absent(),
      reason: 'metrics come from check_in_metrics (0005)',
    );
    expect(metricFromRemote({'checkin_id': 'c1', 'metric_value': '70.5'}), (
      checkInId: 'c1',
      value: 70.5,
    ), reason: 'numeric may arrive as a string');
    expect(c.uploaded, const Value(true));
    expect(c.capturedAt.value.isUtc, isTrue);

    final row = CheckInRow(
      id: 'c1',
      journeyId: 'j1',
      userId: 'u1',
      localDate: const LocalDate(2026, 10, 16),
      capturedAt: DateTime.utc(2026, 10, 16, 2),
      photoPath: checkInPhotoPath('j1', 'u1', 'c1'),
      thumbPath: checkInThumbPath('j1', 'u1', 'c1'),
      fromLibrary: false,
      moderated: true,
      metricValue: 1,
      extras: '{"dish":"Phở","hearts":4}',
      partnerPhotoPath: checkInPartnerPhotoPath('j1', 'u1', 'c1'),
      uploaded: false,
    );
    final body = checkInToRemote(row);
    expect(checkInFromRow(row).moderated, isTrue);
    expect(c.moderated, const Value(false));
    expect(
      checkInFromRemote({...remote, 'moderated_at': '2026-10-16T02:10:00Z'})
          .moderated,
      const Value(true),
    );
    expect(body.containsKey('moderated_at'), isFalse);
    expect(body.containsKey('extras'), isFalse, reason: 'own table (0011)');
    expect(checkInExtrasToRemote(row), {
      'checkin_id': 'c1',
      'journey_id': 'j1',
      'user_id': 'u1',
      'extras': {'dish': 'Phở', 'hearts': 4},
    });
    expect(
      extrasFromRemote({
        'checkin_id': 'c1',
        'extras': {'km': 5.3},
      }),
      (checkInId: 'c1', extras: '{"km":5.3}'),
    );
    expect(checkInFromRemote(remote).extras, const Value<String>.absent());
    expect(body.containsKey('partner_photo_path'), isFalse);
    expect(
      checkInFromRemote({
        ...remote,
        'partner_photo_path': 'checkins/j1/u1/c1_p.jpg',
      }).partnerPhotoPath,
      const Value('checkins/j1/u1/c1_p.jpg'),
    );
    expect(
      checkInFromRow(row).extras,
      const CheckInExtras(dish: 'Phở', hearts: 4),
    );
    expect(body['captured_at'], '2026-10-16T02:00:00.000Z');
    expect(body['local_date'], '2026-10-16');
    expect(
      body.containsKey('hidden_by_leave'),
      isFalse,
      reason: 'server-managed',
    );
    expect(body.containsKey('uploaded'), isFalse);
    expect(body.containsKey('metric_value'), isFalse, reason: 'H1 (0005)');
    expect(checkInMetricToRemote(row), {
      'checkin_id': 'c1',
      'journey_id': 'j1',
      'user_id': 'u1',
      'metric_value': 1.0,
    });
  });

  test('group_today row -> MemberToday', () {
    final m = memberTodayFromRemote(
      {
        'user_id': 'u2',
        'username': 'lan',
        'display_name': 'Lan',
        'avatar_path': null,
        'role': 'member',
        'checked_in': true,
        'checkin_id': 'c9',
        'thumb_path': checkInThumbPath('j1', 'u2', 'c9'),
        'captured_at': '2026-10-16T02:00:00+00:00',
        'current_streak': 4,
      },
      journeyId: 'j1',
      today: const LocalDate(2026, 10, 16),
    );
    expect(m.role, MemberRole.member);
    expect(m.currentStreak, 4);
    expect(m.checkedIn, isTrue);
    expect(m.todayCheckIn!.photoPath, checkInPhotoPath('j1', 'u2', 'c9'));

    final none = memberTodayFromRemote(
      {
        'user_id': 'u3',
        'display_name': 'X',
        'role': 'owner',
        'checked_in': false,
      },
      journeyId: 'j1',
      today: const LocalDate(2026, 10, 16),
    );
    expect(none.checkedIn, isFalse);
    expect(none.role, MemberRole.owner);
  });

  test('group_today: a check-in the caller reported still counts (L7)', () {
    final m = memberTodayFromRemote(
      {
        'user_id': 'u2',
        'display_name': 'Lan',
        'role': 'member',
        'checked_in': true,
        'checkin_id': null,
        'thumb_path': null,
        'captured_at': null,
      },
      journeyId: 'j1',
      today: const LocalDate(2026, 10, 16),
    );
    expect(m.checkedIn, isTrue);
    expect(m.checkedInHidden, isTrue);
    expect(m.todayCheckIn, isNull);
  });

  test('membership tombstone maps to left', () {
    final m = membershipFromRemote(
      membershipRow('j', 'u')..['deleted_at'] = '2026-10-16T00:00:00+00:00',
    );
    expect(m.status.value, 'left');
  });
}
