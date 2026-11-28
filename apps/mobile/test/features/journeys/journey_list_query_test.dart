import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/journeys/domain/journey_list_query.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

JourneyListEntry _e(
  String id,
  String title, {
  String type = 'custom',
  String? label,
  LocalDate? last,
  LocalDate start = const LocalDate(2026, 10, 1),
  bool? done = false,
  int? left,
}) => JourneyListEntry(
  journey: testJourney(id: id, title: title, startDate: start),
  typeId: type,
  typeLabel: label ?? type,
  lastActivity: last ?? start,
  todayDone: done,
  daysLeft: left,
);

List<String> _ids(List<JourneyListEntry> es) => [
  for (final e in es) e.journey.id,
];

void main() {
  group('journeyMatchesText', () {
    final e = _e('a', 'Đọc 10 trang mỗi ngày', label: 'Tự đặt');

    test('ignores case and Vietnamese diacritics', () {
      expect(journeyMatchesText(e, 'doc'), isTrue);
      expect(journeyMatchesText(e, 'ĐỌC'), isTrue);
      expect(journeyMatchesText(e, 'moi ngay'), isTrue);
    });

    test('needs every word, in the title or the type name', () {
      expect(journeyMatchesText(e, 'trang tu dat'), isTrue);
      expect(journeyMatchesText(e, 'trang yoga'), isFalse);
    });

    test('blank text matches everything', () {
      expect(journeyMatchesText(e, '   '), isTrue);
    });
  });

  group('applyJourneyListQuery', () {
    final entries = [
      _e('done-old', 'Bơi', last: const LocalDate(2026, 10, 10), done: true),
      _e('open', 'Ăn sạch', last: const LocalDate(2026, 10, 15), left: 20),
      _e(
        'soon',
        'Chạy',
        type: 'workout',
        last: const LocalDate(2026, 10, 12),
        left: 2,
      ),
      _e('unknown', 'Đà Lạt', type: 'trip', done: null, left: 5),
      _e('done-new', 'An yên', last: const LocalDate(2026, 10, 16), done: true),
    ];

    test('puts journeys without today\'s check-in first', () {
      final s = applyJourneyListQuery(entries, const JourneyListQuery());
      expect(_ids(s.pending), ['open', 'soon', 'unknown']);
      expect(_ids(s.done), ['done-new', 'done-old']);
      expect(s.length, 5);
    });

    test('sorts each group by ending soon, open-ended last', () {
      final withOpen = [...entries, _e('forever', 'Zen')];
      final s = applyJourneyListQuery(
        withOpen,
        const JourneyListQuery(sort: JourneySort.endingSoon),
      );
      expect(_ids(s.pending), ['soon', 'unknown', 'open', 'forever']);
    });

    test('sorts by name with diacritics folded', () {
      final s = applyJourneyListQuery(
        entries,
        const JourneyListQuery(sort: JourneySort.name),
      );
      expect(_ids(s.pending), ['open', 'soon', 'unknown']);
      expect(_ids(s.done), ['done-new', 'done-old']);
    });

    test('filters by type and by text together', () {
      final byType = applyJourneyListQuery(
        entries,
        const JourneyListQuery(typeId: 'workout'),
      );
      expect(_ids(byType.pending), ['soon']);
      expect(byType.done, isEmpty);

      final both = applyJourneyListQuery(
        entries,
        const JourneyListQuery(typeId: 'workout', text: 'bơi'),
      );
      expect(both.isEmpty, isTrue);
    });

    test('recent breaks ties by the newer start date', () {
      final s = applyJourneyListQuery([
        _e(
          'a',
          'A',
          start: const LocalDate(2026, 9, 1),
          last: const LocalDate(2026, 10, 1),
        ),
        _e(
          'b',
          'B',
          start: const LocalDate(2026, 9, 20),
          last: const LocalDate(2026, 10, 1),
        ),
      ], const JourneyListQuery());
      expect(_ids(s.pending), ['b', 'a']);
    });
  });

  group('JourneyListQuery', () {
    test('isFiltering and cleared keep the sort', () {
      const q = JourneyListQuery(
        text: 'x',
        typeId: 'trip',
        sort: JourneySort.name,
      );
      expect(q.isFiltering, isTrue);
      expect(q.cleared().isFiltering, isFalse);
      expect(q.cleared().sort, JourneySort.name);
      expect(const JourneyListQuery(text: '  ').isFiltering, isFalse);
      expect(q.copyWith(typeId: () => null).typeId, isNull);
      expect(q.copyWith(text: 'y').typeId, 'trip');
    });
  });

  test('journeysWithSharedTitle ignores case, spaces and diacritics', () {
    final ids = journeysWithSharedTitle([
      testJourney(id: 'a', title: 'Daily English'),
      testJourney(id: 'b', title: ' daily  english '),
      testJourney(id: 'c', title: 'Đọc sách'),
      testJourney(id: 'd', title: 'Doc sach'),
      testJourney(id: 'e', title: 'Weight loss'),
    ]);
    expect(ids, {'a', 'b', 'c', 'd'});
  });

  test('journeyTypesPresent keeps the given order', () {
    expect(
      journeyTypesPresent(
        [
          _e('a', 'A', type: 'trip'),
          _e('b', 'B', type: 'weight'),
          _e('c', 'C', type: 'trip'),
        ],
        const ['weight', 'study', 'trip'],
      ),
      ['weight', 'trip'],
    );
  });
}
