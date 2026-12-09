import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/data/named_milestones.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

class _MemoryStore extends Fake implements MilestoneStore {
  Completer<void>? renameGate;
  final renameCalls = <String>[];
  final groups = <String, NamedMilestone>{};
  final changes = StreamController<void>.broadcast();

  @override
  Stream<List<NamedMilestone>> watch(MilestoneScope scope) async* {
    yield groups.values.toList();
    yield* changes.stream.map((_) => groups.values.toList());
  }

  @override
  Future<String> create(
    MilestoneScope scope,
    String name, {
    String? photoId,
  }) async {
    final id = 'm${groups.length}';
    groups[id] = NamedMilestone(id: id, name: name, photoIds: {?photoId});
    changes.add(null);
    return id;
  }

  @override
  Future<void> rename(MilestoneScope scope, String id, String name) async {
    renameCalls.add(name);
    if (renameGate case final gate?) await gate.future;
    groups[id] = NamedMilestone(
      id: id,
      name: name,
      photoIds: groups[id]!.photoIds,
    );
    changes.add(null);
  }

  @override
  Future<void> adjustPhotos(
    MilestoneScope scope,
    String id, {
    required Set<String> add,
    required Set<String> remove,
  }) async {
    final old = groups[id]!;
    groups[id] = NamedMilestone(
      id: id,
      name: old.name,
      photoIds: {...old.photoIds, ...add}..removeAll(remove),
    );
    changes.add(null);
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));
Future<void> _tap(WidgetTester t, Finder target) async {
  await Scrollable.ensureVisible(t.element(target), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'rename keeps the submitted name until the write finishes and allows retry',
    (t) async {
      final j = testJourney();
      final scope = (journeyId: j.id, memberId: j.ownerId);
      final store = _MemoryStore();
      addTearDown(store.changes.close);
      final id = await store.create(scope, 'Original');
      await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([]),
        extraOverrides: [milestoneStoreProvider.overrideWithValue(store)],
        location: JourneysPaths.milestones(j.id, id),
      );
      final rename = find.text('Đổi tên mốc');
      final field = find.byType(TextField);
      await _tap(t, rename);
      await t.enterText(field, 'Room A');
      await t.pumpAndSettle();
      store.renameGate = Completer<void>();
      await t.tap(find.text('Lưu'));
      await t.pump();
      expect(store.renameCalls, ['Room A']);
      expect(t.widget<TextField>(field).enabled, isFalse);
      expect(t.widget<TextField>(field).controller!.text, 'Room A');
      store.renameGate!.completeError(StateError('write failed'));
      await t.pumpAndSettle();
      expect(store.groups[id]!.name, 'Original');
      expect(t.widget<TextField>(field).enabled, isTrue);
      expect(t.widget<TextField>(field).controller!.text, 'Room A');
      store.renameGate = Completer<void>();
      await t.enterText(field, 'Room B');
      await t.pumpAndSettle();
      await t.tap(find.text('Lưu'));
      await t.pump();
      expect(t.widget<TextField>(field).enabled, isFalse);
      store.renameGate!.complete();
      await t.pumpAndSettle();
      expect(store.renameCalls, ['Room A', 'Room B']);
      expect(store.groups[id]!.name, 'Room B');
      expect(field, findsNothing);
      await _tap(t, rename);
      expect(t.widget<TextField>(field).controller!.text, 'Room B');
    },
  );

  testWidgets('show which milestones already contain the open photo', (
    t,
  ) async {
    final j = testJourney();
    final pipe = testCheckIn(j.id, testToday, hour: 8);
    final tile = testCheckIn(j.id, testToday, hour: 9);
    final scope = (journeyId: j.id, memberId: j.ownerId);
    final store = _MemoryStore();
    addTearDown(store.changes.close);
    final upstairs = await store.create(scope, 'WC tầng hai', photoId: pipe.id);
    final downstairs = await store.create(
      scope,
      'WC tầng một',
      photoId: tile.id,
    );
    final day = JourneysPaths.day(j.id, testToday, photoId: pipe.id);
    final h = await pumpJourneys(
      t,
      journeys: FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      ),
      checkIns: FakeCheckInRepository([pipe, tile]),
      location: day,
      extraOverrides: [milestoneStoreProvider.overrideWithValue(store)],
    );
    await _tap(t, _key('day-add-milestone'));
    final existing = _key('milestone-$upstairs');
    final available = _key('milestone-$downstairs');
    final marker = find.textContaining('Đã có ảnh này');
    expect(find.descendant(of: existing, matching: marker), findsOneWidget);
    expect(find.descendant(of: available, matching: marker), findsNothing);
    final status = t.getSemantics(existing).getSemanticsData();
    expect(status.label, contains('WC tầng hai'));
    expect(status.label, contains('1 ảnh'));
    expect(status.label, contains('Đã có ảnh này'));
    expect(status.hasAction(SemanticsAction.tap), isFalse);
    expect(
      t
          .getSemantics(available)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    await _tap(t, existing);
    expect(available, findsOneWidget);
    await _tap(t, available);
    expect(h.location, day);
    expect(store.groups[upstairs]!.photoIds, {pipe.id});
    expect(store.groups[downstairs]!.photoIds, {pipe.id, tile.id});
    await _tap(t, _key('day-add-milestone'));
    expect(marker, findsNWidgets(2));
    await h.go(t, JourneysPaths.milestones(j.id));
    expect(marker, findsNothing);
    await _tap(t, existing);
    expect(_key('milestone-photo-${pipe.id}'), findsOneWidget);
  });

  testWidgets(
    'milestone navigation skips unrelated dates and visits each selected photo',
    (tester) async {
      final j = testJourney();
      final a = testCheckIn(j.id, testToday.addDays(-150));
      final otherVisits = [
        for (var visit = 1; visit <= 22; visit++)
          testCheckIn(j.id, a.localDate.addDays(visit * 6)),
      ];
      final b = testCheckIn(j.id, testToday, hour: 7);
      final c = testCheckIn(j.id, testToday, hour: 8);
      final store = _MemoryStore();
      addTearDown(store.changes.close);
      final scope = (journeyId: j.id, memberId: j.ownerId);
      final group = await store.create(scope, 'Đường nước bếp');
      await store.adjustPhotos(
        scope,
        group,
        add: {a.id, b.id, c.id},
        remove: {},
      );
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([a, ...otherVisits, b, c]),
        location: JourneysPaths.milestones(j.id, group),
        extraOverrides: [milestoneStoreProvider.overrideWithValue(store)],
      );
      String current() =>
          tester.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id;
      await _tap(tester, _key('milestone-photo-${a.id}'));
      expect(
        find.descendant(
          of: _key('journey-day-viewer'),
          matching: find.text('Đường nước bếp'),
        ),
        findsOneWidget,
      );
      await _tap(tester, _key('day-next'));
      expect(current(), b.id);
      await _tap(tester, _key('day-next'));
      expect(current(), c.id);
      await _tap(tester, _key('day-previous'));
      expect(current(), b.id);
      await store.adjustPhotos(scope, group, add: {}, remove: {b.id});
      await tester.pumpAndSettle();
      expect(_key('day-target-unavailable'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(h.location, JourneysPaths.milestones(j.id, group));
      expect(_key('milestone-photo-${b.id}'), findsNothing);
    },
  );
  testWidgets(
    'name, assign across visits, find by name, open exact photo and unlink',
    (t) async {
      final j = testJourney(
        startDate: testToday.addDays(-180),
        durationDays: 200,
      );
      final early = testCheckIn(
        j.id,
        testToday.addDays(-150),
        caption: 'Đầu ống',
      );
      final later = testCheckIn(j.id, testToday, caption: 'Đã đi dây');
      final sibling = testCheckIn(j.id, testToday, hour: 8, caption: 'Ảnh bếp');
      final photos = FakeCheckInRepository([sibling, early, later]);
      final store = _MemoryStore();
      addTearDown(store.changes.close);
      final h = await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: photos,
        extraOverrides: [milestoneStoreProvider.overrideWithValue(store)],
        location: JourneysPaths.home(j.id),
      );
      t.view.physicalSize = const Size(320, 780);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await _tap(t, _key('journey-more'));
      await _tap(t, _key('journey-action-milestones'));
      expect(find.text('Chưa có mốc nào.'), findsOneWidget);
      await _tap(t, find.text('Tạo mốc'));
      await t.enterText(find.byType(TextField), 'Đi điện');
      await _tap(t, find.text('Lưu'));
      expect(find.text('Mốc này chưa có ảnh.'), findsOneWidget);
      await _tap(t, find.text('Chọn ảnh'));
      final earlyRow = _key('milestone-photo-${early.id}');
      final laterRow = _key('milestone-photo-${later.id}');
      expect(h.location, '${JourneysPaths.milestones(j.id, 'm0')}/photos');
      if (earlyRow.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          earlyRow,
          220,
          scrollable: find.byType(Scrollable).last,
          maxScrolls: 10,
        );
      }
      await _tap(t, earlyRow);
      await _tap(t, laterRow);
      final semantics = t.getSemantics(laterRow);
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      expect(semantics.label, contains('Đã đi dây'));
      expect(find.text('Lưu').hitTestable(), findsOneWidget);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await _tap(t, find.text('Lưu'));
      expect(store.groups['m0']!.photoIds, {early.id, later.id});
      expect(_key('milestone-photo-${sibling.id}'), findsNothing);
      expect(t.getTopLeft(earlyRow).dy, lessThan(t.getTopLeft(laterRow).dy));
      await _tap(t, laterRow);
      expect(
        h.location,
        JourneysPaths.day(
          j.id,
          testToday,
          photoId: later.id,
          milestoneId: 'm0',
        ),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await _tap(t, find.text('Đổi tên mốc'));
      await t.enterText(
        find.byType(TextField),
        'Điện nước ta\u0302\u0300ng trệt',
      );
      await _tap(t, find.text('Lưu'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      // A keyboard or pasted name can use combining Vietnamese marks.
      await t.enterText(
        find.byType(TextField),
        'đie\u0323\u0302n nu\u031bo\u031b\u0301c',
      );
      await t.pumpAndSettle();
      expect(_key('milestone-m0'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'tang  dien');
      await t.pumpAndSettle();
      await _tap(t, _key('milestone-m0'));
      await _tap(t, find.text('Chọn ảnh'));
      await _tap(t, laterRow);
      await _tap(t, find.text('Lưu'));
      expect(store.groups['m0']!.photoIds, {early.id});
      photos.replaceAll([later, sibling]);
      await t.pumpAndSettle();
      expect(find.text('Mốc này chưa có ảnh.'), findsOneWidget);
      expect(
        (await h.container.read(myCheckInsProvider(j.id).future))
            .map((p) => p.id),
        contains(later.id),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'inspect an unselected milestone photo without changing pending choices',
    (t) async {
      final j = testJourney();
      final photos = [
        for (var n = 0; n < 12; n++) testCheckIn(j.id, testToday, hour: n),
      ];
      final store = _MemoryStore();
      addTearDown(store.changes.close);
      final group = await store.create((
        journeyId: j.id,
        memberId: j.ownerId,
      ), 'WC tầng hai');
      final picker = '${JourneysPaths.milestones(j.id, group)}/photos';
      final h = await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository(photos),
        extraOverrides: [milestoneStoreProvider.overrideWithValue(store)],
        location: picker,
      );
      t.view.physicalSize = const Size(320, 780);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      final selected = photos.last;
      final inspected = photos.first;
      await _tap(t, _key('milestone-photo-${selected.id}'));
      final row = _key('milestone-photo-${inspected.id}');
      await t.scrollUntilVisible(
        row,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.ensureVisible(row);
      await t.pumpAndSettle();
      final preview = _key('milestone-preview-${inspected.id}');
      expect(preview, findsOneWidget);
      expect(t.getSemantics(preview).label, contains('Xem ảnh'));
      expect(t.getSemantics(preview).label, contains('Ảnh 1 trong số 12'));
      final position = t
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position;
      await t.ensureVisible(preview);
      await t.pumpAndSettle();
      final offset = position.pixels;
      await t.tap(preview);
      await t.pumpAndSettle();
      expect(
        t.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id,
        inspected.id,
      );
      expect(store.groups[group]!.photoIds, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(h.location, picker);
      expect(position.pixels, closeTo(offset, 1));
      await _tap(t, find.text('Lưu'));
      expect(store.groups[group]!.photoIds, {selected.id});
    },
  );

  testWidgets(
    'newly saved photo opens exact milestone assignment; revoke hides names and rows',
    (t) async {
      final j = testJourney();
      final photo = testCheckIn(j.id, testToday, caption: 'Photo just saved');
      final member = testMembership(j);
      final store = _MemoryStore();
      addTearDown(store.changes.close);
      await store.create((
        memberId: member.userId,
        journeyId: j.id,
      ), 'Kitchen plumbing');
      final access = Completer<Membership?>();
      var refresh = false;
      final h = await pumpJourneys(
        t,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: member},
        ),
        checkIns: FakeCheckInRepository([photo]),
        location: JourneysPaths.day(j.id, testToday, photoId: photo.id),
        extraOverrides: [
          milestoneStoreProvider.overrideWithValue(store),
          myMembershipProvider(j.id).overrideWith(
            (_) => refresh ? access.future.asStream() : Stream.value(member),
          ),
        ],
      );
      await _tap(t, _key('day-add-milestone'));
      await _tap(t, _key('milestone-m0'));
      expect(store.groups['m0']!.photoIds, {photo.id});
      expect(
        t.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id,
        photo.id,
      );
      await h.go(t, JourneysPaths.milestones(j.id, 'm0'));
      expect(find.text('Photo just saved'), findsOneWidget);
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(photo.id);
      await t.pumpAndSettle();
      expect(find.text('Photo just saved'), findsNothing);
      expect(find.text('No photos in this milestone yet.'), findsOneWidget);
      refresh = true;
      h.container.invalidate(myMembershipProvider(j.id));
      await t.pump();
      await t.pump();
      expect(find.text('Kitchen plumbing'), findsNothing);
      expect(find.text('No photos in this milestone yet.'), findsNothing);
      access.complete(null);
      await t.pumpAndSettle();
      expect(
        find.textContaining('view photos from this journey'),
        findsOneWidget,
      );
      expect(find.text('Kitchen plumbing'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
