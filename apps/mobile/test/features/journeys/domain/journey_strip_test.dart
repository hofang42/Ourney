import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/journeys/domain/journey_progress.dart';
import 'package:ourney/features/journeys/domain/journey_strip.dart';
import 'package:ourney/features/journeys/domain/journey_time.dart';
import 'package:ourney_core/ourney_core.dart';

import '../journeys_fakes.dart';

List<StripDay> _strip(
  Journey journey, {
  Map<LocalDate, CheckIn> checkInsByDate = const {},
  LocalDate today = testToday,
  int pastDays = 6,
}) => recentStripDays(
  journey: journey,
  checkInsByDate: checkInsByDate,
  today: today,
  pastDays: pastDays,
);

void main() {
  test('day 1 has no past days', () {
    final journey = testJourney(startDate: testToday);

    expect(_strip(journey), isEmpty);
  });

  test('day 3 has two days starting on the journey start date', () {
    final start = testToday.addDays(-2);
    final journey = testJourney(startDate: start);
    final earlierDate = start.addDays(-1);

    final days = _strip(
      journey,
      checkInsByDate: {earlierDate: testCheckIn(journey.id, earlierDate)},
    );

    expect(days.map((day) => day.date), [start, testToday.addDays(-1)]);
  });

  test('days without a check-in leave an empty cell between photos', () {
    final journey = testJourney();
    final older = testCheckIn(journey.id, testToday.addDays(-3));
    final newer = testCheckIn(journey.id, testToday.addDays(-1));

    final days = _strip(
      journey,
      checkInsByDate: {newer.localDate: newer, older.localDate: older},
      pastDays: 3,
    );

    expect(days.map((day) => day.state), [
      StripDayState.photo,
      StripDayState.empty,
      StripDayState.photo,
    ]);
    expect(days.map((day) => day.checkIn), [older, null, newer]);
  });

  test('today stays outside the past strip after a check-in', () {
    final journey = testJourney();
    final photo = testCheckIn(journey.id, testToday);

    final days = _strip(journey, checkInsByDate: {testToday: photo});

    expect(days.last.date, testToday.addDays(-1));
    expect(days.map((day) => day.checkIn), everyElement(isNull));
  });

  test('open-ended journeys keep the most recent calendar days', () {
    final journey = testJourney(
      startDate: testToday.addDays(-40),
      durationDays: null,
    );

    final days = _strip(journey, pastDays: 4);

    expect(days.map((day) => day.date), [
      for (var offset = -4; offset < 0; offset++) testToday.addDays(offset),
    ]);
  });

  test('a 23:30 local check-in stays on its own day', () {
    final journey = testJourney();
    // In Ho Chi Minh City, capture and now fall on opposite sides of
    // midnight even though both UTC timestamps fall on October 16.
    final capturedAt = DateTime.utc(2026, 10, 16, 16, 30);
    final photo = CheckIn(
      id: 'late-photo',
      journeyId: journey.id,
      userId: journey.ownerId,
      localDate: journeyLocalDate(journey.timezone, capturedAt),
      capturedAt: capturedAt,
      photoPath: 'late-photo.jpg',
      thumbPath: 'late-photo-thumb.jpg',
    );
    final progress = JourneyProgress.compute(
      journey: journey,
      membership: testMembership(journey),
      checkIns: [photo],
      now: DateTime.utc(2026, 10, 16, 17, 30),
    );

    final days = _strip(
      journey,
      checkInsByDate: progress.checkInsByDate,
      today: progress.today,
    );

    expect(progress.today, testToday.addDays(1));
    expect(days.last.date, testToday);
    expect(days.last.state, StripDayState.photo);
    expect(days.last.checkIn, same(photo));
  });

  test('the requested window is clamped to three through six days', () {
    final journey = testJourney(startDate: testToday.addDays(-10));

    expect(_strip(journey, pastDays: 1), hasLength(3));
    expect(_strip(journey, pastDays: 8), hasLength(6));
  });
}
