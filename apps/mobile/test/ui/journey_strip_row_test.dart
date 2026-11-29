import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7'];
const _rowLabel = 'Nhật ký, 2 ảnh trong 6 ngày qua';
const _snapLabel = 'Chụp ảnh hôm nay cho Nhật ký';
const _todayLabel = 'Hôm nay';
const _title = 'Nhật ký hành trình dài để kiểm tra khi chữ lớn';
const _meta = 'Tiếng Anh · Ngày 7/30 · Riêng tư · Từ 10/10';

Widget _host(
  Widget child, {
  double width = 390,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: OurneyTheme.build(brightness),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: UiSpace.gutter(width),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

UiJourneyStripRow _row({
  List<UiStripCell>? past,
  UiStripToday? today,
  VoidCallback? onSnap,
  VoidCallback? onTap,
  String? emptyHint,
  bool loading = false,
  int? streak = 7,
}) => UiJourneyStripRow(
  badge: 'study',
  title: _title,
  meta: _meta,
  streak: streak,
  past: past ?? [for (final day in _weekdays) UiStripCell(weekday: day)],
  today:
      today ?? UiStripToday.pending(onSnap: onSnap ?? () {}, label: _snapLabel),
  todayLabel: _todayLabel,
  emptyHint: emptyHint,
  loading: loading,
  onTap: onTap,
  semanticLabel: _rowLabel,
);

Finder _icon(String name) =>
    find.byWidgetPredicate((w) => w is OurneyIcon && w.name == name);

void main() {
  for (final (width, count) in [
    (320.0, 4),
    (360.0, 5),
    (390.0, 6),
    (430.0, 6),
  ]) {
    testWidgets('shows the latest $count past days at ${width}dp', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_row(), width: width));

      for (var i = 0; i < _weekdays.length; i++) {
        expect(
          find.text(_weekdays[i]),
          i < _weekdays.length - count ? findsNothing : findsOneWidget,
        );
      }
      expect(find.text(_todayLabel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('row and today are distinct accessible touch targets', (
    tester,
  ) async {
    var opens = 0;
    var snaps = 0;
    await tester.pumpWidget(
      _host(_row(onTap: () => opens++, onSnap: () => snaps++)),
    );

    final row = find.bySemanticsLabel(_rowLabel);
    final snap = find.bySemanticsLabel(_snapLabel);
    expect(row, findsOneWidget);
    expect(snap, findsOneWidget);
    final rowNode = tester.getSemantics(row);
    final snapNode = tester.getSemantics(snap);
    expect(rowNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(snapNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(snapNode.parent, same(rowNode.parent));
    expect(find.bySemanticsLabel(_todayLabel), findsNothing);
    expect(find.bySemanticsLabel(_weekdays.last), findsNothing);
    expect(tester.getSize(snap), const Size.square(52));

    await tester.tap(snap);
    expect(snaps, 1);
    expect(opens, 0);
    await tester.tapAt(
      tester.getRect(find.text(_weekdays.last)).topCenter - const Offset(0, 23),
    );
    expect(snaps, 1);
    expect(opens, 1);
  });

  testWidgets('snap presses in by 4dp over its small resting shadow', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_row()));
    final icon = _icon('camera');
    final shadow = find.byKey(const ValueKey('ui-pressable-static-shadow'));
    final before = tester.getTopLeft(icon);
    final shadowBefore = tester.getTopLeft(shadow);
    final tap = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(UiMotion.press);
    expect(tester.getTopLeft(icon) - before, const Offset(4, 4));
    expect(tester.getTopLeft(shadow) - shadowBefore, const Offset(1, 1));
    await tap.up();
    await tester.pump();
    await tester.pump(UiMotion.press);
    expect(tester.getTopLeft(icon), before);
  });

  testWidgets('done today shows a check and stays part of the row tap target', (
    tester,
  ) async {
    var opens = 0;
    await tester.pumpWidget(
      _host(
        _row(
          today: const UiStripToday.done(image: ColoredBox(color: Colors.grey)),
          onTap: () => opens++,
          streak: 0,
        ),
      ),
    );

    final check = _icon('check');
    expect(check, findsOneWidget);
    expect(find.bySemanticsLabel(_snapLabel), findsNothing);
    expect(_icon('camera'), findsNothing);
    expect(_icon('flame'), findsNothing);
    expect(find.text(_todayLabel), findsOneWidget);
    await tester.tap(check);
    expect(opens, 1);
  });

  testWidgets('first day shows the hint and keeps today on the right', (
    tester,
  ) async {
    const hint = 'Ảnh đầu tiên sẽ nằm ở ô này.';
    await tester.pumpWidget(_host(_row()));
    final today = _icon('camera');
    final right = tester.getTopRight(today).dx;
    await tester.pumpWidget(_host(_row(past: const [], emptyHint: hint)));
    expect(find.text(hint), findsOneWidget);
    expect(find.text(_weekdays.last), findsNothing);
    expect(tester.getTopRight(today).dx, right);
  });

  testWidgets('loading shows six fill cells and keeps the snap action', (
    tester,
  ) async {
    const hint = 'Ảnh đầu tiên sẽ nằm ở ô này.';
    await tester.pumpWidget(
      _host(_row(past: const [], emptyHint: hint, loading: true)),
    );

    final ui = tester.element(find.byType(UiJourneyStripRow)).ui;
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == ui.fill,
      ),
      findsNWidgets(6),
    );
    expect(find.text(hint), findsNothing);
    expect(_icon('camera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed JourneyPhoto shows the type pastel in its cell', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('journey-strip-photo-');
    addTearDown(dir.deleteSync);
    final missing = '${dir.path}/unreadable.png';
    final pastel = UiTypeBadge.pastelFor('study');
    await tester.pumpWidget(
      _host(
        _row(
          past: [
            UiStripCell(
              weekday: 'T7',
              image: JourneyPhoto(
                checkIn: CheckIn(
                  id: 'c1',
                  journeyId: 'j1',
                  userId: 'u1',
                  localDate: const LocalDate(2026, 11, 28),
                  capturedAt: DateTime(2026, 11, 28, 12),
                  photoPath: 'photo.png',
                  thumbPath: 'thumb.png',
                  localPhotoFile: missing,
                ),
                fallback: ColoredBox(
                  color: pastel,
                  child: const Center(
                    child: OurneyIcon(name: 'type-study', size: 22),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(find.byType(JourneyPhoto), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(JourneyPhoto),
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == pastel,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(JourneyPhoto),
        matching: _icon('type-study'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final width in [320.0, 360.0]) {
      testWidgets('handles 1.35x text at ${width}dp in ${brightness.name}', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(_row(), width: width, textScale: 1.35, brightness: brightness),
        );

        expect(tester.widget<Text>(find.text(_title)).maxLines, 1);
        expect(tester.widget<Text>(find.text(_meta)).maxLines, 2);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('secondary labels are hidden above 1.6x text scale', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_row(), width: 320, textScale: 1.65));
    expect(find.text(_todayLabel), findsNothing);
    expect(find.text(_weekdays.last), findsNothing);
    expect(_icon('camera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
