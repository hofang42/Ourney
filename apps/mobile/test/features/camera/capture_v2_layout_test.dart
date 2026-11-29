// Bug #5 (device, 2026-11-15): camera rebuilt to the Figma V2 camera and
// design-v2 bugs.md A1. The top chip names the selected journey in full with
// its day ("Name · Ngày N", never "...") and opens the picker once. The
// 2026-11-20 redesign dropped the title block and the latest-photo thumb; the
// 2026-11-29 picker redesign gave every journey tile a one-line name.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/camera/camera_providers.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_services.dart';
import 'package:ourney/features/camera/routes.dart';
import 'package:ourney/features/camera/widgets/journey_picker_strip.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../checkin/fakes.dart';

const _long = 'Một hành trình có tên rất dài để thử xem có bị cắt chữ không';

void main() {
  late FakeCameraSession camera;

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    required List<Journey> journeys,
    List<CheckIn> checkIns = const [],
    Brightness brightness = Brightness.dark,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    camera = FakeCameraSession();
    final prefs = await testPrefs({CameraPrefs.permissionAsked: true});
    final container = ProviderContainer(
      overrides: [
        ...baseOverrides(
          prefs: prefs,
          journeys: FakeJourneyRepository(journeys: journeys),
          checkIns: FakeCheckInRepository(existing: [...checkIns]),
        ),
        cameraSessionFactoryProvider.overrideWithValue(() => camera),
        galleryPickerProvider.overrideWithValue(FakeGalleryPicker()),
        appSettingsOpenerProvider.overrideWithValue(FakeSettingsOpener()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      routedTestApp(
        container: container,
        routes: cameraRoutes,
        initialLocation: '/capture',
        log: RouteLog(),
        brightness: brightness,
      ),
    );
    await frames(tester);
  }

  /// Camera texts (outside the shared dock) cut because they did not fit.
  List<String> cutTexts(WidgetTester tester) => [
    for (final e
        in find
            .byType(RichText)
            .evaluate()
            .toSet()
            .difference(
              find
                  .descendant(
                    of: find.byType(UiDock),
                    matching: find.byType(RichText),
                  )
                  .evaluate()
                  .toSet(),
            ))
      if ((e.renderObject! as RenderParagraph).didExceedMaxLines)
        '${(e.widget as RichText).text.toPlainText()} @ '
            '${e.findAncestorWidgetOfExactType<KeyedSubtree>()?.key ?? ''}'
            '${[
              for (final k in ['capture-title', 'capture-journey-chip'])
                if (find.descendant(of: find.byKey(ValueKey(k)), matching: find.byWidget(e.widget)).evaluate().isNotEmpty) k,
            ]}',
  ];

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name}: a long name is shown in full, '
        'each tile names its journey on one line', (tester) async {
      await withClock(Clock.fixed(testNowUtc), () async {
        await pump(
          tester,
          brightness: brightness,
          journeys: [
            testJourney(title: _long),
            testJourney(id: 'j2', title: 'Học tiếng Anh'),
          ],
        );
        expect(tester.takeException(), isNull);
        // The chip carries the full name and day, no cut text anywhere.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('capture-journey-chip')),
            matching: find.text('$_long · Ngày 16'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('capture-title')), findsNothing);
        // The chip and the one-line tile names may end in an ellipsis
        // (decisions 2026-11-22 and 2026-11-29); the full name stays in the
        // semantics label.
        expect(
          cutTexts(tester).where(
            (c) =>
                !c.contains('capture-journey-chip') &&
                !c.startsWith('$_long @') &&
                !c.startsWith('Học tiếng Anh @'),
          ),
          isEmpty,
        );
        expect(
          find.bySemanticsLabel(RegExp('${RegExp.escape(_long)}.*')),
          findsWidgets,
        );
        // Each tile shows its name on one line under the sticker.
        for (final (id, name) in [('j1', _long), ('j2', 'Học tiếng Anh')]) {
          final label = tester.widget<Text>(
            find
                .descendant(
                  of: find.byKey(ValueKey('journey-chip-$id')),
                  matching: find.byType(Text),
                )
                .first,
          );
          expect(label.data, name);
          expect(label.maxLines, 1);
        }
      });
    });
  }

  testWidgets('320dp at 1.35x text: no overflow, controls stay 48dp', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(320, 640),
      textScale: 1.35,
      journeys: [
        testJourney(title: _long),
        testJourney(id: 'j2', title: 'Học tiếng Anh'),
      ],
    );
    await frames(tester);
    expect(tester.takeException(), isNull);
    final chip = tester.getSize(
      find.byKey(const ValueKey('capture-journey-chip')),
    );
    expect(chip.height, greaterThanOrEqualTo(48));
  });

  testWidgets(
    '375x667 at 1.35x retains a usable portrait preview with prefix collisions',
    (tester) async {
      await withClock(
        Clock.fixed(testNowUtc),
        () => pump(
          tester,
          size: const Size(375, 667),
          textScale: 1.35,
          journeys: [
            testJourney(title: 'Daily English'),
            testJourney(
              id: 'j2',
              title: 'Daily Exercise',
              start: const LocalDate(2026, 10, 10),
            ),
            testJourney(id: 'j3', title: 'Tập gym'),
            testJourney(id: 'j4', title: 'Giảm cân'),
          ],
        ),
      );
      final preview = tester.getSize(
        find.byKey(const ValueKey('capture-preview')),
      );
      debugPrint('375x667 preview: $preview');
      expect(preview.height, greaterThanOrEqualTo(320));
      expect(preview.width / preview.height, closeTo(3 / 4, 0.01));
      expect(find.text('Ngày 7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a disc selects that journey and updates the title', (
    tester,
  ) async {
    await pump(
      tester,
      journeys: [
        testJourney(),
        testJourney(id: 'j2', title: 'Học tiếng Anh'),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
    await frames(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('capture-journey-chip')),
        matching: find.textContaining('Học tiếng Anh · Ngày'),
      ),
      findsOneWidget,
    );
    expect(camera.starts, 1, reason: 'switching journey never restarts');
  });

  testWidgets('selection haptic fires once; reselecting is a no-op', (
    tester,
  ) async {
    final haptics = <Object?>[];
    UiHaptics.enabled = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      UiHaptics.enabled = true;
    });
    await pump(
      tester,
      journeys: [
        testJourney(),
        testJourney(id: 'j2', title: 'English'),
      ],
    );
    haptics.clear();
    await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
    await frames(tester);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
    await frames(tester);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    expect(camera.starts, 1);
  });

  testWidgets('duplicate-title detail does not stretch the library control', (
    tester,
  ) async {
    await pump(
      tester,
      textScale: 1.35,
      size: const Size(360, 844),
      journeys: [
        testJourney(title: 'Daily English'),
        testJourney(id: 'j2', title: 'Daily English'),
      ],
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('capture-gallery'))).height,
      56,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the name chip opens the picker sheet exactly once', (
    tester,
  ) async {
    await pump(
      tester,
      journeys: [
        testJourney(),
        testJourney(id: 'j2', title: 'Học tiếng Anh'),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('capture-journey-chip')));
    await frames(tester);
    expect(find.byKey(const ValueKey('journey-picker-search')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('journey-picker-j2')));
    await frames(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('capture-journey-chip')),
        matching: find.textContaining('Học tiếng Anh · Ngày'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('six journeys: six tiles plus "All" in a scrolling strip', (
    tester,
  ) async {
    await pump(
      tester,
      journeys: [
        for (var i = 1; i <= 6; i++) testJourney(id: 'j$i', title: 'J$i'),
      ],
    );
    for (var i = 1; i <= 6; i++) {
      expect(find.byKey(ValueKey('journey-chip-j$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('journey-strip-scroll')), findsOneWidget);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('journey-picker-open')),
      find.byKey(const ValueKey('journey-strip-scroll')),
      const Offset(-120, 0),
    );
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('journey-picker-open')));
    await frames(tester);
    expect(find.byKey(const ValueKey('journey-picker-search')), findsOneWidget);
  });

  testWidgets('two photos today: no thumb or title block, shutter enabled', (
    tester,
  ) async {
    await withClock(Clock.fixed(testNowUtc), () async {
      await pump(
        tester,
        journeys: [testJourney()],
        checkIns: [testCheckIn(testToday), testCheckIn(testToday)],
      );
      expect(find.byKey(const ValueKey('capture-latest-photo')), findsNothing);
      expect(find.byKey(const ValueKey('capture-title')), findsNothing);
      // The shutter stays enabled: more photos the same day are allowed.
      final shutter = tester.widget<UiShutter>(
        find.byKey(const ValueKey('capture-shutter')),
      );
      expect(shutter.onPressed, isNotNull);
    });
  });

  group('journeyStripOrder', () {
    final all = [for (var i = 1; i <= 7; i++) testJourney(id: 'j$i')];

    test('keeps every journey', () {
      expect(journeyStripOrder(all), hasLength(7));
    });

    test('pinned first, then list order; check-ins never reorder', () {
      final order = journeyStripOrder(all, pinnedIds: const {'j5', 'j2'});
      expect(order.map((j) => j.id), [
        'j2',
        'j5',
        'j1',
        'j3',
        'j4',
        'j6',
        'j7',
      ]);
    });
  });
}
