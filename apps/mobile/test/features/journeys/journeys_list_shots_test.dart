// Hub photo-strip screenshots. Skipped unless OURNEY_SHOTS_DIR is set.
// OURNEY_SHOTS_TAG can override the default "strip" file prefix.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

final String? _shotsDir = () {
  final raw = Platform.environment['OURNEY_SHOTS_DIR']?.trim();
  return (raw == null || raw.isEmpty) ? null : raw;
}();

final String _tag = Platform.environment['OURNEY_SHOTS_TAG'] ?? 'strip';

Future<void> _loadFonts() async {
  const fontMap = <String, List<String>>{
    'BeVietnamPro': [
      'assets/fonts/BeVietnamPro-Regular.ttf',
      'assets/fonts/BeVietnamPro-Medium.ttf',
      'assets/fonts/BeVietnamPro-SemiBold.ttf',
      'assets/fonts/BeVietnamPro-Bold.ttf',
    ],
    'BricolageGrotesque': ['assets/fonts/BricolageGrotesque-Variable.ttf'],
    'SpaceGrotesk': ['assets/fonts/SpaceGrotesk-Variable.ttf'],
    'SpaceMono': [
      'assets/fonts/SpaceMono-Regular.ttf',
      'assets/fonts/SpaceMono-Bold.ttf',
    ],
  };
  for (final entry in fontMap.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final file = File(path);
      if (file.existsSync()) {
        loader.addFont(
          Future.value(ByteData.view(file.readAsBytesSync().buffer)),
        );
      }
    }
    await loader.load();
  }
}

/// Serves bundled sample photos by check-in storage path.
class _SampleMediaStore implements MediaStore {
  _SampleMediaStore(this.photos);

  final Map<String, String> photos;

  @override
  Future<String> localFileFor(String storagePath) async {
    final path = photos[storagePath];
    if (path != null) return File(path).absolute.path;
    throw const OurneyException(OurneyErrorCode.notFound);
  }
}

class _Fx {
  const _Fx(
    this.id,
    this.title,
    this.template, {
    required this.day,
    this.total,
    this.streak = 0,
    this.done = false,
    this.kind = JourneyKind.solo,
    this.couple = false,
    this.photos = const [],
  });

  final String id;
  final String title;
  final TemplateId template;
  final int day;
  final int? total;
  final int streak;
  final bool done;
  final JourneyKind kind;
  final bool couple;
  final List<String> photos;

  Journey journey() {
    final start = testToday.addDays(-(day - 1));
    return Journey(
      id: id,
      ownerId: 'u1',
      kind: couple ? JourneyKind.group : kind,
      templateId: template,
      title: title,
      emoji: '',
      startDate: start,
      durationDays: total,
      timezone: testTz,
      visibility: defaultVisibilityFor(couple ? JourneyKind.group : kind),
      status: JourneyStatus.active,
      maxMembers: couple ? 2 : 10,
      coupleSelfName: couple ? 'Mai' : null,
      couplePartnerName: couple ? 'Khoa' : null,
    );
  }

  List<CheckIn> checkIns() {
    // A streak of [streak] days ending today (done) or yesterday.
    final last = done ? testToday : testToday.addDays(-1);
    final n = done && streak == 0 ? 1 : streak;
    return [
      for (var i = 0; i < n && i < day; i++)
        if (!(i == 0 && !done && day == 1)) testCheckIn(id, last.addDays(-i)),
    ];
  }
}

const _four = [
  _Fx(
    'w30',
    '30-day workout',
    TemplateId.workout30,
    day: 3,
    total: 30,
    streak: 3,
    done: true,
    photos: ['assets/samples/workout_30/01.webp'],
  ),
  _Fx(
    'en1',
    'Daily English',
    TemplateId.englishDaily,
    day: 7,
    total: 360,
    streak: 2,
    photos: [
      'assets/samples/ielts_study/08.webp',
      'assets/samples/ielts_study/01.webp',
    ],
  ),
  _Fx(
    'wl',
    'Weight loss',
    TemplateId.weightLoss,
    day: 15,
    total: 360,
    streak: 2,
    photos: [
      'assets/samples/weight_loss/02.webp',
      'assets/samples/weight_loss/cover.webp',
    ],
  ),
  _Fx(
    'en2',
    'Daily English',
    TemplateId.englishDaily,
    day: 15,
    total: 30,
    streak: 3,
    kind: JourneyKind.group,
    photos: [
      'assets/samples/ielts_study/09.webp',
      'assets/samples/ielts_study/10.webp',
      'assets/samples/ielts_study/08.webp',
    ],
  ),
];

