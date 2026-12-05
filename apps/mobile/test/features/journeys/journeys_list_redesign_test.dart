import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

/// One running journey of the hub list fixture.
typedef _J = ({
  String id,
  String title,
  TemplateId template,
  int day,
  bool done,
  JourneyKind kind,
});

_J _j(
  String id,
  String title, {
  TemplateId template = TemplateId.custom,
  int day = 5,
  bool done = false,
  JourneyKind kind = JourneyKind.solo,
}) => (
  id: id,
  title: title,
  template: template,
  day: day,
  done: done,
  kind: kind,
);

Future<JourneysHarness> _pumpHub(
  WidgetTester tester,
  List<_J> fx, {
  Locale locale = const Locale('vi'),
}) async {
  final js = [
    for (final f in fx)
      testJourney(
        id: f.id,
        title: f.title,
        templateId: f.template,
        kind: f.kind,
        startDate: testToday.addDays(-(f.day - 1)),
        durationDays: 30,
      ),
  ];
  final harness = await pumpJourneys(
    tester,
    locale: locale,
    journeys: FakeJourneyRepository(
      journeys: js,
      memberships: {for (final j in js) j.id: testMembership(j)},
    ),
    checkIns: FakeCheckInRepository([
      for (final f in fx) ...[
        testCheckIn(f.id, testToday.addDays(-1)),
        if (f.done) testCheckIn(f.id, testToday),
      ],
    ]),
  );
  // Query tests inspect every row of both groups together, so the view holds
  // 14 strip rows plus the find tools. The lazy-build test uses enough rows
  // to extend past this viewport and its cache extent.
  tester.view.physicalSize = const Size(420, 3600);
  await tester.pump();
  return harness;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _row(String id) => find.byKey(ValueKey('journey-card-$id'));

double _y(WidgetTester tester, String id) => tester.getTopLeft(_row(id)).dy;

final _twelve = [
  _j('w1', 'Chạy bộ sáng', template: TemplateId.workout30, done: true),
  _j('w2', 'Gym với hội', template: TemplateId.workout30),
  _j('s1', 'Daily English', template: TemplateId.englishDaily),
  _j('s2', 'IELTS 7.0', template: TemplateId.englishDaily, done: true),
  _j('t1', 'Đà Lạt tháng 10', template: TemplateId.travel),
  _j('l1', 'Ăn sạch 30 ngày', template: TemplateId.weightLoss),
  _j('c1', 'Đọc 10 trang', day: 9),
  _j('c2', 'Cây sen đá', done: true),
  _j('c3', 'Thiền 5 phút'),
  _j('c4', 'Viết nhật ký', done: true),
  _j('c5', 'Uống đủ nước'),
  _j('c6', 'Ngủ trước 23h'),
];

void main() {
  testWidgets('offscreen rows build when scrolled into view', (tester) async {
    await _pumpHub(tester, [
      for (var i = 10; i < 40; i++) _j('row-$i', 'Hành trình $i'),
    ]);
    expect(_row('row-10'), findsOneWidget);
    expect(_row('row-39'), findsNothing);

    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('journeys-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      _row('row-39'),
      500,
      scrollable: scrollable,
    );
    expect(_row('row-39'), findsOneWidget);
    // The new-journey card still follows the last row.
    final newCard = find.byKey(const ValueKey('journeys-new-card'));
    await tester.scrollUntilVisible(newCard, 300, scrollable: scrollable);
    expect(newCard, findsOneWidget);
    expect(
      tester.getTopLeft(newCard).dy,
      greaterThan(tester.getBottomLeft(_row('row-39')).dy),
    );
  });

  testWidgets('rows that still need today come first, done ones after', (
    tester,
  ) async {
    await _pumpHub(tester, [
      _j('a', 'Sáng nay đã chụp', done: true),
      _j('b', 'Chưa chụp 1'),
      _j('c', 'Chưa chụp 2'),
    ]);

    expect(find.byKey(const ValueKey('journeys-group-pending')), findsOne);
    expect(find.text('Cần check-in hôm nay · 2'), findsOneWidget);
    expect(find.text('Đã xong hôm nay · 1'), findsOneWidget);
    expect(_y(tester, 'b'), lessThan(_y(tester, 'a')));
    expect(_y(tester, 'c'), lessThan(_y(tester, 'a')));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('journeys-group-done'))).dy,
      lessThan(_y(tester, 'a')),
    );
    // Done rows carry a check, not a snap button.
    expect(
      find.descendant(
        of: _row('a'),
        matching: find.byKey(const ValueKey('journey-strip-row-done')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('hub-row-a')),
        matching: find.byKey(const ValueKey('journey-strip-row-snap')),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('hub-row-b')),
        matching: find.byKey(const ValueKey('journey-strip-row-snap')),
      ),
      findsOneWidget,
    );
    final snap = tester.getSize(
      find.descendant(
        of: find.byKey(const ValueKey('hub-row-b')),
        matching: find.byKey(const ValueKey('journey-strip-row-snap')),
      ),
    );
    expect(snap.width, greaterThanOrEqualTo(48));
    expect(snap.height, greaterThanOrEqualTo(48));
    // Under five journeys there is nothing to search.
    expect(find.byKey(const ValueKey('journeys-list-search')), findsNothing);
  });

  testWidgets('a single group has no group headings', (tester) async {
    await _pumpHub(tester, [_j('a', 'Một'), _j('b', 'Hai')]);
    expect(find.byKey(const ValueKey('journeys-group-pending')), findsNothing);
    expect(find.byKey(const ValueKey('journeys-group-done')), findsNothing);
  });

  testWidgets('a journey with no check-ins hides the zero streak', (
    tester,
  ) async {
    final journey = testJourney(id: 'new', title: 'Bắt đầu đọc');
    await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [journey],
        memberships: {journey.id: testMembership(journey)},
      ),
      checkIns: FakeCheckInRepository(),
    );
    expect(tester.widget<UiJourneyStripRow>(_row('new')).streak, isNull);
    expect(
      find.byKey(const ValueKey('journey-strip-row-snap')),
      findsOneWidget,
    );
  });

  testWidgets('same-name journeys show type, day and start date', (
    tester,
  ) async {
    await _pumpHub(tester, [
      _j('e1', 'Daily English', template: TemplateId.englishDaily, day: 7),
      _j(
        'e2',
        'Daily English',
        template: TemplateId.englishDaily,
        day: 15,
        kind: JourneyKind.group,
      ),
      _j('w', 'Weight loss', template: TemplateId.weightLoss),
    ]);

    expect(find.text('Học · Ngày 7/30 · Riêng tư'), findsOneWidget);
    expect(find.text('Học · Ngày 15/30 · Nhóm'), findsOneWidget);
    expect(tester.widget<UiJourneyStripRow>(_row('w')).startDateLabel, isNull);
    final label = tester.widget<UiJourneyStripRow>(_row('e1')).semanticLabel;
    expect(label, contains('Daily English, Từ 10/10/2026, Học · Ngày 7/30'));
    final semantics = tester.ensureSemantics();
    try {
      for (final (id, date) in [('e1', '10/10/2026'), ('e2', '2/10/2026')]) {
        final snap = find.descendant(
          of: _row(id),
          matching: find.byKey(const ValueKey('journey-strip-row-snap')),
        );
        expect(
          tester.getSemantics(snap).label,
          'Chụp hôm nay cho Daily English, Từ $date',
        );
      }
    } finally {
      semantics.dispose();
    }
  });

  for (final language in ['vi', 'en']) {
    testWidgets('full start dates on narrow same-name cards in $language', (
      tester,
    ) async {
      const title = 'Nhật ký sửa nhà của gia đình';
      final journeys = [
        for (final year in [2025, 2026])
          testJourney(
            id: 'j$year',
            title: title,
            startDate: LocalDate(year, 10, 7),
            durationDays: null,
          ),
      ];
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: journeys,
          memberships: {for (final j in journeys) j.id: testMembership(j)},
        ),
        locale: Locale(language),
      );
      tester.view.physicalSize = const Size(320, 780);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byKey(const ValueKey('journeys-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      // Visit them in their displayed order so both are reached by forward scrolling.
      for (final j in journeys) {
        final label = language == 'vi'
            ? 'Từ 7/10/${j.startDate.year}'
            : 'Since 10/7/${j.startDate.year}';
        final date = find.descendant(
          of: _row(j.id),
          matching: find.text(label),
        );
        await tester.scrollUntilVisible(date, 180, scrollable: scrollable);
        await tester.pumpAndSettle();
        final paragraph = tester.renderObject<RenderParagraph>(date);
        final lastDigit = paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: label.length - 1,
            extentOffset: label.length,
          ),
        );
        expect(lastDigit, isNotEmpty);
        final bounds = Offset.zero & paragraph.size;
        for (final box in lastDigit) {
          expect(bounds.contains(box.toRect().center), isTrue);
        }
        final row = tester.widget<UiJourneyStripRow>(_row(j.id));
        expect(row.semanticLabel, contains('$title, $label'));
        expect(row.today.label, contains(label));
        final snap = find.descendant(
          of: _row(j.id),
          matching: find.byKey(const ValueKey('journey-strip-row-snap')),
        );
        expect(tester.getRect(date).overlaps(tester.getRect(snap)), isFalse);
        await tester.tap(date);
        await tester.pumpAndSettle();
        expect(h.location, AppRoutes.journey(j.id));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(date, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search folds diacritics and shows the count', (tester) async {
    await _pumpHub(tester, _twelve);
    final search = find.byKey(const ValueKey('journeys-list-search'));
    expect(search, findsOneWidget);

    await tester.enterText(search, 'doc');
    await _frames(tester);
    expect(_row('c1'), findsOneWidget);
    expect(_row('w1'), findsNothing);
    expect(find.text('1 hành trình'), findsOneWidget);

    // Type names are searchable too.
    await tester.enterText(search, 'du lich');
    await _frames(tester);
    expect(_row('t1'), findsOneWidget);
    expect(_row('c1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('journeys-list-search-clear')));
    await _frames(tester);
    expect(_row('w1'), findsOneWidget);
    expect(find.byKey(const ValueKey('journeys-list-count')), findsNothing);
  });

  testWidgets('type chips list present types and filter the rows', (
    tester,
  ) async {
    await _pumpHub(tester, _twelve);
    // Only types present: no couple chip.
    for (final t in ['weight', 'study', 'trip', 'workout', 'custom']) {
      expect(find.byKey(ValueKey('journeys-type-$t')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('journeys-type-couple')), findsNothing);

    final chip = find.byKey(const ValueKey('journeys-type-workout'));
    await tester.ensureVisible(chip);
    await _frames(tester);
    await tester.tap(chip);
    await _frames(tester);
    expect(_row('w1'), findsOneWidget);
    expect(_row('w2'), findsOneWidget);
    expect(_row('s1'), findsNothing);
    // Still grouped: w2 needs today, w1 is done.
    expect(_y(tester, 'w2'), lessThan(_y(tester, 'w1')));
    expect(tester.widget<UiChip>(chip).selected, isTrue);

    // Tapping the selected chip again shows every type.
    await tester.tap(chip);
    await _frames(tester);
    expect(_row('s1'), findsOneWidget);
  });

  testWidgets('no match shows a message and clears in one tap', (tester) async {
    await _pumpHub(tester, _twelve);
    await tester.enterText(
      find.byKey(const ValueKey('journeys-list-search')),
      'yoga',
    );
    await _frames(tester);
    expect(find.text('Không có hành trình nào khớp.'), findsOneWidget);
    expect(find.text('0 hành trình'), findsOneWidget);
    expect(find.byType(UiJourneyStripRow), findsNothing);
    // The new-journey card stays reachable.
    expect(find.byKey(const ValueKey('journeys-new-card')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('journeys-list-clear')));
    await _frames(tester);
    expect(find.byType(UiJourneyStripRow), findsNWidgets(12));
    expect(find.text('yoga'), findsNothing);
  });

  testWidgets('sort by name reorders inside each group', (tester) async {
    await _pumpHub(tester, _twelve);
    await tester.tap(find.byKey(const ValueKey('journeys-sort')));
    await _frames(tester);
    await tester.tap(find.byKey(const ValueKey('journeys-sort-name')));
    await _frames(tester);
    expect(find.text('Tên A-Z'), findsOneWidget);
    // Pending, A-Z: Ăn sạch, Đà Lạt, Daily English (đ folds to d).
    expect(_y(tester, 'l1'), lessThan(_y(tester, 't1')));
    expect(_y(tester, 't1'), lessThan(_y(tester, 's1')));
    // Done group still after every pending row.
    expect(_y(tester, 'c6'), lessThan(_y(tester, 'w1')));
  });

  testWidgets('chosen sort stays visible when five journeys become four', (
    tester,
  ) async {
    final h = await _pumpHub(tester, [
      _j('z', 'Zulu'),
      _j('b', 'Bravo'),
      _j('a', 'Alpha'),
      _j('c', 'Charlie'),
      _j('d', 'Delta'),
    ]);
    await tester.tap(find.byKey(const ValueKey('journeys-sort')));
    await _frames(tester);
    await tester.tap(find.byKey(const ValueKey('journeys-sort-name')));
    await _frames(tester);
    expect(find.byKey(const ValueKey('journeys-sort-recent')), findsNothing);
    await h.journeys.end('d');
    await _frames(tester);
    expect(find.byType(UiJourneyStripRow), findsNWidgets(4));
    final sort = find.byKey(const ValueKey('journeys-sort'));
    expect(tester.widget<UiChip>(sort).label, 'Tên A-Z');
    expect(_y(tester, 'a'), lessThan(_y(tester, 'z')));
    await tester.ensureVisible(sort);
    await _frames(tester);
    await tester.tap(sort);
    await _frames(tester);
    await tester.tap(find.byKey(const ValueKey('journeys-sort-recent')));
    await _frames(tester);
    expect(find.byKey(const ValueKey('journeys-sort')), findsNothing);
  });

  testWidgets('selected type stays clearable after its last journey ends', (
    tester,
  ) async {
    final h = await _pumpHub(tester, [
      _j('w', 'Workout', template: TemplateId.workout30),
      _j('a', 'Alpha'),
      _j('b', 'Bravo'),
      _j('c', 'Charlie'),
      _j('d', 'Delta'),
    ]);
    final chip = find.byKey(const ValueKey('journeys-type-workout'));
    await tester.ensureVisible(chip);
    await _frames(tester);
    await tester.tap(chip);
    await _frames(tester);
    await h.journeys.end('w');
    await _frames(tester);
    expect(tester.widget<UiChip>(chip).selected, isTrue);
    expect(
      find.byKey(const ValueKey('journeys-list-no-match')),
      findsOneWidget,
    );
    await tester.tap(chip);
    await _frames(tester);
    expect(find.byType(UiJourneyStripRow), findsNWidgets(4));
    expect(find.byKey(const ValueKey('journeys-list-search')), findsNothing);
  });

  testWidgets('clear filters preserves the chosen sort', (tester) async {
    await _pumpHub(tester, [
      _j('z', 'Zulu'),
      _j('b', 'Bravo'),
      _j('a', 'Alpha'),
      _j('c', 'Charlie'),
      _j('w', 'Workout', template: TemplateId.workout30),
    ]);
    await tester.tap(find.byKey(const ValueKey('journeys-sort')));
    await _frames(tester);
    await tester.tap(find.byKey(const ValueKey('journeys-sort-name')));
    await _frames(tester);
    final chip = find.byKey(const ValueKey('journeys-type-workout'));
    await tester.ensureVisible(chip);
    await _frames(tester);
    await tester.tap(chip);
    await tester.enterText(
      find.byKey(const ValueKey('journeys-list-search')),
      'no match',
    );
    await _frames(tester);
    await tester.tap(find.byKey(const ValueKey('journeys-list-clear')));
    await _frames(tester);
    expect(find.byType(UiJourneyStripRow), findsNWidgets(5));
    expect(tester.widget<UiChip>(chip).selected, isFalse);
    final search = tester.widget<TextField>(
      find.byKey(const ValueKey('journeys-list-search')),
    );
    expect(search.controller!.text, isEmpty);
    expect(
      tester.widget<UiChip>(find.byKey(const ValueKey('journeys-sort'))).label,
      'Tên A-Z',
    );
    expect(_y(tester, 'a'), lessThan(_y(tester, 'b')));
    expect(_y(tester, 'b'), lessThan(_y(tester, 'c')));
    expect(_y(tester, 'c'), lessThan(_y(tester, 'w')));
    expect(_y(tester, 'w'), lessThan(_y(tester, 'z')));
  });

  for (final b in Brightness.values) {
    testWidgets('360dp at 1.35x does not overflow (${b.name})', (tester) async {
      await _pumpHub(tester, [
        ..._twelve,
        _j('long', 'Một hành trình có cái tên rất dài để thử cắt chữ ệ ữ ấ'),
        _j('long2', 'Một hành trình có cái tên rất dài để thử cắt chữ ệ ữ ấ'),
      ]);
      tester.view.physicalSize = const Size(360, 2400);
      tester.platformDispatcher.platformBrightnessTestValue = b;
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _frames(tester);
      expect(tester.takeException(), isNull);
      final search = find.byKey(const ValueKey('journeys-list-search'));
      await tester.enterText(search, 'mot hanh trinh');
      await _frames(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(UiJourneyStripRow), findsNWidgets(2));
      final row = tester.getRect(_row('long'));
      expect(row.right, lessThanOrEqualTo(360));
    });
  }

  testWidgets('English copy', (tester) async {
    await _pumpHub(tester, _twelve, locale: const Locale('en'));
    expect(find.text('Search journeys'), findsOneWidget);
    expect(find.text('Still to check in · 8'), findsOneWidget);
    expect(find.text('Done today · 4'), findsOneWidget);
    expect(find.textContaining('Study · Day 5 of 30'), findsNWidgets(2));
  });
}
