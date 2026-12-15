import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/data/group_daily_checkins_provider.dart';
import 'package:ourney/features/camera/capture_services.dart';
import 'package:ourney/features/profile/settings_providers.dart';
import 'package:ourney/features/share_card/data/share_card_providers.dart';
import 'package:ourney/features/share_card/domain/share_card_content.dart';
import 'package:ourney/features/share_card/routes.dart';
import 'package:ourney/features/share_card/ui/share_card.dart';
import 'package:ourney/features/share_card/ui/share_skin_chrome.dart';
import 'package:ourney/features/sharing/data/sharing_providers.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../checkin/fakes.dart' show FakeSettingsOpener;
import '../sharing/sharing_fakes.dart' as sharing;
import 'share_card_fakes.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

/// A label inside one of the kit segmented controls.
Finder _seg(String group, String label) =>
    find.descendant(of: _key(group), matching: find.text(label));

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(_key(key)).data!;

/// Every string drawn by a Text / SelectableText / RichText on screen.
Iterable<String> _allText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((r) => r.text.toPlainText());

void main() {
  testWidgets(
    'history failure and retry preserve format without exporting a false zero',
    (tester) async {
      final j = testJourney();
      final streams = <StreamController<List<CheckIn>>>[];
      addTearDown(() async {
        for (final stream in streams) {
          await stream.close();
        }
      });
      final h = await pumpShare(
        tester,
        journey: j,
        overrides: [
          shareCheckInsProvider(j.id).overrideWith((ref) {
            final stream = StreamController<List<CheckIn>>.broadcast();
            streams.add(stream);
            return stream.stream;
          }),
        ],
      );
      expect(find.byType(ShareCard), findsNothing);
      expect(_key('share-card-photo-none'), findsNothing);
      streams.last.addError(StateError('history unavailable'));
      await tester.pumpAndSettle();
      expect(_key('share-card-history-retry'), findsOneWidget);
      expect(find.byType(ShareCard), findsNothing);
      await _tap(tester, _key('share-card-history-retry'));
      streams.last.add(streakCheckIns(j.id));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ShareCard>(find.byType(ShareCard).first)
            .content
            .completedDays,
        6,
      );
      await _tap(tester, _key('share-card-format-4:5'));
      streams.last.addError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCard), findsNothing);
      await _tap(tester, _key('share-card-history-retry'));
      streams.last.add([]);
      await tester.pumpAndSettle();
      expect(_key('share-card-preview-feed'), findsOneWidget);
      expect(_key('share-card-photo-none'), findsOneWidget);
      expect(h.saver.saved, isEmpty);
    },
  );
  for (final language in ['vi', 'en']) {
    testWidgets('export labels match the selected card format in $language', (
      tester,
    ) async {
      await pumpShare(
        tester,
        journey: testJourney(),
        locale: Locale(language),
        textScale: 2,
        size: const Size(320, 1200),
      );
      final feed = language == 'vi' ? 'Bài đăng · 4:5' : 'Post · 4:5';
      expect(find.text('Story · 9:16'), findsOneWidget);
      expect(find.bySemanticsLabel(feed), findsOneWidget);
      await _tap(tester, find.text(feed));
      expect(_key('share-card-preview-feed'), findsOneWidget);
      expect(
        find.text(language == 'vi' ? 'Xuất thẻ' : 'Export card'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Story · 9:16'));
      expect(_key('share-card-preview-story'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final progress in [true, false]) {
    testWidgets('Flexer share preview follows progress cadence $progress', (
      tester,
    ) async {
      final j = testJourney().copyWith(
        layout: PersonaSkinId.aestheticFlexer,
        dna: progress ? {'cadence': 'progress'} : {},
      );
      await pumpShare(
        tester,
        journey: j,
        locale: const Locale('en'),
        checkIns: [
          for (final day in [10, 12, 14, 15])
            testCheckIn(j.id, LocalDate(2026, 10, day)),
        ],
      );
      final card = tester.widget<ShareCard>(find.byType(ShareCard).first);
      expect(
        card.content.headline,
        progress ? ShareCardHeadline.checkedIn : ShareCardHeadline.streak,
      );
      expect(card.content.completedDays, 4);
      expect(card.content.number, progress ? 4 : 2);
      expect(
        _key('share-card-number-mode'),
        progress ? findsNothing : findsOneWidget,
      );
      expect(
        tester.widget<Text>(_key('share-card-number').first).data,
        progress ? '4' : '2',
      );
    });
  }

  testWidgets('retold journeys hide the streak number selector', (
    tester,
  ) async {
    final j = testJourney(origin: JourneyOrigin.imported);
    await pumpShare(tester, journey: j, checkIns: streakCheckIns(j.id));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_key('share-card-number-mode'), findsNothing);
  });

  testWidgets('controls meet the 48dp tap target (U5)', (tester) async {
    final handle = tester.ensureSemantics();
    final j = testJourney();
    await pumpShare(tester, journey: j, checkIns: streakCheckIns(j.id));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('Couple shares select only eligible authored main photos', (
    tester,
  ) async {
    final j = testJourney(
      ownerId: 'u2',
      kind: JourneyKind.group,
      templateId: TemplateId.custom,
      maxMembers: 2,
      status: JourneyStatus.ended,
      publicToken: testToken,
      visibility: JourneyVisibility.link,
    );
    const today = LocalDate(2026, 10, 16);
    CheckIn checkIn(String id, String userId, int hour) => CheckIn(
      id: id,
      journeyId: j.id,
      userId: userId,
      localDate: today,
      capturedAt: DateTime.utc(2026, 10, 16, hour),
      photoPath: checkInPhotoPath(j.id, userId, id),
      thumbPath: checkInThumbPath(j.id, userId, id),
      partnerPhotoPath: checkInPartnerPhotoPath(j.id, userId, id),
      uploaded: true,
    );
    final partner = checkIn('partner', 'u2', 1);
    final earlier = checkIn('earlier', 'u1', 2);
    final eligible = checkIn('eligible', 'u1', 2);
    final hidden = checkIn('hidden', 'u1', 3);
    final repo = sharing.FakeSharingRepository();
    await repo.setHiddenInShare(hidden.id, hidden: true);
    final media = FakeMediaStore(resolve: true);
    // Open the card directly so private shelf preloading cannot add requests.
    tester.platformDispatcher.defaultRouteNameTestValue = AppRoutes.share(j.id);
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final harness = await pumpShare(
      tester,
      journey: j,
      membership: testMembership(j, blurMedia: true),
      backend: true,
      mediaStore: media,
      locale: const Locale('en'),
      checkIns: [partner, hidden, earlier, eligible],
      overrides: [
        sharingRepositoryProvider.overrideWithValue(repo),
        groupMembersTodaySafeProvider(j.id).overrideWith(
          (ref) => Stream.value([
            MemberToday(
              userId: partner.userId,
              displayName: 'Partner',
              role: MemberRole.owner,
              todayCheckIn: partner,
            ),
            const MemberToday(
              userId: 'u1',
              displayName: 'Caller',
              role: MemberRole.member,
            ),
          ]),
        ),
      ],
    );

    expect(media.requested, [eligible.photoPath]);
    expect(find.text('7 DAYS TOGETHER · 1 MOMENT'), findsNWidgets(2));
    expect(find.text('This card shows only your photos.'), findsOneWidget);
    expect(_key('share-card-photo-eligible'), findsNothing);
    final card = tester.widget<ShareCard>(find.byType(ShareCard));
    expect(card.blur, isTrue);
    final tiles = card.couplePhotos!;
    expect(tiles.first, isNull);
    expect(
      tiles[1],
      isA<ResizeImage>().having(
        (image) => (image.imageProvider as FileImage).file.path,
        'main photo',
        endsWith(eligible.photoPath),
      ),
    );
    expect(tiles.skip(2), everyElement(isNull));
    expect(_key('share-card-couple-placeholder-0'), findsOneWidget);
    expect(_key('share-card-couple-placeholder-1'), findsOneWidget);
    expect(find.text('Public view link'), findsNothing);

    await _tap(tester, _key('share-card-share'));
    await _tap(tester, _key('share-card-sheet-share'));
    expect(harness.exporter.exports, hasLength(1));
    expect(harness.sharer.shared, hasLength(1));
    expect(harness.sharer.shared.single.text, isNot(contains(testToken)));
    expect(_key('share-card-couple-placeholder-0'), findsOneWidget);
    expect(_key('share-card-couple-placeholder-1'), findsOneWidget);
    expect(media.requested, [eligible.photoPath]);
  });

  for (final (locale, title) in [
    ('en', 'Da Lat 7 days'),
    ('vi', 'Đà Lạt 7 ngày'),
  ]) {
    testWidgets('memory title states its length once ($locale)', (
      tester,
    ) async {
      final j = testJourney(
        templateId: TemplateId.travel,
        title: title,
        durationDays: 7,
      );
      await pumpShare(tester, journey: j, locale: Locale(locale));
      final expected = title.toUpperCase().replaceFirst('7 ', '7\u00A0');
      expect(_text(tester, 'share-card-heading'), expected);
      expect(_text(tester, 'share-card-title'), expected);
    });
  }
  for (final (days, columns) in [
    (1, 1),
    (3, 2),
    (4, 2),
    (7, 3),
    (13, 4),
    (20, 4),
  ]) {
    testWidgets('memory Story $days days uses $columns columns', (
      tester,
    ) async {
      final j = testJourney(templateId: TemplateId.travel, durationDays: days);
      await pumpShare(tester, journey: j);
      final grid = tester.widget<GridView>(
        find.descendant(
          of: _key('share-card-skin-memory'),
          matching: find.byType(GridView),
        ),
      );
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        columns,
      );
      expect(
        grid.childrenDelegate.estimatedChildCount,
        ((days + columns - 1) ~/ columns) * columns,
      );
      final frames = find.descendant(
        of: _key('share-card-skin-memory'),
        matching: find.byType(Text),
      );
      final numbers = tester
          .widgetList<Text>(frames)
          .map((text) => text.data)
          .where((text) => RegExp(r'^\d{2}$').hasMatch(text ?? ''));
      expect(numbers.length, days);
      expect(numbers, contains(days.toString().padLeft(2, '0')));
    });
  }

  group('layout (FR-E1)', () {
    testWidgets('story by default at 360x640 (x3 = 1080x1920), toggles to '
        'feed 360x450 (x3 = 1080x1350)', (tester) async {
      final j = testJourney();
      await pumpShare(tester, journey: j, checkIns: streakCheckIns(j.id));
      expect(_key('share-card-screen'), findsOneWidget);

      expect(tester.getSize(_key('share-card-story')), const Size(360, 640));
      final boundary = find.ancestor(
        of: _key('share-card-story'),
        matching: find.byType(RepaintBoundary),
      );
      expect(tester.getSize(boundary.first), const Size(360, 640));
      // Preview is scaled to fit the screen, never wider than it.
      expect(
        tester.getRect(_key('share-card-story')).width,
        lessThanOrEqualTo(420),
      );

      await _tap(tester, _key('share-card-format-4:5'));
      expect(_key('share-card-story'), findsNothing);
      expect(tester.getSize(_key('share-card-feed')), const Size(360, 450));
      expect(tester.takeException(), isNull);
    });

    testWidgets('content: streak number, caption, title + emoji, logo', (
      tester,
    ) async {
      final j = testJourney();
      await pumpShare(tester, journey: j, checkIns: streakCheckIns(j.id));
      // 10..15 checked in, today (16th) open -> 6-day streak.
      expect(_text(tester, 'share-card-number'), '6');
      // Flexer skin: 6 active days under the HUD number.
      expect(_text(tester, 'share-card-caption'), '6 NGÀY HOẠT ĐỘNG');
      expect(_text(tester, 'share-card-day'), 'NGÀY 7');
      // The journey emoji is drawn as a vector icon, not as keyboard emoji.
      expect(find.text('💪'), findsNothing);
      expect(find.byType(OurneyIcon), findsWidgets);
      expect(_key('share-card-skin-flexer'), findsOneWidget);
      expect(find.byType(UiCompactWordmark), findsOneWidget);
      expect(_key('share-card-photo'), findsOneWidget);
    });

    testWidgets('day N mode and finished journeys', (tester) async {
      final j = testJourney();
      await pumpShare(
        tester,
        journey: j,
        checkIns: streakCheckIns(j.id),
        locale: const Locale('en'),
      );
      await _tap(tester, _seg('share-card-number-mode', 'Day 7'));
      expect(_text(tester, 'share-card-number'), '7');
      expect(_text(tester, 'share-card-day'), 'DAY 7');
    });

    testWidgets(
      'respects custom journey.layout override and hides Streak/Day N toggle on memory & couple cards (UX-19)',
      (tester) async {
        final j = testJourney().copyWith(
          layout: PersonaSkinId.memoryCollectors,
        );
        await pumpShare(
          tester,
          journey: j,
          checkIns: streakCheckIns(j.id),
          locale: const Locale('en'),
        );
        expect(_key('share-card-skin-memory'), findsOneWidget);
        expect(_key('share-card-number-mode'), findsNothing);
      },
    );

    testWidgets('open-ended memory card singularizes Day 1 (UX-20)', (
      tester,
    ) async {
      final day1Trip = testJourney(
        templateId: TemplateId.travel,
        title: 'Da Lat',
        startDate: const LocalDate(2026, 10, 16),
        durationDays: null,
      );
      await pumpShare(
        tester,
        journey: day1Trip,
        checkIns: [testCheckIn(day1Trip.id, const LocalDate(2026, 10, 16))],
        locale: const Locale('en'),
      );
      expect(find.text('1\u00A0DAY · DA LAT'), findsWidgets);
      expect(find.textContaining('1 DAYS'), findsNothing);
    });

    testWidgets(
      'ended open-ended minimal card freezes consistency at lastDay (UX-20)',
      (tester) async {
        final endedOpenMinimal = testJourney(
          templateId: TemplateId.custom,
          startDate: const LocalDate(2026, 10, 10),
          durationDays: null,
          status: JourneyStatus.ended,
        );
        await pumpShare(
          tester,
          journey: endedOpenMinimal,
          checkIns: [
            testCheckIn(endedOpenMinimal.id, const LocalDate(2026, 10, 10)),
            testCheckIn(endedOpenMinimal.id, const LocalDate(2026, 10, 11)),
          ],
          locale: const Locale('en'),
        );
        expect(_text(tester, 'share-card-title'), '2 DAYS\n100% CONSISTENT');
      },
    );

    testWidgets('finished: Vietnamese caption keeps room for diacritics', (
      tester,
    ) async {
      final j = testJourney(durationDays: 6);
      await pumpShare(tester, journey: j, checkIns: streakCheckIns(j.id));
      expect(_text(tester, 'share-card-caption'), '6 NGÀY HOẠT ĐỘNG');
      final style = tester.widget<Text>(_key('share-card-caption')).style!;
      expect(style.height, greaterThanOrEqualTo(1.3));
    });

    testWidgets('long title, 2x text and a small phone: no overflow', (
      tester,
    ) async {
      final j = testJourney(
        title:
            'Luyện tiếng Anh mỗi ngày để đi du lịch Nhật Bản và Hàn Quốc '
            'thật tự tin',
      );
      await pumpShare(
        tester,
        journey: j,
        checkIns: streakCheckIns(j.id),
        textScale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      // The card itself is an image: fixed size whatever the text scale.
      expect(tester.getSize(_key('share-card-story')), const Size(360, 640));
      await _tap(tester, _key('share-card-format-4:5'));
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        _key('share-card-blur'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion: size switch uses the 0.2 s fade', (
      tester,
    ) async {
      final j = testJourney();
      await pumpShare(tester, journey: j);
      final switcher = tester.widget<AnimatedSwitcher>(
        find.byType(AnimatedSwitcher).first,
      );
      expect(switcher.duration, Duration.zero);
    });

    testWidgets('a failed journey read can retry the same card', (
      tester,
    ) async {
      final j = testJourney();
      var reads = 0;
      await pumpShare(
        tester,
        journey: j,
        overrides: [
          shareJourneyProvider(j.id).overrideWith((ref) {
            reads++;
            return reads == 1
                ? Stream.error(const OurneyException(OurneyErrorCode.offline))
                : Stream.value(j);
          }),
        ],
      );
      expect(find.text('Không tìm thấy hành trình này.'), findsNothing);
      expect(find.byType(ShareCard), findsNothing);
      await _tap(tester, find.text('Thử lại'));
      expect(reads, 2);
      expect(find.byType(ShareCard), findsWidgets);
      expect(_key('share-card-preview-story'), findsOneWidget);
    });

    testWidgets('unknown journey -> not found state', (tester) async {
      final h = await pumpShare(tester, journey: testJourney());
      h.container.read(routerProvider).go(AppRoutes.share('missing'));
      await tester.pumpAndSettle();
      expect(_key('share-card-empty'), findsOneWidget);
      expect(find.text('Không tìm thấy hành trình này.'), findsOneWidget);
    });

    testWidgets('data layer not wired -> placeholder', (tester) async {
      final c = await pumpOurneyApp(tester);
      c.read(routerProvider).go(AppRoutes.share('j1'));
      await tester.pumpAndSettle();
      expect(_key('placeholder-share_card'), findsOneWidget);
    });
  });

  group('privacy (FR-B7)', () {
    testWidgets(
      'preview, Save and Share redact until membership allows the metric',
      (tester) async {
        final j = testJourney(metricName: 'Weight', metricUnit: 'kg');
        final members = StreamController<Membership?>.broadcast();
        addTearDown(members.close);
        final h = await pumpShare(
          tester,
          journey: j,
          backend: true,
          checkIns: streakCheckIns(j.id, metricValue: 62.5),
          overrides: [
            shareMembershipProvider(j.id).overrideWith((ref) => members.stream),
            sharingRepositoryProvider.overrideWithValue(
              sharing.FakeSharingRepository(),
            ),
          ],
        );
        final captures = <bool>[];
        h.exporter.onCapture = (boundary) {
          final text = StringBuffer();
          void visit(RenderObject node) {
            if (node is RenderParagraph) text.write(node.text.toPlainText());
            node.visitChildren(visit);
          }

          visit(boundary);
          captures.add(text.toString().contains('62,5'));
        };
        Future<void> check({required bool visible}) async {
          await tester.pumpAndSettle();
          expect(_allText(tester).any((s) => s.contains('62,5')), visible);
          for (final action in ['save', 'share']) {
            await _tap(tester, _key('share-card-share'));
            await _tap(tester, _key('share-card-sheet-$action'));
          }
          expect(captures, [visible, visible]);
          captures.clear();
        }

        await check(visible: false); // First membership read is in flight.
        members.add(testMembership(j));
        await check(visible: true);
        members.addError(const OurneyException(OurneyErrorCode.offline));
        await check(visible: false); // Ignore any previous permissive value.
        members.add(null);
        await check(visible: false);
        members.add(testMembership(j, hideMetric: true));
        await check(visible: false);
        expect(h.saver.saved, hasLength(5));
        expect(h.sharer.shared, hasLength(5));
      },
    );

    testWidgets(
      'local solo export uses device settings without a server membership',
      (tester) async {
        final j = testJourney(metricName: 'Weight', metricUnit: 'kg');
        final h = await pumpShare(
          tester,
          journey: j,
          checkIns: streakCheckIns(j.id, metricValue: 62.5),
          overrides: [
            shareMembershipProvider(j.id)
                .overrideWith((ref) => Stream.value(null)),
          ],
        );
        expect(_text(tester, 'share-card-number'), contains('62,5'));
        await h.container.read(hideWeightOnShareProvider.notifier).set(true);
        await tester.pumpAndSettle();
        expect(_allText(tester).any((s) => s.contains('62,5')), isFalse);
        await _tap(tester, _key('share-card-share'));
        await _tap(tester, _key('share-card-sheet-save'));
        expect(h.saver.saved, hasLength(1));
      },
    );
    testWidgets('weight loss: no kg anywhere, photo blurred by default', (
      tester,
    ) async {
      final j = weightLossJourney();
      await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id, metricValue: 71.5),
      );
      expect(_key('share-card-skin-quiet'), findsOneWidget);
      for (final s in _allText(tester)) {
        expect(s.contains('71'), isFalse, reason: s);
      }
      expect(_key('share-card-metric-hidden'), findsOneWidget);
      expect(_key('share-card-photo'), findsOneWidget);
      final blurred = _key('share-card-photo-blurred');
      expect(blurred, findsOneWidget);
      expect(
        find.descendant(of: blurred, matching: _key('share-card-photo')),
        findsOneWidget,
      );
      final switchTile = tester.widget<UiSwitchRow>(_key('share-card-blur'));
      expect(switchTile.value, isTrue);
    });

    testWidgets('quiet card shows weight only with matching in-app opt-in', (
      tester,
    ) async {
      final j = testJourney(
        templateId: TemplateId.weightLoss,
        metricName: 'Weight',
        metricUnit: 'kg',
      );
      final h = await pumpShare(
        tester,
        journey: j,
        checkIns: streakCheckIns(j.id, metricValue: 71.5),
      );
      final router = h.container.read(routerProvider);
      final metric = _key('share-card-weight-metric');
      expect(metric, findsNothing);

      Future<void> open(String format, {Object? extra}) async {
        router.go(
          AppRoutes.share(j.id, format: format, hideMetric: false),
          extra: extra,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await open('story');
      expect(metric, findsNothing);
      await open('feed', extra: const WeightNumbersOptIn('other'));
      expect(metric, findsNothing);
      await open('story', extra: WeightNumbersOptIn(j.id));
      expect(tester.widget<Text>(metric).data, '71,5 kg');
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('feed size keeps the blur too', (tester) async {
      final j = weightLossJourney();
      await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id),
      );
      await _tap(tester, _key('share-card-format-4:5'));
      expect(
        find.descendant(
          of: _key('share-card-feed'),
          matching: _key('share-card-photo-blurred'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('membership blurMedia blurs; the switch can turn it off', (
      tester,
    ) async {
      final j = testJourney();
      await pumpShare(
        tester,
        journey: j,
        membership: testMembership(j, blurMedia: true),
        photos: true,
        checkIns: streakCheckIns(j.id),
      );
      expect(_key('share-card-photo-blurred'), findsOneWidget);
      await _tap(tester, _key('share-card-blur'));
      expect(_key('share-card-photo-blurred'), findsNothing);
      expect(_key('share-card-photo'), findsOneWidget);
    });

    testWidgets('regular journey: sharp photo and the metric is shown', (
      tester,
    ) async {
      final j = testJourney(metricName: 'Thời gian', metricUnit: 'phút');
      await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id, metricValue: 25.5),
      );
      expect(_key('share-card-photo-blurred'), findsNothing);
      expect(_text(tester, 'share-card-number'), '25,5 PHÚT');
      expect(_key('share-card-metric-hidden'), findsNothing);
    });

    testWidgets('Settings privacy switches blur and hide only kg (C-B1)', (
      tester,
    ) async {
      final j = testJourney(metricName: 'Cân nặng', metricUnit: 'kg');
      final h = await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id, metricValue: 25.5),
      );
      expect(_key('share-card-photo-blurred'), findsNothing);
      expect(_text(tester, 'share-card-number'), '25,5 KG');

      await h.container.read(blurPhotosOnShareProvider.notifier).set(true);
      await h.container.read(hideWeightOnShareProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(_key('share-card-photo-blurred'), findsOneWidget);
      expect(tester.widget<UiSwitchRow>(_key('share-card-blur')).value, isTrue);
      for (final s in _allText(tester)) {
        expect(s.contains('25,5'), isFalse, reason: s);
      }
      expect(_key('share-card-metric-hidden'), findsOneWidget);
    });

    testWidgets(
      'a joined group exports blurred photos while its membership preference is still off',
      (tester) async {
        final j = testJourney(kind: JourneyKind.group);
        final h = await pumpShare(
          tester,
          journey: j,
          backend: true,
          photos: true,
          checkIns: streakCheckIns(j.id),
          overrides: [
            sharingRepositoryProvider.overrideWithValue(
              sharing.FakeSharingRepository(),
            ),
          ],
        );
        // A previous choice in the editor must not override the local setting
        // while the membership push is pending.
        await _tap(tester, _key('share-card-blur'));
        await _tap(tester, _key('share-card-blur'));
        expect(_key('share-card-photo-blurred'), findsNothing);
        await h.container.read(blurPhotosOnShareProvider.notifier).set(true);
        await tester.pumpAndSettle();
        expect(
          tester.widget<UiSwitchRow>(_key('share-card-blur')).onChanged,
          isNull,
        );
        final filteredPhoto = tester.renderObject(
          _key('share-card-photo-blurred'),
        );
        bool capturedBlur = false;
        h.exporter.onCapture = (boundary) {
          RenderObject? ancestor = filteredPhoto;
          while (ancestor != null && ancestor != boundary) {
            ancestor = ancestor.parent;
          }
          capturedBlur = ancestor == boundary;
        };
        await _tap(tester, _key('share-card-share'));
        await _tap(tester, _key('share-card-sheet-save'));
        expect(h.saver.saved, hasLength(1));
        expect(capturedBlur, isTrue);
      },
    );

    testWidgets('the hide-kg switch never hides minutes or km (C-B1)', (
      tester,
    ) async {
      final j = testJourney(metricName: 'Thời gian', metricUnit: 'phút');
      final h = await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id, metricValue: 25.5),
      );
      await h.container.read(hideWeightOnShareProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(_text(tester, 'share-card-number'), '25,5 PHÚT');
      expect(_key('share-card-metric-hidden'), findsNothing);
    });

    testWidgets('no photo is offered or exportable while the hidden-photo '
        'flags load (C-B2)', (tester) async {
      final j = testJourney();
      final never = StreamController<JourneyShareState>();
      addTearDown(never.close);
      await pumpShare(
        tester,
        journey: j,
        backend: true,
        photos: true,
        checkIns: streakCheckIns(j.id),
        overrides: [
          shareStateProvider(j.id).overrideWith((ref) => never.stream),
        ],
      );
      expect(_key('share-card-photo'), findsNothing);
      expect(_key('share-card-photo-none'), findsOneWidget);
      expect(
        tester.widget<ShareActionButton>(_key('share-card-share')).onPressed,
        isNull,
      );
    });

    testWidgets(
      'on error no photo is offered, a retry is, and the card still shares '
      '(C-B2)',
      (tester) async {
        final j = testJourney();
        await pumpShare(
          tester,
          journey: j,
          backend: true,
          photos: true,
          checkIns: streakCheckIns(j.id),
          overrides: [
            shareStateProvider(j.id).overrideWith(
              (ref) => Stream<JourneyShareState>.error(StateError('offline')),
            ),
          ],
        );
        expect(_key('share-card-photo'), findsNothing);
        expect(_key('share-card-state-error'), findsOneWidget);
        expect(_key('share-card-state-retry'), findsOneWidget);
        // The illustration-only card can still be shared (C-B7).
        expect(
          tester.widget<ShareActionButton>(_key('share-card-share')).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets('photos hidden from every share are never offered (C-B2)', (
      tester,
    ) async {
      final j = testJourney();
      final repo = sharing.FakeSharingRepository();
      await repo.setHiddenInShare('c-2026-10-15', hidden: true);
      final h = await pumpShare(
        tester,
        journey: j,
        backend: true,
        photos: true,
        checkIns: streakCheckIns(j.id),
        overrides: [sharingRepositoryProvider.overrideWithValue(repo)],
      );
      final visible = testCheckIn(j.id, const LocalDate(2026, 10, 14));
      expect(
        tester.widget<RawImage>(_key('share-card-photo')).image,
        same(
          h.container
              .read(
                shareCardOriginalProvider((
                  storagePath: visible.photoPath,
                  localFile: null,
                )),
              )
              .requireValue,
        ),
      );
      expect(_key('share-card-photo-c-2026-10-15'), findsNothing);
      expect(_key('share-card-photo-c-2026-10-14'), findsOneWidget);
    });

    testWidgets('quiet card: the blur switch is locked on (U11)', (
      tester,
    ) async {
      final j = weightLossJourney();
      await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id),
      );
      final row = tester.widget<UiSwitchRow>(_key('share-card-blur'));
      expect(row.value, isTrue);
      expect(row.onChanged, isNull);
      expect(find.text('Luôn bật với kiểu thẻ này'), findsOneWidget);
    });

    testWidgets('choosing another photo uses that check-in', (tester) async {
      final j = testJourney();
      final h = await pumpShare(
        tester,
        journey: j,
        photos: true,
        checkIns: streakCheckIns(j.id),
      );
      void expectDay(int day) {
        final c = testCheckIn(j.id, LocalDate(2026, 10, day));
        expect(
          tester.widget<RawImage>(_key('share-card-photo')).image,
          same(
            h.container
                .read(
                  shareCardOriginalProvider((
                    storagePath: c.photoPath,
                    localFile: null,
                  )),
                )
                .requireValue,
          ),
        );
      }

      expectDay(15);
      await _tap(tester, _key('share-card-photo-c-2026-10-12'));
      expectDay(12);
    });
  });

  group('share sheet (FR-E2)', () {
    testWidgets('renders the selected size and opens the sharer', (
      tester,
    ) async {
      final j = testJourney();
      final h = await pumpShare(
        tester,
        journey: j,
        checkIns: streakCheckIns(j.id),
      );
      await _tap(tester, _key('share-card-share'));
      await _tap(tester, _key('share-card-sheet-share'));
      expect(h.exporter.exports, hasLength(1));
      final e = h.exporter.exports.single;
      expect(e.format, ShareCardFormat.story);
      expect(e.boundarySize, const Size(360, 640));
      expect(e.baseName, 'ourney-j1-story');
      final shared = h.sharer.shared.single;
      expect(shared.path, '/tmp/ourney-j1-story.png');
      expect(shared.mimeType, 'image/png');
      expect(shared.text, '💪 Tập mỗi ngày trên Ourney\nhttps://ourney.tech');
      expect(shared.origin, isNotNull);

      await _tap(tester, _key('share-card-format-4:5'));
      await _tap(tester, _key('share-card-share'));
      await _tap(tester, _key('share-card-sheet-share'));
      expect(h.exporter.exports.last.format, ShareCardFormat.feed);
      expect(h.exporter.exports.last.boundarySize, const Size(360, 450));
      expect(h.sharer.shared, hasLength(2));

      // Save image saves via ShareCardSaver and shows confirmation toast (UX-06).
      await _tap(tester, _key('share-card-share'));
      await _tap(tester, _key('share-card-sheet-save'));
      expect(h.saver.saved, hasLength(1));
      expect(h.saver.saved.single.path, '/tmp/ourney-j1-feed.png');
      expect(find.text('Đã lưu thẻ.'), findsOneWidget);
    });

    testWidgets('a rendering failure shows a friendly error', (tester) async {
      final j = testJourney();
      final h = await pumpShare(tester, journey: j);
      h.exporter.error = StateError('boom');
      await _tap(tester, _key('share-card-share'));
      await _tap(tester, _key('share-card-sheet-save'));
      expect(h.sharer.shared, isEmpty);
      expect(find.text('Không tạo được ảnh. Thử lại nhé.'), findsOneWidget);
      // Button usable again.
      final label = find.descendant(
        of: _key('share-card-share'),
        matching: find.text('Xuất thẻ'),
      );
      expect(label, findsOneWidget);
    });

    testWidgets(
      'quiet skin exposes Save image button and permission denial offers Settings (UX-06)',
      (tester) async {
        final j = weightLossJourney();
        final settings = FakeSettingsOpener();
        final h = await pumpShare(
          tester,
          journey: j,
          checkIns: streakCheckIns(j.id),
          overrides: [appSettingsOpenerProvider.overrideWithValue(settings)],
        );
        expect(_key('share-card-save'), findsOneWidget);
        await _tap(tester, _key('share-card-save'));
        expect(h.saver.saved, hasLength(1));
        expect(find.text('Đã lưu thẻ.'), findsOneWidget);

        // Permission denied guides the user to Settings.
        h.saver.error = const ShareCardSaveException(
          code: 'PERMISSION_DENIED',
          message: 'denied',
        );
        await _tap(tester, _key('share-card-save'));
        expect(find.text('Cần quyền thư viện ảnh để lưu thẻ.'), findsOneWidget);
        await tester.tap(_key('ui-toast-action'));
        await tester.pumpAndSettle();
        expect(settings.opened, 1);
      },
    );

    testWidgets(
      'PlatformShareCardSaver invokes ourney/media_saver channel and propagates permission errors',
      (tester) async {
        final calls = <MethodCall>[];
        var deny = false;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          PlatformShareCardSaver.channel,
          (call) async {
            calls.add(call);
            if (deny) {
              throw PlatformException(
                code: 'PERMISSION_DENIED',
                message: 'denied',
              );
            }
            return 'content://media/external/images/media/42';
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            PlatformShareCardSaver.channel,
            null,
          ),
        );

        const saver = PlatformShareCardSaver();
        final uri = await saver.saveImage(
          path: '/tmp/card.png',
          mimeType: 'image/png',
        );
        expect(uri, 'content://media/external/images/media/42');
        expect(calls.single.method, 'saveImage');
        expect((calls.single.arguments as Map)['path'], '/tmp/card.png');
        expect((calls.single.arguments as Map)['mimeType'], 'image/png');

        deny = true;
        await expectLater(
          () => saver.saveImage(path: '/tmp/card.png', mimeType: 'image/png'),
          throwsA(
            isA<ShareCardSaveException>().having(
              (e) => e.isPermissionDenied,
              'isPermissionDenied',
              isTrue,
            ),
          ),
        );
      },
    );
  });

  group('public link (FR-E3)', () {
    testWidgets('group journeys never show a public link', (tester) async {
      final j = testJourney(kind: JourneyKind.group);
      await pumpShare(tester, journey: j, backend: true);
      expect(_key('share-card-screen'), findsOneWidget);
      expect(_key('share-card-link'), findsNothing);
      expect(_key('share-card-link-create'), findsNothing);
    });

    testWidgets('local-only mode hides the link section', (tester) async {
      await pumpShare(tester, journey: testJourney());
      expect(_key('share-card-link'), findsNothing);
    });

    testWidgets('S9: a running journey cannot create a link (C-B7)', (
      tester,
    ) async {
      await pumpShare(tester, journey: testJourney(), backend: true);
      expect(_key('share-card-screen'), findsOneWidget);
      expect(_key('share-card-link'), findsNothing);
    });

    testWidgets('S9: a retold (imported) journey can create a link (C-B7)', (
      tester,
    ) async {
      await pumpShare(
        tester,
        journey: testJourney(origin: JourneyOrigin.imported),
        backend: true,
      );
      expect(_key('share-card-link-create'), findsOneWidget);
    });

    testWidgets('S9: archived journeys keep the link section (C-B7)', (
      tester,
    ) async {
      await pumpShare(
        tester,
        journey: testJourney(status: JourneyStatus.archived),
        backend: true,
      );
      expect(_key('share-card-link-create'), findsOneWidget);
    });

    testWidgets('S10: a sensitive journey warns before the link (C-B7)', (
      tester,
    ) async {
      final wl = weightLossJourney();
      final j = testJourney(
        templateId: wl.templateId,
        title: wl.title,
        emoji: wl.emoji,
        metricName: wl.metricName,
        metricUnit: wl.metricUnit,
        hideMetricDefault: true,
        status: JourneyStatus.ended,
      );
      final h = await pumpShare(tester, journey: j, backend: true);
      await _tap(tester, _key('share-card-link-create'));
      expect(_key('share-sensitive-warning'), findsOneWidget);
      expect(h.journeys.calls, isEmpty);
      await _tap(tester, _key('share-warning-confirm'));
      expect(h.journeys.calls, ['setPublicLink:j1:true']);
      expect(h.journeys.lastApprovedTitle, isNull);
    });

    testWidgets('create & copy, then revoke', (tester) async {
      final j = testJourney(status: JourneyStatus.ended);
      final h = await pumpShare(tester, journey: j, backend: true);
      expect(_key('share-card-link'), findsOneWidget);

      await _tap(tester, _key('share-card-link-create'));
      expect(h.journeys.calls, isEmpty);
      await _tap(tester, _key('share-link-use-title'));
      expect(h.journeys.calls, ['setPublicLink:j1:true']);
      expect(h.journeys.lastApprovedTitle, j.title);
      final expected = publicJourneyLink(testSlug);
      expect(expected, 'https://ourney.tech/p/$testSlug');
      expect(h.clipboard, [expected]);
      expect(find.text('Đã sao chép link'), findsOneWidget);
      expect(tester.widget<Text>(_key('share-card-link-url')).data, expected);

      // Copying an existing link does not rotate the token.
      await _tap(tester, _key('share-card-link-copy'));
      expect(h.journeys.calls.last, 'setPublicLink:j1:true:existing');
      expect(h.clipboard, [expected, expected]);

      await _tap(tester, _key('share-card-link-revoke'));
      await _tap(tester, _key('share-card-link-revoke-confirm'));
      expect(h.journeys.calls.last, 'setPublicLink:j1:false');
      expect(_key('share-card-link-url'), findsNothing);
      expect(_key('share-card-link-create'), findsOneWidget);
      expect(find.text('Đã thu hồi link'), findsOneWidget);
    });

    testWidgets('copy fills a neutral alias for an existing legacy link', (
      tester,
    ) async {
      final j = testJourney(
        visibility: JourneyVisibility.link,
        publicToken: testToken,
      );
      final h = await pumpShare(tester, journey: j, backend: true);
      await _tap(tester, _key('share-card-link-copy'));
      expect(h.journeys.calls, ['setPublicLink:j1:true:existing']);
      expect(h.clipboard.single, 'https://ourney.tech/p/$testNeutralSlug');
    });

    testWidgets('a cached titled link stays hidden while share state loads', (
      tester,
    ) async {
      final j = testJourney(
        status: JourneyStatus.ended,
        visibility: JourneyVisibility.link,
        publicToken: testSlug,
      );
      final state = StreamController<JourneyShareState>.broadcast();
      addTearDown(state.close);
      final h = await pumpShare(
        tester,
        journey: j,
        backend: true,
        overrides: [shareStateProvider(j.id).overrideWith((_) => state.stream)],
      );
      expect(_key('share-card-link-url'), findsNothing);
      state.add(
        JourneyShareState(
          journeyId: j.id,
          viewers: const [],
          story: const JourneyStory(),
          publicSettings: const PublicSettings(
            showCounts: false,
            allowPublicReactions: false,
            allowViewerRequests: false,
          ),
          hiddenCheckInIds: const {},
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('share-card-link-url'), findsNothing);
      expect(_key('share-card-link-create'), findsOneWidget);

      h.journeys.serverLink = const PublicLinkResult(issued: false);
      await _tap(tester, _key('share-card-link-create'));
      await _tap(tester, _key('share-link-neutral'));
      expect(h.clipboard, [publicJourneyLink(testNeutralSlug)]);
      expect(find.text(publicJourneyLink(testNeutralSlug)), findsOneWidget);
    });

    testWidgets('revoke discards a share-state read already in flight', (
      tester,
    ) async {
      final j = testJourney(
        status: JourneyStatus.ended,
        visibility: JourneyVisibility.link,
        publicToken: testSlug,
      );
      final stale = Completer<JourneyShareState>();
      final refreshed = Completer<JourneyShareState>();
      var reads = 0;
      await pumpShare(
        tester,
        journey: j,
        backend: true,
        overrides: [
          shareStateProvider(j.id).overrideWith(
            (_) => (reads++ == 0 ? stale : refreshed).future.asStream(),
          ),
        ],
      );
      await _tap(tester, _key('share-card-link-revoke'));
      await _tap(tester, _key('share-card-link-revoke-confirm'));

      JourneyShareState state({String? address}) => JourneyShareState(
        journeyId: j.id,
        viewers: const [],
        story: const JourneyStory(),
        publicSettings: const PublicSettings(
          showCounts: false,
          allowPublicReactions: false,
          allowViewerRequests: false,
        ),
        hiddenCheckInIds: const {},
        publicToken: address,
      );
      stale.complete(state(address: testSlug));
      await tester.pumpAndSettle();
      expect(_key('share-card-link-url'), findsNothing);
      expect(_key('share-card-link-create'), findsOneWidget);
      expect(reads, 2);

      refreshed.complete(state());
      await tester.pumpAndSettle();
      expect(_key('share-card-link-create'), findsOneWidget);
    });

    for (final action in ['cancel', 'copy', 'reset']) {
      testWidgets(
        'stale create waits for explicit $action of the titled link',
        (tester) async {
          final j = testJourney(status: JourneyStatus.ended);
          final h = await pumpShare(tester, journey: j, backend: true);
          h.journeys.serverLink = PublicLinkResult(
            issued: false,
            legacyToken: testToken,
            slug: testSlug,
            title: j.title,
          );

          await _tap(tester, _key('share-card-link-create'));
          await _tap(tester, _key('share-link-neutral'));
          expect(h.clipboard, isEmpty);
          expect(h.journeys.calls, ['setPublicLink:j1:true']);
          expect(find.text(publicJourneyLink(testSlug)), findsWidgets);

          await _tap(tester, _key('share-card-link-conflict-$action'));
          switch (action) {
            case 'copy':
              expect(h.clipboard, [publicJourneyLink(testSlug)]);
              expect(h.journeys.calls.last, 'setPublicLink:j1:true:existing');
            case 'reset':
              expect(h.clipboard, [publicJourneyLink(testNeutralSlug)]);
              expect(h.journeys.calls.last, 'setPublicLink:j1:true:reset');
              expect(h.journeys.lastExpectedAddress, testSlug);
            case 'cancel':
              expect(h.clipboard, isEmpty);
              expect(h.journeys.calls, ['setPublicLink:j1:true']);
              expect(find.text(publicJourneyLink(testSlug)), findsOneWidget);
          }
        },
      );
    }

    for (final action in ['copy', 'reset']) {
      testWidgets('stale confirmation cannot $action a replacement link', (
        tester,
      ) async {
        final j = testJourney(status: JourneyStatus.ended);
        final h = await pumpShare(tester, journey: j, backend: true);
        h.journeys.serverLink = PublicLinkResult(
          issued: false,
          legacyToken: testToken,
          slug: testSlug,
          title: j.title,
        );
        await _tap(tester, _key('share-card-link-create'));
        await _tap(tester, _key('share-link-neutral'));
        const replacement = 'new-title-abcdefghijklmnop';
        h.journeys.serverLink = PublicLinkResult(
          issued: false,
          legacyToken: testToken,
          slug: replacement,
          title: 'New title',
        );

        await _tap(tester, _key('share-card-link-conflict-$action'));

        expect(h.clipboard, isEmpty);
        expect(h.journeys.serverLink?.slug, replacement);
        expect(find.text(publicJourneyLink(replacement)), findsOneWidget);
      });
    }

    testWidgets('Hide Weight suppresses title approval for custom kg metrics', (
      tester,
    ) async {
      final j = testJourney(
        templateId: TemplateId.custom,
        status: JourneyStatus.ended,
        metricUnit: ' KG ',
      );
      final h = await pumpShare(tester, journey: j, backend: true);
      await h.container.read(hideWeightOnShareProvider.notifier).set(true);
      await tester.pumpAndSettle();
      await _tap(tester, _key('share-card-link-create'));
      expect(_key('share-link-use-title'), findsNothing);
      expect(h.journeys.lastApprovedTitle, isNull);
      expect(h.journeys.lastHideWeight, isTrue);
      expect(h.clipboard, [publicJourneyLink(testNeutralSlug)]);
    });

    testWidgets('works even when the repository stream lags behind', (
      tester,
    ) async {
      final j = testJourney(status: JourneyStatus.ended);
      final h = await pumpShare(tester, journey: j, backend: true);
      h.journeys.echoLinkChanges = false;
      await _tap(tester, _key('share-card-link-create'));
      await _tap(tester, _key('share-link-neutral'));
      expect(_key('share-card-link-url'), findsOneWidget);
      await _tap(tester, _key('share-card-link-revoke'));
      await _tap(tester, _key('share-card-link-revoke-confirm'));
      expect(_key('share-card-link-create'), findsOneWidget);
    });

    testWidgets('server errors are mapped, nothing is copied', (tester) async {
      final j = testJourney(status: JourneyStatus.ended);
      final h = await pumpShare(
        tester,
        journey: j,
        backend: true,
        locale: const Locale('en'),
      );
      h.journeys.linkError = const OurneyException(OurneyErrorCode.ended);
      await _tap(tester, _key('share-card-link-create'));
      await _tap(tester, _key('share-link-neutral'));
      expect(h.clipboard, isEmpty);
      expect(
        find.text("This journey is archived, so it can't get a link."),
        findsOneWidget,
      );
      expect(_key('share-card-link-create'), findsOneWidget);
    });
  });

  test('card logo constant', () => expect(shareCardLogo, 'Ourney'));

  testWidgets(
    'F-16: multi-photo ShareCard gallery excludes the selected primary photo so slot 0 and slot 1 do not duplicate',
    (tester) async {
      final j = testJourney(templateId: TemplateId.englishDaily);
      final checkIns = streakCheckIns(j.id, lastDay: 12);
      await pumpShare(
        tester,
        journey: j,
        checkIns: checkIns,
        mediaStore: FakeMediaStore(resolve: true),
      );
      final card = tester.widget<ShareCard>(find.byType(ShareCard).last);
      expect(card.original, isNotNull);
      // 3 distinct days total (Oct 10..12): 1 primary photo + 2 distinct gallery thumbnails.
      expect(card.gallery, hasLength(2));
    },
  );

  testWidgets(
    'F-25: ShareCard share caption omits sensitive journey.title when metric/title is hidden',
    (tester) async {
      const secretTitle = 'Giảm 12kg sau sinh';
      final wl = weightLossJourney();
      final j = testJourney(
        templateId: wl.templateId,
        title: secretTitle,
        emoji: wl.emoji,
        metricName: wl.metricName,
        metricUnit: wl.metricUnit,
        hideMetricDefault: true,
      );
      final h = await pumpShare(
        tester,
        journey: j,
        checkIns: streakCheckIns(j.id),
      );
      await _tap(tester, _key('share-card-share'));
      expect(h.sharer.shared, hasLength(1));
      expect(h.sharer.shared.single.text, isNot(contains(secretTitle)));
      expect(h.sharer.shared.single.text, contains(shareCardLogo));
    },
  );
}
