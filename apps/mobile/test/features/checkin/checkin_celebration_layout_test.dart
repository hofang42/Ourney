import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/localization.dart';
import 'package:ourney/app/theme/app_theme.dart';
import 'package:ourney/features/camera/camera_providers.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_screen.dart';
import 'package:ourney/features/camera/capture_services.dart'
    show galleryPickerProvider;
import 'package:ourney/features/checkin/checkin_progress.dart';
import 'package:ourney/features/checkin/checkin_receipt.dart';
import 'package:ourney/features/checkin/checkin_success.dart';
import 'package:ourney/ui/ui.dart' show OurneyIcon;
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart' show testPrefs;
import 'fakes.dart';

Future<void> _writeShot(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['OURNEY_SHOTS_DIR'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Widget _app(
  Widget home, {
  required Locale locale,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: locale,
  theme: buildAppTheme(brightness),
  localizationsDelegates: ourneyLocalizationsDelegates,
  supportedLocales: ourneySupportedLocales,
  home: home,
);

void main() {
  setUpAll(() async {
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    for (final family in {
      'BeVietnamPro': [
        'BeVietnamPro-Regular',
        'BeVietnamPro-SemiBold',
        'BeVietnamPro-Bold',
      ],
      'BricolageGrotesque': ['BricolageGrotesque-Variable'],
      'SpaceGrotesk': ['SpaceGrotesk-Variable'],
      'SpaceMono': ['SpaceMono-Regular'],
    }.entries) {
      final loader = FontLoader(family.key);
      for (final file in family.value) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });
  for (final day in [1, 7, 30, 60]) {
    for (final large in [false, true]) {
      testWidgets(
        'streak and heading hold their position on day $day, large=$large',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = large
              ? const Size(320, 568)
              : const Size(390, 844);
          tester.platformDispatcher.textScaleFactorTestValue = large ? 2 : 1;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final milestone = switch (day) {
            1 => null,
            7 => Milestone.sevenDays,
            30 => Milestone.thirtyDays,
            _ => Milestone.completed,
          };
          final journey = testJourney(
            start: testToday.addDays(1 - day),
            durationDays: 60,
          );
          final outcome = CheckInOutcome(
            checkIn: testCheckIn(testToday),
            firstEntry: day == 1,
            streakBefore: day - 1,
            streakAfter: day,
            milestone: milestone,
          );
          Widget host({bool invite = false}) => ProviderScope(
            child: _app(
              CheckinSuccessView(
                journey: journey,
                outcome: outcome,
                haptics: false,
                onDone: () {},
                onShare: () {},
                onReminder: invite ? () {} : null,
              ),
              locale: const Locale('vi'),
            ),
          );
          await tester.pumpWidget(host());
          final row = find.byKey(const ValueKey('checkin-streak'));
          final flame = find
              .descendant(of: row, matching: find.byType(OurneyIcon))
              .first;
          final unit = find
              .descendant(of: row, matching: find.byType(Text))
              .last;
          final headline = find
              .byWidgetPredicate(
                (w) => w is Semantics && w.properties.header == true,
              )
              .first;
          final badge = find.byKey(const ValueKey('checkin-seal-art'));
          if (milestone == Milestone.completed) {
            expect(find.text('Về đích rồi!'), findsOneWidget);
          }
          final anchors = [flame, unit, headline, badge];
          final start = anchors.map(tester.getCenter).toList();
          var elapsed = 0;
          for (final ms in [180, 320, 540, 699, 700, 701, 960, 1600]) {
            await tester.pump(Duration(milliseconds: ms - elapsed));
            elapsed = ms;
            if (day == 1 && ms == 320) {
              await tester.pumpWidget(host(invite: true));
            }
            for (var i = 0; i < anchors.length; i++) {
              expect(
                (tester.getCenter(anchors[i]) - start[i]).distance,
                lessThan(.01),
                reason: 'anchor $i moved at $ms ms',
              );
            }
          }
          expect(
            find.byKey(ValueKey('seal-${milestone?.name ?? "first"}')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: row, matching: find.text('$day')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('checkin-done')).hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpAndSettle();
        },
      );
    }
  }

  for (final reduced in [false, true]) {
    testWidgets('orange check draws once, reduced motion = $reduced', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(
            disableAnimations: reduced,
            accessibleNavigation: true,
          );
      addTearDown(tester.view.reset);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      var closed = 0;
      final journey = testJourney(start: testToday);
      Widget host({bool invite = false}) => ProviderScope(
        child: _app(
          CheckinSuccessView(
            journey: journey,
            outcome: CheckInOutcome(
              checkIn: testCheckIn(testToday),
              firstEntry: true,
              streakBefore: 0,
              streakAfter: 1,
            ),
            haptics: false,
            onDone: () => closed++,
            onShare: () {},
            onReminder: invite ? () {} : null,
          ),
          locale: const Locale('vi'),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpWidget(host());
      final seal = find.byKey(const ValueKey('checkin-minimal-dot'));
      final done = find.byKey(const ValueKey('checkin-done'));
      double scale() => tester.widget<Transform>(seal).transform.storage[0];
      final origin = tester.getCenter(seal);
      final action = tester.getRect(done);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('checkin-streak')),
          matching: find.text('0'),
        ),
        findsNothing,
      );
      expect(scale(), closeTo(reduced ? 1 : .86, .001));
      await tester.pump(const Duration(milliseconds: 280));
      expect(scale(), closeTo(reduced ? 1 : 1.07, .001));
      expect(tester.getCenter(seal), origin);
      // The existing CTA slides up by 6 dp on entry. The seal must not
      // shift its hit target beyond that transition.
      expect(tester.getRect(done).contains(action.center), isTrue);
      expect(done.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 140));
      expect(scale(), closeTo(reduced ? 1 : .98, .001));
      await tester.pump(const Duration(milliseconds: 550));
      expect(scale(), closeTo(1, .001));
      await tester.pumpWidget(host(invite: true));
      await tester.pump(const Duration(milliseconds: 280));
      expect(scale(), closeTo(1, .001));
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      expect(done.hitTestable(), findsOneWidget);
      await tester.tap(done);
      expect(closed, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final sample in [
    (
      first: true,
      locale: 'vi',
      size: const Size(390, 844),
      scale: 1.0,
      name: 'first-vi-tall',
    ),
    (
      first: true,
      locale: 'vi',
      size: const Size(390, 844),
      scale: 1.0,
      name: 'first-vi-dark',
    ),
    (
      first: false,
      locale: 'en',
      size: const Size(390, 844),
      scale: 1.0,
      name: 'week-en-tall',
    ),
    (
      first: true,
      locale: 'en',
      size: const Size(320, 568),
      scale: 2.0,
      name: 'first-en-small-200',
    ),
    (
      first: false,
      locale: 'vi',
      size: const Size(320, 568),
      scale: 2.0,
      name: 'week-vi-small-200',
    ),
  ]) {
    testWidgets('celebration geometry, reading and Done: ${sample.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = sample.size;
      tester.platformDispatcher.textScaleFactorTestValue = sample.scale;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            disableAnimations: true,
            accessibleNavigation: true,
          );
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final journey = testJourney(
        start: testToday.addDays(sample.first ? 0 : -6),
      );
      final boundary = GlobalKey();
      var closed = false;
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ProviderScope(
            child: _app(
              CheckinSuccessView(
                journey: journey,
                outcome: CheckInOutcome(
                  checkIn: testCheckIn(testToday),
                  firstEntry: sample.first,
                  milestone: sample.first ? null : Milestone.sevenDays,
                  streakBefore: sample.first ? 0 : 6,
                  streakAfter: sample.first ? 1 : 7,
                ),
                haptics: false,
                onDone: () => closed = true,
                onShare: () {},
              ),
              locale: Locale(sample.locale),
              brightness: sample.name.endsWith('dark')
                  ? Brightness.dark
                  : Brightness.light,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final seal = find.byKey(const ValueKey('checkin-minimal-dot'));
      final done = find.byKey(const ValueKey('checkin-done'));
      expect(tester.getSize(seal).width, greaterThanOrEqualTo(110));
      expect(
        tester.getRect(done).bottom,
        lessThanOrEqualTo(sample.size.height),
      );
      if (sample.scale == 1) {
        final last = find.text(
          sample.locale == 'vi'
              ? 'Chỉ mình bạn xem được ảnh này.'
              : 'Only you can see this one.',
        );
        final center =
            (tester.getRect(seal).top + tester.getRect(last).bottom) / 2;
        expect(center, closeTo(tester.getRect(done).top / 2, 75));
      }
      expect(
        find.byKey(const ValueKey('checkin-milestone-confetti')),
        findsNothing,
      );
      await _writeShot(tester, boundary, sample.name);
      await tester.tap(done);
      expect(closed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'ordinary save receipt remains readable on the camera',
    (tester) => withClock(Clock.fixed(testNowUtc), () async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final journey = testJourney(
        start: testToday.addDays(-1),
        title: 'Daily walk',
      );
      final gallery = FakeGalleryPicker(null);
      final container = ProviderContainer(
        overrides: [
          ...baseOverrides(
            prefs: await testPrefs({CameraPrefs.permissionAsked: true}),
            journeys: FakeJourneyRepository(journeys: [journey]),
            checkIns: FakeCheckInRepository(
              existing: [
                testCheckIn(testToday.addDays(-1)),
                testCheckIn(testToday),
              ],
            ),
          ),
          galleryPickerProvider.overrideWithValue(gallery),
          cameraSessionFactoryProvider.overrideWithValue(
            () => FakeCameraSession(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: UncontrolledProviderScope(
            container: container,
            child: _app(
              CaptureScreen(initialJourneyId: journey.id),
              locale: const Locale('en'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      showCheckinSaveReceipt(
        tester.element(find.byType(CaptureScreen)),
        journey: journey,
        outcome: CheckInOutcome(
          checkIn: testCheckIn(testToday),
          streakBefore: 1,
          streakAfter: 2,
        ),
      );
      // Attach the destination banner, mount its ticker, then let it fully enter.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final label = find.text('Photo saved');
      final labelRect = tester.getRect(label);
      expect(labelRect.top, greaterThanOrEqualTo(0));
      expect(labelRect.bottom, lessThan(844));
      expect(
        label.hitTestable(),
        findsOneWidget,
        reason: 'The receipt label must paint inside the viewport: $labelRect',
      );
      expect(find.text('Only you can see this one.'), findsOneWidget);
      expect(find.byType(CheckinSuccessView), findsNothing);
      final receipt = tester.getRect(find.byType(MaterialBanner));
      for (final key in ['capture-gallery', 'capture-shutter']) {
        final control = find.byKey(ValueKey(key));
        expect(receipt.overlaps(tester.getRect(control)), isFalse, reason: key);
        expect(control.hitTestable(), findsOneWidget, reason: key);
      }
      await _writeShot(tester, boundary, 'ordinary-en-camera');
      await tester.tap(find.byKey(const ValueKey('capture-gallery')));
      await tester.pumpAndSettle();
      expect(gallery.calls, 1);
      expect(find.byKey(const ValueKey('checkin-save-receipt')), findsNothing);
      expect(tester.takeException(), isNull);
    }),
  );
}
