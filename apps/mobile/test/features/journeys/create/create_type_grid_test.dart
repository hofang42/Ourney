import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/features/journeys/l10n/generated/journeys_localizations.dart';
import 'package:ourney/features/journeys/ui/create/create_type_grid.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../journeys_fakes.dart';

const _types = [
  ('weight_loss', 'weight', TemplateId.weightLoss),
  ('english_daily', 'study', TemplateId.englishDaily),
  ('workout_30', 'workout', TemplateId.workout30),
  ('travel', 'trip', TemplateId.travel),
  ('couple', 'couple', TemplateId.custom),
  ('custom', 'custom', TemplateId.custom),
];

Future<void> _loadFonts() async {
  const families = {
    'BeVietnamPro': [
      'BeVietnamPro-Regular.ttf',
      'BeVietnamPro-Medium.ttf',
      'BeVietnamPro-SemiBold.ttf',
      'BeVietnamPro-Bold.ttf',
    ],
    'BricolageGrotesque': ['BricolageGrotesque-Variable.ttf'],
    'SpaceGrotesk': ['SpaceGrotesk-Variable.ttf'],
    'SpaceMono': ['SpaceMono-Regular.ttf', 'SpaceMono-Bold.ttf'],
  };
  for (final MapEntry(key: family, value: files) in families.entries) {
    final loader = FontLoader(family);
    for (final name in files) {
      final bytes = File('assets/fonts/$name').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _tile(String template) => _key('template-$template');
Finder _within(Finder tile, Finder child) =>
    find.descendant(of: tile, matching: child);

Future<void> _open(WidgetTester tester) async {
  await pumpJourneys(tester, location: AppRoutes.journeyNew);
}

Future<void> _viewport(
  WidgetTester tester, {
  required Size size,
  required double scale,
  required Brightness brightness,
}) async {
  tester.view.physicalSize = size;
  tester.platformDispatcher
    ..textScaleFactorTestValue = scale
    ..platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tapping Couple selects it and the CTA opens its questions', (
    tester,
  ) async {
    await _open(tester);
    final check = _key('type-selected-check');
    final choose = _key('create-choose');
    final weight = _tile('weight_loss');
    final couple = _tile('couple');
    expect(_within(weight, check), findsOneWidget);

    await tester.ensureVisible(couple);
    await tester.pumpAndSettle();
    await tester.tap(couple);
    await tester.pumpAndSettle();
    expect(_within(weight, check), findsNothing);
    expect(_within(couple, check), findsOneWidget);
    expect(find.text('Bước 1/5'), findsOneWidget);
    expect(tester.widget<UiButton>(choose).label, 'Chọn Cặp đôi');

    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.text('Bước 2/5'), findsOneWidget);
    expect(_key('dna-page-ritual'), findsOneWidget);
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 1.35), (390.0, 1.5)]) {
    testWidgets('one column at ${width.toInt()}dp x$scale', (tester) async {
      await _open(tester);
      await _viewport(
        tester,
        size: Size(width, 844),
        scale: scale,
        brightness: Brightness.light,
      );
      final first = tester.getRect(_tile(_types.first.$1));
      var previousBottom = first.top;
      for (final (template, type, _) in _types) {
        final tile = tester.getRect(_tile(template));
        expect(tile.left, closeTo(first.left, 0.01));
        expect(tile.width, closeTo(first.width, 0.01));
        expect(tile.top, greaterThanOrEqualTo(previousBottom));
        final frame = find
            .ancestor(
              of: _key('type-preview-$type'),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Container && widget.clipBehavior != Clip.none,
              ),
            )
            .first;
        final preview = tester.getSize(frame);
        expect(preview.height, closeTo(128, 0.01));
        previousBottom = tile.bottom;
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, height) in [(320, 568), (360, 780), (390, 844)]) {
    for (final scale in [1.0, 1.35]) {
      for (final brightness in Brightness.values) {
        testWidgets('fits ${width}dp x$scale in ${brightness.name}', (
          tester,
        ) async {
          await _open(tester);
          await _viewport(
            tester,
            size: Size(width.toDouble(), height.toDouble()),
            scale: scale,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          final import = _key('create-import-link');
          await tester.ensureVisible(import);
          await tester.pumpAndSettle();
          expect(import.hitTestable(), findsOneWidget);
          expect(_key('create-choose').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('each tile and the flow header follow their skins', (
    tester,
  ) async {
    await _open(tester);
    final grid = tester.widget<CreateTypeGrid>(find.byType(CreateTypeGrid));
    for (final option in grid.items) {
      final tile = tester.element(_tile(option.keyName));
      expect(UiSkinScope.of(tile).skin.id, uiSkinIdFor(option.skinId));
    }
    final couple = _tile('couple');
    await tester.ensureVisible(couple);
    await tester.pumpAndSettle();
    await tester.tap(couple);
    await tester.pumpAndSettle();
    final header = tester.element(_key('create-step-label'));
    expect(UiSkinScope.of(header).skin.id, 'couple');
  });

  testWidgets('each tile is one labeled button with its selected state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final l10n = JourneysL10n.of(tester.element(find.byType(CreateTypeGrid)));
    final labels = [
      '${l10n.journeys_type_weight}. ${l10n.journeys_typeGet_weight}.',
      '${l10n.journeys_type_study}. ${l10n.journeys_typeGet_study}.',
      '${l10n.journeys_type_workout}. ${l10n.journeys_typeGet_workout}.',
      '${l10n.journeys_type_trip}. ${l10n.journeys_typeGet_trip}.',
      '${l10n.journeys_type_couple}. ${l10n.journeys_typeGet_couple}.',
      '${l10n.journeys_type_custom}. ${l10n.journeys_typeGet_custom}.',
    ];
    for (var index = 0; index < _types.length; index++) {
      final finder = find.bySemanticsLabel(
        '${labels[index]} ${l10n.journeys_typePreviewSample}.',
      );
      expect(finder, findsOneWidget);
      final node = tester.getSemantics(finder);
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isSelected == Tristate.isTrue, index == 0);
      expect(node.childrenCount, 0);
    }
    handle.dispose();
  });

  testWidgets('preview photos use only approved assets', (tester) async {
    await _open(tester);
    const allowed = {
      'workout_30/01',
      'morning_run/01',
      'travel_dalat/02',
      'couple_rituals/01',
      'couple_rituals/02',
      'reading_10_pages/01',
      'reading_10_pages/02',
      'reading_10_pages/03',
      'reading_10_pages/04',
      'weight_loss/02',
    };
    final images = tester.widgetList<Image>(
      _within(find.byType(CreateTypeGrid), find.byType(Image)),
    );
    expect(images, isNotEmpty);
    for (final image in images) {
      final provider = image.image;
      expect(provider, isA<ResizeImage>());
      final resized = provider as ResizeImage;
      expect(resized.width, lessThanOrEqualTo(200));
      final asset = resized.imageProvider as AssetImage;
      expect(
        allowed.map((name) => 'assets/samples/$name.webp'),
        contains(asset.assetName),
      );
      expect(image.excludeFromSemantics, isTrue);
    }
  });

  for (final locale in const [Locale('vi'), Locale('en')]) {
    testWidgets('picker names match the list chips in ${locale.languageCode}', (
      tester,
    ) async {
      final journeys = [
        for (final (template, _, id) in _types)
          testJourney(
            id: template,
            title: 'Journey $template',
            templateId: id,
            kind: template == 'couple' ? JourneyKind.group : JourneyKind.solo,
            maxMembers: template == 'couple' ? 2 : 10,
            startDate: testToday.addDays(-4),
            durationDays: 30,
          ),
      ];
      final harness = await pumpJourneys(
        tester,
        locale: locale,
        journeys: FakeJourneyRepository(
          journeys: journeys,
          memberships: {for (final j in journeys) j.id: testMembership(j)},
        ),
      );
      final labels = {
        for (final (template, type, _) in _types)
          template: tester.widget<UiChip>(_key('journeys-type-$type')).label,
      };
      await harness.go(tester, AppRoutes.journeyNew);
      for (final MapEntry(key: template, value: label) in labels.entries) {
        expect(_within(_tile(template), find.text(label)), findsOneWidget);
      }
    });
  }

  // Last: the real fonts stay registered for the rest of the file once
  // loaded, and the test font's square glyphs are far wider than the app's.
  group('with app fonts', () {
    setUpAll(_loadFonts);

    testWidgets('six previews appear in order with a 12dp column gap', (
      tester,
    ) async {
      await _open(tester);
      const columns = 2;
      for (var index = 0; index < _types.length; index++) {
        final (template, type, _) = _types[index];
        final tile = _tile(template);
        expect(tile, findsOneWidget);
        expect(_within(tile, _key('type-preview-$type')), findsOneWidget);
        final rect = tester.getRect(tile);
        if (index.isOdd) {
          final left = tester.getRect(_tile(_types[index - 1].$1));
          expect(rect.top, closeTo(left.top, 0.01));
          expect(rect.left - left.right, closeTo(12, 0.01));
        }
        if (index >= columns) {
          final above = tester.getRect(_tile(_types[index - columns].$1));
          expect(rect.left, closeTo(above.left, 0.01));
          expect(rect.top, greaterThan(above.bottom));
        }
      }
    });

    for (final locale in const [Locale('vi'), Locale('en')]) {
      testWidgets('all tiles "you get" fit 2 lines across widths and scales in '
          '${locale.languageCode}', (tester) async {
        await pumpJourneys(
          tester,
          location: AppRoutes.journeyNew,
          locale: locale,
        );
        for (final width in [360.0, 375.0, 390.0, 412.0, 430.0]) {
          for (final scale in [1.0, 1.1, 1.15, 1.2, 1.25, 1.3]) {
            await _viewport(
              tester,
              size: Size(width, 844),
              scale: scale,
              brightness: Brightness.light,
            );
            if (width == 360 && scale == 1.0) {
              expect(
                tester.getRect(_tile(_types[1].$1)).top,
                closeTo(tester.getRect(_tile(_types[0].$1)).top, 0.01),
                reason: '360dp x1.0 should retain two columns',
              );
            }
            final l10n = JourneysL10n.of(
              tester.element(find.byType(CreateTypeGrid)),
            );
            for (final (template, type, _) in _types) {
              final tile = _tile(template);
              final selected = _within(
                tile,
                _key('type-selected-check'),
              ).evaluate().isNotEmpty;
              final text = _within(tile, find.text(createTypeGet(l10n, type)));
              final paragraph = tester.renderObject<RenderParagraph>(text);
              final painter =
                  TextPainter(
                    text: paragraph.text,
                    maxLines: 2,
                    textDirection: paragraph.textDirection,
                    locale: paragraph.locale,
                    textScaler: paragraph.textScaler,
                  )..layout(
                    maxWidth:
                        paragraph.constraints.maxWidth - (selected ? 0 : 3),
                  );
              expect(
                painter.didExceedMaxLines,
                isFalse,
                reason:
                    '$template at ${width.toInt()}dp x$scale in '
                    '${locale.languageCode}',
              );
              painter.dispose();
            }
            expect(tester.takeException(), isNull);
          }
        }
      });
    }
  });
}
