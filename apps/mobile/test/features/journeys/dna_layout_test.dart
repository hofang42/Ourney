import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/journeys/l10n/generated/journeys_localizations.dart';
import 'package:ourney/features/journeys/ui/create/dna_pages.dart';
import 'package:ourney/features/journeys/ui/create/dna_questions.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

double _relativeLuminance(Color c) {
  double chan(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * chan(c.r) + 0.7152 * chan(c.g) + 0.0722 * chan(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Widget _host(
  Widget child, {
  required Brightness brightness,
  required double scale,
  required Locale locale,
  String? skinId,
  int variant = 0,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: OurneyTheme.build(brightness),
  locale: locale,
  localizationsDelegates: const [
    JourneysL10n.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: JourneysL10n.supportedLocales,
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(320, 640),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: skinId == null
            ? child
            : UiSkinScope(skinId: skinId, variant: variant, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'a trip longer than the longest journey says it was cut (B-B11)',
    (tester) async {
      DnaDates? value = DnaDates(DateTime(2026, 11, 20));
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => DnaDateRange(
              today: DateTime(2026, 11, 15),
              value: value,
              locale: 'en',
              onChanged: (v) => setState(() => value = v),
            ),
          ),
          brightness: Brightness.light,
          scale: 1,
          locale: const Locale('en'),
        ),
      );
      // 13 months on: Dec 2027, past 365 days after Nov 20 2026.
      for (var i = 0; i < 13; i++) {
        await tester.tap(find.byType(InkWell).last);
        await tester.pump();
      }
      await tester.tap(find.byKey(const ValueKey('dna-day-28')));
      await tester.pump();
      expect(find.byKey(const ValueKey('dna-dates-max-note')), findsOneWidget);
      expect(find.byKey(const ValueKey('dna-dates-min-note')), findsNothing);
      expect(dnaTripDays(value!.start, value!.end!), durationMax);
    },
  );

  testWidgets(
    'F-18: DnaDateRange selected date text uses onAccent with >= 4.5:1 contrast across skins and modes',
    (tester) async {
      for (final skin in uiSkins) {
        for (var v = 0; v < skin.variants.length; v++) {
          for (final b in Brightness.values) {
            await tester.pumpWidget(
              _host(
                DnaDateRange(
                  today: DateTime(2026, 11, 15),
                  value: DnaDates(
                    DateTime(2026, 11, 20),
                    DateTime(2026, 11, 25),
                  ),
                  locale: 'en',
                  onChanged: (_) {},
                ),
                brightness: b,
                scale: 1,
                locale: const Locale('en'),
                skinId: skin.id,
                variant: v,
              ),
            );
            await tester.pumpAndSettle();
            final uiTokens = skin.apply(
              b == Brightness.dark ? OurneyUi.dark : OurneyUi.light,
              variantIndex: v,
            );
            final cell = find.byKey(const ValueKey('dna-day-20'));
            final text = tester.widget<Text>(
              find.descendant(of: cell, matching: find.text('20')),
            );
            expect(text.style?.color, uiTokens.onAccent);
            expect(
              _contrastRatio(text.style!.color!, uiTokens.accent),
              greaterThanOrEqualTo(4.5),
              reason:
                  '${skin.id} v$v $b selected date text must be >= 4.5:1 on accent',
            );
          }
        }
      }
    },
  );

  for (final mode in Brightness.values) {
    testWidgets(
      'trip destination markers paint in the field and results in ${mode.name}',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(
            DnaPlacePicker(controller: controller, onChanged: (_) {}),
            brightness: mode,
            scale: 1,
            locale: const Locale('vi'),
          ),
        );
        final markers = find.byWidgetPredicate(
          (w) => w is OurneyIcon && w.name == 'map-pin',
        );
        final paintedSizes = <double>{};
        for (final element in markers.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final size = box.size;
          if (!paintedSizes.add(size.width)) continue;
          final painting = find.descendant(
            of: find.byElementPredicate((e) => e == element),
            matching: find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is OurneyIconPainter,
            ),
          );
          final painter = tester.widget<CustomPaint>(painting).painter!;
          await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            painter.paint(Canvas(recorder), size);
            final picture = recorder.endRecording();
            final frame = await picture.toImage(
              size.width.ceil(),
              size.height.ceil(),
            );
            final bytes = (await frame.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final pixels = [
              for (var i = 3; i < bytes.lengthInBytes; i += 4)
                bytes.getUint8(i),
            ].where((a) => a > 0);
            expect(pixels.length, greaterThan(20));
            frame.dispose();
            picture.dispose();
          });
        }
        expect(paintedSizes, containsAll([18.0, 20.0]));
      },
    );
  }

  test('weight setup has no ghost guide question', () {
    expect(dnaQuestionsFor(TemplateId.weightLoss).map((q) => q.key), [
      'goal',
      'weight',
    ]);
      }, timeout: const Timeout(Duration(seconds: 15)));

  final pages = <String, Widget Function()>{
    for (final t in TemplateId.values)
      for (final q in dnaQuestionsFor(t).where((q) => q.kind == DnaKind.choice))
        'choice-${t.wireName}-${q.key}': () => DnaChoiceList(
          question: q,
          value: q.choiceIds.first,
          onChanged: (_) {},
        ),
    'couple-ritual': () => DnaChoiceList(
      question: dnaCoupleQuestions.first,
      value: 'cook',
      onChanged: (_) {},
    ),
    'weight': () => DnaWeightPicker(
      weight: 120,
      hide: true,
      onWeight: (_) {},
      onHide: (_) {},
      onSkip: () {}),
    'place': () =>
        DnaPlacePicker(controller: TextEditingController(), onChanged: (_) {}),
    'dates': () => DnaDateRange(
      today: DateTime(2026, 11, 15),
      value: DnaDates(DateTime(2026, 11, 20), DateTime(2026, 11, 25)),
      locale: 'vi',
      onChanged: (_) {},
    ),
    'forge': () => const SizedBox(height: 400, child: DnaForge()),
  };
  for (final entry in pages.entries) {
    for (final b in Brightness.values) {
      for (final locale in const [Locale('vi'), Locale('en')]) {
        testWidgets(
          'DNA ${entry.key} fits 320dp at 1.35x (${b.name}, $locale)',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(320, 640);
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              _host(entry.value(), brightness: b, scale: 1.35, locale: locale),
            );
            await tester.pump(const Duration(milliseconds: 300));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
