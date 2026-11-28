import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/data/group_daily_checkins_provider.dart';
import 'package:ourney/features/journeys/domain/wrapped_story.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/l10n/generated/journeys_localizations.dart';
import 'package:ourney/features/journeys/ui/wrapped/wrapped_cards.dart';
import 'package:ourney/features/journeys/ui/wrapped/wrapped_visuals.dart';
import 'package:ourney/features/share_card/domain/share_card_content.dart';
import 'package:ourney/features/share_card/ui/share_card.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';
import 'wrapped_beats_test.dart'
    show fixtureJourney, fixturePhotos, fixtureCouple, loadFonts, transition;
import 'wrapped_stats_test.dart' show statsFor;

Finder key(String name) => find.byKey(ValueKey(name));
Finder segments() => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      RegExp(r'^wrapped-segment-\d+$')
          .hasMatch((w.key! as ValueKey<String>).value),
);
Future<void> summary(WidgetTester t) async {
  await t.tap(segments().last);
  await transition(t);
}

void main() {
  test(
    'group stats deduplicate people/days, require the full roster, bound dates',
    () {
      final j = fixtureJourney(1);
      final d = j.startDate;
      final photos = [
        testCheckIn(j.id, d),
        testCheckIn(j.id, d, hour: 4),
        testCheckIn(j.id, d, userId: 'u2'),
        testCheckIn(j.id, d.addDays(1)),
        testCheckIn(j.id, d.addDays(2), userId: 'u2'),
        testCheckIn(j.id, d.addDays(-1), userId: 'before'),
        testCheckIn('other', d, userId: 'other'),
        testCheckIn(j.id, d.addDays(8), userId: 'future'),
      ];
      WrappedGroupStats compute(
        Set<String> ids, {
        Iterable<CheckIn>? checkIns,
        Set<String> blocked = const {},
      }) => WrappedGroupStats.compute(
        journey: j,
        lastDay: d.addDays(6),
        checkIns: checkIns ?? photos,
        memberIds: ids,
        blockedIds: blocked,
      );
      expect(compute({'u1', 'u2'}).participants, 2);
      expect(compute({'u1', 'u2'}).togetherDays, 1);
      expect(compute({'u1', 'u2', 'u3'}).togetherDays, 0);
      expect(compute({}).togetherDays, 0);
      // A one-member roster (partial cache) never claims "everyone".
      expect(compute({'u1'}).togetherDays, 0);
      // Only the caller's own rows: one person is not a group count.
      final mine = photos.where((c) => c.userId == 'u1');
      expect(compute({'u1', 'u2'}, checkIns: mine).participants, 0);
      // Blocked members drop out of both counts.
      final blocked = compute({'u1', 'u2'}, blocked: {'u2'});
      expect(blocked.participants, 0);
      expect(blocked.togetherDays, 0);
      for (final locale in ['en', 'vi']) {
        final beats = wrappedBeatsFor(
          lookupJourneysL10n(Locale(locale)),
          j,
          PersonaSkinId.accountabilitySquad,
          statsFor([], journey: j),
          localeName: locale,
          group: compute({'u1', 'u2'}),
        );
        expect(
          beats.singleWhere((b) => b.id == 'signature').semanticsLabel,
          contains(locale == 'en' ? '2 people' : '2 người'),
        );
      }
    },
  );

  testWidgets(
    'group signature watches safe history and server roster without minutes',
    (t) async {
      final j = fixtureJourney(1);
      final own = testCheckIn(j.id, j.startDate);
      final partner = testCheckIn(j.id, j.startDate, userId: 'u2');
      await pumpJourneys(
        t,
        locale: const Locale('en'),
        location: JourneysPaths.wrapped(j.id),
        journeys: FakeJourneyRepository(journeys: [j]),
        checkIns: FakeCheckInRepository([own]),
        extraOverrides: [
          groupAllCheckInsSafeProvider(j.id)
              .overrideWith((_) => Stream.value([own, partner])),
          groupMembersTodaySafeProvider(j.id).overrideWith(
            (_) => Stream.value(const [
              MemberToday(
                userId: 'u1',
                displayName: 'An',
                role: MemberRole.owner,
              ),
              MemberToday(
                userId: 'u2',
                displayName: 'Mai',
                role: MemberRole.member,
              ),
            ]),
          ),
        ],
      );
      await transition(t);
      await t.tap(key('wrapped-segment-2'));
      await transition(t);
      expect(key('wrapped-beat-signature'), findsOneWidget);
      expect(find.text('2 people checked in on this journey'), findsOneWidget);
      expect(find.textContaining('1 day everyone checked in'), findsOneWidget);
    },
  );

  testWidgets(
    'a one-member roster shows no group lines on the signature beat',
    (t) async {
      final j = fixtureJourney(1);
      final own = testCheckIn(j.id, j.startDate);
      const me = MemberToday(
        userId: 'u1',
        displayName: 'An',
        role: MemberRole.owner,
      );
      await pumpJourneys(
        t,
        locale: const Locale('en'),
        location: JourneysPaths.wrapped(j.id),
        journeys: FakeJourneyRepository(journeys: [j]),
        checkIns: FakeCheckInRepository([own]),
        extraOverrides: [
          groupAllCheckInsSafeProvider(j.id)
              .overrideWith((_) => Stream.value([own])),
          groupMembersTodaySafeProvider(j.id)
              .overrideWith((_) => Stream.value(const [])),
          groupCachedMembersSafeProvider(j.id)
              .overrideWith((_) => Stream.value(const [me])),
        ],
      );
      await transition(t);
      final count = segments().evaluate().length;
      for (var i = 0; i < count; i++) {
        await t.tap(key('wrapped-segment-$i'));
        await transition(t);
        expect(find.textContaining('everyone checked in'), findsNothing);
        expect(find.textContaining('checked in on this journey'), findsNothing);
      }
    },
  );

  test(
    'both layouts withhold partner and hidden photos for a late-joining caller',
    () {
      final j = fixtureJourney(3);
      final self = testCheckIn(j.id, j.startDate, userId: 'u2');
      final hidden = testCheckIn(j.id, j.startDate.addDays(1), userId: 'u2');
      final partner = testCheckIn(j.id, j.startDate.addDays(2));
      final stats = statsFor([self, hidden, partner], journey: j);
      for (final layout in WrappedCardLayout.values) {
        final card = WrappedExportCard(
          journey: j,
          skin: PersonaSkinId.coupleRituals,
          stats: stats,
          layout: layout,
          format: ShareCardFormat.story,
          blur: true,
          hiddenPhotoIds: {hidden.id},
          hideKg: true,
          hideBrand: true,
          membership: testMembership(j, userId: 'u2'),
        );
        expect(card.exportPhotos.map((c) => c.id), [self.id]);
      }
    },
  );

  testWidgets(
    'seen flag is written at card; later visit starts there; replay stays available',
    (t) async {
      final j = fixtureJourney(5);
      final h = await pumpJourneys(
        t,
        locale: const Locale('en'),
        location: JourneysPaths.wrapped(j.id),
        journeys: FakeJourneyRepository(journeys: [j]),
        checkIns: FakeCheckInRepository(fixturePhotos(j, 5)),
      );
      await transition(t);
      final prefs = h.container.read(sharedPreferencesProvider);
      expect(prefs.getBool('journeys.wrappedSeen.${j.id}'), isNull);
      await summary(t);
      expect(prefs.getBool('journeys.wrappedSeen.${j.id}'), isTrue);
      final router = h.container.read(routerProvider);
      router.go(JourneysPaths.home(j.id));
      await transition(t);
      router.go(JourneysPaths.wrapped(j.id));
      await transition(t);
      expect(key('wrapped-summary'), findsOneWidget);
      await t.ensureVisible(key('wrapped-watch-again'));
      await t.tap(key('wrapped-watch-again'));
      await transition(t);
      expect(key('wrapped-beat-open'), findsOneWidget);
    },
  );

  for (var skin = 0; skin < 6; skin++) {
    for (final dark in [false, true]) {
      for (final width in [390.0, 360.0]) {
        testWidgets('PR2 cards skin $skin dark $dark width $width at 1.35x', (
          t,
        ) async {
          final shots = Platform.environment['WRAPPED_PR2_SHOTS_DIR'];
          if (shots != null) await loadFonts();
          final j = fixtureJourney(skin);
          final photos = fixturePhotos(
            j,
            skin,
            count: skin == 2 || skin == 3 ? 3 : 7,
          );
          if (shots != null) {
            await t.pumpWidget(
              const MaterialApp(home: SizedBox(key: ValueKey('pr2-precache'))),
            );
            final context = t.element(key('pr2-precache'));
            PaintingBinding.instance.imageCache.clear();
            PaintingBinding.instance.imageCache.clearLiveImages();
            await t.runAsync(() async {
              for (final path in photos.map((p) => p.localPhotoFile!).toSet()) {
                for (final width in [480, 900]) {
                  if (!context.mounted) {
                    return;
                  }
                  await precacheImage(
                    ResizeImage.resizeIfNeeded(
                      width,
                      null,
                      FileImage(File(path)),
                    ),
                    context,
                  );
                }
              }
            });
            await t.pump();
          }
          final h = await pumpJourneys(
            t,
            locale: const Locale('vi'),
            location: JourneysPaths.wrapped(j.id),
            journeys: FakeJourneyRepository(
              journeys: [j],
              memberships: {j.id: testMembership(j)},
            ),
            checkIns: FakeCheckInRepository(photos),
            extraOverrides: [
              groupDailySnapshotProvider(j)
                  .overrideWithValue(fixtureCouple(j, photos)),
            ],
          );
          t.view.physicalSize = Size(width, width == 390 ? 844 : 640);
          t.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          t.platformDispatcher.textScaleFactorTestValue = 1.35;
          addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await transition(t);
          await summary(t);
          for (final layout in ['Thẻ ảnh', 'Vé']) {
            await t.ensureVisible(find.text(layout));
            await t.tap(find.text(layout));
            await transition(t);
            for (final ratio in ['9:16', '4:5']) {
              await t.ensureVisible(find.text(ratio));
              await t.tap(find.text(ratio));
              await transition(t);
              final card = t.widget<WrappedExportCard>(
                find.byType(WrappedExportCard),
              );
              expect(card.exportPhotos, hasLength(photos.length));
              expect(card.exportPhotos.every((c) => c.userId == 'u1'), isTrue);
              if (layout == 'Thẻ ảnh') {
                final photoCard = t.widget<ShareCard>(find.byType(ShareCard));
                expect(photoCard.content.headline, ShareCardHeadline.day);
                expect(photoCard.blur, skin == 0);
                expect(photoCard.content.metricValue, isNull);
                if (skin == 0) {
                  // Day 01 vs Day N: the oldest photo fills the empty
                  // metric column, blurred like the Day N portrait.
                  expect(photoCard.wrappedFirstDay, 1);
                  expect(key('wrapped-first-day'), findsOneWidget);
                  expect(
                    t.widget<Text>(key('wrapped-first-day')).data,
                    'NGÀY 1',
                  );
                  expect(
                    find.descendant(
                      of: find.byType(ShareCard),
                      matching: find.byType(ImageFiltered),
                    ),
                    findsNWidgets(2),
                  );
                }
                if (skin == 4) {
                  // Thin centred bars, one per day, and the day shown once.
                  final bars = find.descendant(
                    of: key('wrapped-flexer-bars'),
                    matching: find.byType(FractionallySizedBox),
                  );
                  expect(bars, findsNWidgets(7));
                  // Card-local width, before the export FittedBox scales it.
                  for (final e in bars.evaluate()) {
                    final w = (e.renderObject! as RenderBox).size.width;
                    expect(w, lessThanOrEqualTo(8.01));
                  }
                  expect(
                    t.widget<Text>(key('share-card-number')).data,
                    'NGÀY 7',
                  );
                  expect(key('share-card-day'), findsNothing);
                }
                if (skin == 2 || skin == 3) {
                  expect(photoCard.content.photoCount, 3);
                  final grid = t.widget<GridView>(
                    find.descendant(
                      of: find.byType(ShareCard),
                      matching: find.byType(GridView),
                    ),
                  );
                  expect(grid.childrenDelegate.estimatedChildCount, 3);
                }
              } else {
                expect(key('wrapped-ticket-seal'), findsOneWidget);
                final outer = t.getRect(key('wrapped-ticket-card'));
                final seal = t.getRect(key('wrapped-ticket-seal'));
                final scale = outer.width / 360;
                expect(
                  seal.top,
                  greaterThanOrEqualTo(
                    outer.top + card.format.safeTopPx / 3 * scale,
                  ),
                );
                expect(
                  seal.bottom,
                  lessThanOrEqualTo(
                    outer.bottom - card.format.safeBottomPx / 3 * scale,
                  ),
                );
                expect(
                  t
                      .widgetList<WrappedPhoto>(find.byType(WrappedPhoto))
                      .every((c) => c.blur == (skin == 0)),
                  isTrue,
                );
              }
              expect(t.takeException(), isNull);
              if (shots != null) {
                await t.pump(const Duration(milliseconds: 100));
                await t.ensureVisible(
                  key('wrapped-card-${ratio == '9:16' ? 'story' : 'feed'}'),
                );
                await t.pump();
                final slug =
                    'skin-$skin-${dark ? 'dark' : 'light'}-${width.toInt()}-${layout == 'Vé' ? 'ticket' : 'photo'}-${ratio == '9:16' ? 'story' : 'feed'}';
                await t.runAsync(() async {
                  final dir = Directory(shots)..createSync(recursive: true);
                  Future<void> save(
                    RenderRepaintBoundary b,
                    String name,
                    double scale,
                  ) async {
                    final image = await b.toImage(pixelRatio: scale);
                    final bytes = await image.toByteData(
                      format: ui.ImageByteFormat.png,
                    );
                    image.dispose();
                    File('${dir.path}/$name.png')
                        .writeAsBytesSync(bytes!.buffer.asUint8List());
                  }

                  final boundary = t.renderObject<RenderRepaintBoundary>(
                    find.descendant(
                      of: key(
                        'wrapped-card-${ratio == '9:16' ? 'story' : 'feed'}',
                      ),
                      matching: find.byWidgetPredicate(
                        (w) => w is RepaintBoundary && w.key is GlobalKey,
                      ),
                    ),
                  );
                  expect(boundary.size, card.format.logicalSize);
                  await save(boundary, '$slug-export', 3);
                  await save(
                    t.renderObject<RenderRepaintBoundary>(
                      find.byType(RepaintBoundary).first,
                    ),
                    '$slug-screen',
                    2,
                  );
                });
              }
            }
          }
          expect(
            h.container
                .read(sharedPreferencesProvider)
                .getBool('journeys.wrappedSeen.${j.id}'),
            isTrue,
          );
          await t.pumpWidget(const SizedBox());
          await t.pump();
        });
      }
    }
  }
}