const _twelve = [
  ..._four,
  _Fx(
    'run',
    'Chạy bộ sáng',
    TemplateId.workout30,
    day: 21,
    total: 30,
    streak: 9,
    done: true,
    photos: [
      'assets/samples/morning_run/01.webp',
      'assets/samples/workout_30/01.webp',
    ],
  ),
  _Fx(
    'read',
    'Đọc 10 trang mỗi ngày',
    TemplateId.custom,
    day: 40,
    streak: 12,
    photos: [
      'assets/samples/reading_10_pages/02.webp',
      'assets/samples/reading_10_pages/01.webp',
      'assets/samples/reading_10_pages/03.webp',
      'assets/samples/reading_10_pages/04.webp',
    ],
  ),
  _Fx(
    'dalat',
    'Đà Lạt tháng 10',
    TemplateId.travel,
    day: 4,
    total: 7,
    streak: 4,
    done: true,
    photos: ['assets/samples/travel_dalat/02.webp'],
  ),
  _Fx(
    'us',
    'Hai đứa mình',
    TemplateId.custom,
    day: 18,
    total: 100,
    streak: 5,
    couple: true,
    photos: [
      'assets/samples/couple_rituals/01.webp',
      'assets/samples/couple_rituals/02.webp',
    ],
  ),
  _Fx('ielts', 'IELTS 7.0', TemplateId.englishDaily, day: 2, total: 60),
  _Fx(
    'eat',
    'Ăn sạch 30 ngày',
    TemplateId.weightLoss,
    day: 9,
    total: 30,
    streak: 1,
    done: true,
  ),
  _Fx(
    'gym',
    'Gym với hội',
    TemplateId.workout30,
    day: 12,
    total: 90,
    streak: 6,
    kind: JourneyKind.group,
  ),
  _Fx(
    'plant',
    'Cây sen đá',
    TemplateId.custom,
    day: 33,
    streak: 2,
    done: true,
    photos: [
      'assets/samples/reading_10_pages/04.webp',
      'assets/samples/reading_10_pages/03.webp',
    ],
  ),
];

Future<void> _pumpFixture(
  WidgetTester tester,
  List<_Fx> fx, {
  required Size size,
  required Brightness brightness,
  double textScale = 1,
}) async {
  final js = [for (final f in fx) f.journey()];
  final checkIns = <CheckIn>[];
  final photos = <String, String>{};
  for (final f in fx) {
    final entries = f.checkIns();
    checkIns.addAll(entries);
    if (f.photos.isEmpty) continue;
    for (final (index, entry) in entries.indexed) {
      final path = f.photos[index % f.photos.length];
      photos[entry.photoPath] = path;
      photos[entry.thumbPath] = path;
    }
  }
  await pumpJourneys(
    tester,
    journeys: FakeJourneyRepository(
      journeys: js,
      memberships: {for (final j in js) j.id: testMembership(j)},
    ),
    checkIns: FakeCheckInRepository(checkIns),
    mediaStore: _SampleMediaStore(photos),
  );
  tester.view.physicalSize = size;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await _settlePhotos(tester);
}

Future<void> _settlePhotos(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    for (var f = 0; f < 6; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// Scrolls the hub so the "your journeys" heading sits near the top.
Future<void> _scrollToList(WidgetTester tester) async {
  final heading = find.byKey(const ValueKey('hub-section-heading'));
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey('journeys-list')),
        matching: find.byType(Scrollable),
      )
      .first;
  final position = tester.state<ScrollableState>(scrollable).position;
  final dy = tester.getTopLeft(heading).dy;
  position.jumpTo(
    (position.pixels + dy - 56).clamp(0.0, position.maxScrollExtent),
  );
  await _settlePhotos(tester);
}

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final size = view.size;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size, pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory(_shotsDir!)..createSync(recursive: true);
    File('${dir.path}/$_tag-$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  const sizes = {'390': Size(390, 844), '360': Size(360, 780)};
  for (final MapEntry(key: w, value: size) in sizes.entries) {
    for (final b in Brightness.values) {
      final theme = b.name;
      testWidgets(
        'shots $w $theme',
        skip: _shotsDir == null,
        timeout: const Timeout(Duration(minutes: 3)),
        (tester) async {
          await _loadFonts();
          await _pumpFixture(tester, _four, size: size, brightness: b);
          await _shot(tester, '4-top-$w-$theme');
          await _scrollToList(tester);
          await _shot(tester, '4-list-$w-$theme');

          await _pumpFixture(tester, _twelve, size: size, brightness: b);
          await _scrollToList(tester);
          await _shot(tester, '12-list-$w-$theme');

          final search = find.byKey(const ValueKey('journeys-list-search'));
          if (search.evaluate().isNotEmpty) {
            await tester.enterText(search, 'english');
            await _settlePhotos(tester);
            await _shot(tester, '12-search-$w-$theme');
            final chip = find.byKey(const ValueKey('journeys-type-workout'));
            await tester.ensureVisible(chip);
            await tester.pump();
            await tester.tap(chip);
            await tester.enterText(search, '');
            await _settlePhotos(tester);
            await _shot(tester, '12-filter-$w-$theme');
            await tester.enterText(search, 'yoga');
            await _settlePhotos(tester);
            await _shot(tester, '12-empty-$w-$theme');
          }
          await _unmount(tester);
        },
      );
    }
  }

  testWidgets(
    'shots 360 x1.35',
    skip: _shotsDir == null,
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      await _loadFonts();
      for (final b in Brightness.values) {
        for (final fixture in [_four, _twelve]) {
          await _pumpFixture(
            tester,
            fixture,
            size: const Size(360, 780),
            brightness: b,
            textScale: 1.35,
          );
          await _scrollToList(tester);
          await _shot(tester, '${fixture.length}-list-360x1.35-${b.name}');
        }
      }
      await _unmount(tester);
    },
  );
}
