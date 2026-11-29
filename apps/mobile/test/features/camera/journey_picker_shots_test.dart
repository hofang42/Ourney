// Renders four journeys: a pin and a title-prefix pair, at 1.35x text
// on 390x844, 360x844 and 375x667 in both app themes. Skipped unless
// OURNEY_SHOTS_DIR is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/camera/camera_providers.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_services.dart';
import 'package:ourney/features/camera/routes.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../checkin/fakes.dart';

final _sets = <String, List<Journey>>{
  '4': [
    testJourney(title: 'Tập gym', templateId: TemplateId.workout30),
    testJourney(
      id: 'j2',
      title: 'Daily English',
      templateId: TemplateId.englishDaily,
      start: const LocalDate(2026, 10, 10),
    ),
    testJourney(id: 'j3', title: 'Giảm cân', templateId: TemplateId.weightLoss),
    testJourney(
      id: 'j4',
      title: 'Daily Exercise',
      templateId: TemplateId.englishDaily,
    ),
  ],
};

Future<void> _loadFonts() async {
  for (final entry in <String, List<String>>{
    'BeVietnamPro': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['Bold', 'ExtraBold'],
    'SpaceMono': ['Regular', 'Bold'],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in entry.value) {
      final file = File('assets/fonts/${entry.key}-$weight.ttf');
      if (!file.existsSync()) continue;
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  }
  for (final name in ['BricolageGrotesque', 'SpaceGrotesk', 'Fraunces']) {
    final file = File('assets/fonts/$name-Variable.ttf');
    if (file.existsSync()) {
      await (FontLoader(name)..addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          ))
          .load();
    }
  }
}

void main() {
  testWidgets(
    'render the camera journey picker row',
    (tester) async {
      final out = Directory(Platform.environment['OURNEY_SHOTS_DIR']!);
      await tester.runAsync(() async {
        await out.create(recursive: true);
        await _loadFonts();
      });
      await withClock(Clock.fixed(testNowUtc), () async {
        for (final config in [
          (390.0, 844.0, 1.35),
          (360.0, 844.0, 1.35),
          (375.0, 667.0, 1.35),
        ]) {
          final (width, height, scale) = config;
          for (final brightness in Brightness.values) {
            for (final set in _sets.entries) {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              tester.view.devicePixelRatio = 1;
              tester.view.physicalSize = Size(width, height);
              final prefs = await testPrefs({
                CameraPrefs.permissionAsked: true,
              });
              final container = ProviderContainer(
                overrides: [
                  ...baseOverrides(
                    prefs: prefs,
                    journeys: FakeJourneyRepository(journeys: set.value),
                    checkIns: FakeCheckInRepository(
                      existing: [
                        // Two journeys already checked in today.
                        testCheckIn(testToday, journeyId: 'j2'),
                        testCheckIn(testToday, journeyId: 'j3', id: 'c3'),
                      ],
                    ),
                  ),
                  pinnedJourneyIdsProvider.overrideWith(
                    (ref) => Stream.value({'j1'}),
                  ),
                  cameraSessionFactoryProvider.overrideWithValue(
                    FakeCameraSession.new,
                  ),
                  galleryPickerProvider.overrideWithValue(FakeGalleryPicker()),
                  appSettingsOpenerProvider.overrideWithValue(
                    FakeSettingsOpener(),
                  ),
                ],
              );
              final key = GlobalKey();
              await tester.pumpWidget(
                RepaintBoundary(
                  key: key,
                  child: routedTestApp(
                    container: container,
                    routes: cameraRoutes,
                    initialLocation: '/capture',
                    log: RouteLog(),
                    brightness: brightness,
                  ),
                ),
              );
              for (var i = 0; i < 20; i++) {
                await tester.pump(const Duration(milliseconds: 50));
              }
              await tester.runAsync(() async {
                final boundary =
                    key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                File(
                  '${out.path}/camera_${set.key}j_${brightness.name}_${width.toInt()}x${height.toInt()}${scale > 1 ? '_text135' : ''}.png',
                ).writeAsBytesSync(bytes!.buffer.asUint8List());
                image.dispose();
              });
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox());
              container.dispose();
            }
          }
        }
      });
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    },
    skip: Platform.environment['OURNEY_SHOTS_DIR'] == null,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
