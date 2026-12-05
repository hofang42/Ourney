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
    groups[id] = NamedMilestone(
      id: id,
      name: name,
      photoIds: {?photoId},
    );
    changes.add(null);
    return id;
  }

  @override
  Future<void> rename(MilestoneScope scope, String id, String name) async {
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
      expect(h.location, JourneysPaths.day(j.id, testToday, photoId: later.id));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await _tap(t, find.text('Đổi tên mốc'));
      await t.enterText(find.byType(TextField), 'Điện nước tầng trệt');
      await _tap(t, find.text('Lưu'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'dien nuoc');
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
