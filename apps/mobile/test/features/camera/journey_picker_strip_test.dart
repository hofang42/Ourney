// Camera journey picker redesign (2026-11-29): labelled rounded-square
// tiles, an accent ring on the selected one, a check on journeys already
// checked in today, same-name journeys told apart by their day, and a strip
// that scrolls and keeps the selected journey in view.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/localization.dart';
import 'package:ourney/features/camera/widgets/journey_picker_strip.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../checkin/fakes.dart';

/// testNowUtc is 2026-10-16: a journey started 2026-10-01 is on day 16, one
/// started 2026-10-10 on day 7.
final _english16 = testJourney(
  id: 'e16',
  title: 'Daily English',
  templateId: TemplateId.englishDaily,
);
final _english7 = testJourney(
  id: 'e7',
  title: ' daily  english ',
  templateId: TemplateId.englishDaily,
  start: const LocalDate(2026, 10, 10),
);
final _gym = testJourney(title: 'Tập gym', templateId: TemplateId.workout30);
final _weight = testJourney(
  id: 'w',
  title: 'Giảm cân',
  templateId: TemplateId.weightLoss,
);

Finder _tile(String id) => find.byKey(ValueKey('journey-chip-$id'));

String _label(WidgetTester tester, String id) => tester
    .widget<Text>(
      find.descendant(of: _tile(id), matching: find.byType(Text)).first,
    )
    .data!;

double _ringOpacity(WidgetTester tester, String id) => tester
    .widget<AnimatedOpacity>(
      find.descendant(
        of: _tile(id),
        matching: find.byKey(const ValueKey('journey-tile-ring')),
      ),
    )
    .opacity;

class _Host extends StatefulWidget {
  const _Host({
    required this.journeys,
    required this.selectedId,
    this.shot = const {},
    this.pinned = const {},
    this.onOpenAll,
  });

  final List<Journey> journeys;
  final String selectedId;
  final Set<String> shot;
  final Set<String> pinned;
  final VoidCallback? onOpenAll;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String selected = widget.selectedId;
  final taps = <String>[];

  @override
  Widget build(BuildContext context) => JourneyPickerStrip(
    journeys: widget.journeys,
    selectedId: selected,
    now: testNowUtc,
    accent: const Color(0xFF4ADE80),
    shotTodayIds: widget.shot,
    pinnedIds: widget.pinned,
    onSelect: (id) => setState(() {
      taps.add(id);
      selected = id;
    }),
    onOpenAll: widget.onOpenAll ?? () {},
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 238,
  double screen = 390,
  double textScale = 1,
  Brightness brightness = Brightness.dark,
  bool reduceMotion = false,
  Locale locale = const Locale('vi'),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(screen, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: ourneyLocalizationsDelegates,
      supportedLocales: ourneySupportedLocales,
      theme: OurneyTheme.build(brightness),
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: appChild!,
      ),
      home: Scaffold(
        backgroundColor: UiCamera.bg,
        body: Center(
          child: Builder(
            builder: (context) => SizedBox(
              width: width,
              height: journeyStripHeight(
                context,
                journeys: child is _Host ? child.journeys : const [],
              ),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('each tile shows its title on one line', (tester) async {
    await _pump(tester, _Host(journeys: [_gym, _weight], selectedId: 'j1'));
    expect(_label(tester, 'j1'), 'Tập gym');
    expect(_label(tester, 'w'), 'Giảm cân');
    final text = tester.widget<Text>(
      find.descendant(of: _tile('j1'), matching: find.byType(Text)).first,
    );
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('same-name journeys retain titles and add their day', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _Host(journeys: [_english16, _gym, _english7], selectedId: 'j1'),
    );
    expect(find.text('Ngày 16'), findsOneWidget);
    expect(_label(tester, 'e16'), 'Daily English');
    expect(find.text('Ngày 7'), findsOneWidget);
    expect(_label(tester, 'e7'), 'daily  english');
    expect(_label(tester, 'j1'), 'Tập gym');
    // The screen reader still hears the full title.
    expect(tester.getSemantics(_tile('e7')).label, contains('daily  english'));
    handle.dispose();
  });

  testWidgets('English: same-name pair reads "Day N"', (tester) async {
    await _pump(
      tester,
      _Host(journeys: [_english16, _english7], selectedId: 'e16'),
      locale: const Locale('en'),
    );
    expect(find.text('Day 16'), findsOneWidget);
    expect(_label(tester, 'e16'), 'Daily English');
    expect(find.text('Day 7'), findsOneWidget);
    expect(_label(tester, 'e7'), 'daily  english');
  });

  testWidgets('same title and day show their start date', (tester) async {
    await _pump(
      tester,
      _Host(
        journeys: [
          testJourney(id: 'b', title: 'Daily English'),
          testJourney(id: 'a', title: 'Daily English'),
        ],
        selectedId: 'a',
      ),
      locale: const Locale('en'),
    );
    expect(find.text('Daily English'), findsNWidgets(2));
    expect(
      find.descendant(of: _tile('a'), matching: find.text('From 01/10')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _tile('b'), matching: find.text('From 01/10')),
      findsOneWidget,
    );
  });

  testWidgets('Vietnamese same-day fallback uses the start date', (
    tester,
  ) async {
    await _pump(
      tester,
      _Host(
        journeys: [
          testJourney(id: 'a', title: 'Daily English'),
          testJourney(id: 'b', title: 'Daily Exercise'),
        ],
        selectedId: 'a',
      ),
    );
    expect(find.text('T\u1eeb 01/10'), findsNWidgets(2));
  });

  testWidgets('matching visible prefixes add days and reserve their height', (
    tester,
  ) async {
    await _pump(
      tester,
      _Host(
        journeys: [
          _english16,
          testJourney(
            id: 'exercise',
            title: 'Daily Exercise',
            start: const LocalDate(2026, 10, 10),
          ),
        ],
        selectedId: 'e16',
      ),
      textScale: 1.35,
    );
    expect(find.text('Ngày 16'), findsOneWidget);
    expect(find.text('Ngày 7'), findsOneWidget);
    final strip = tester.getRect(find.byType(JourneyPickerStrip));
    expect(
      tester.getRect(find.text('Ngày 7')).bottom,
      lessThanOrEqualTo(strip.bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('only pinned tiles show a 12dp Ourney pin beside the check', (
    tester,
  ) async {
    await _pump(
      tester,
      _Host(
        journeys: [_gym, _weight],
        selectedId: 'j1',
        pinned: const {'w'},
        shot: const {'w'},
      ),
    );
    final pin = find.byKey(const ValueKey('journey-tile-pin'));
    expect(pin, findsOneWidget);
    expect(find.descendant(of: _tile('w'), matching: pin), findsOneWidget);
    final icon = tester.widget<OurneyIcon>(
      find.descendant(of: pin, matching: find.byType(OurneyIcon)),
    );
    expect(icon.name, 'pin');
    expect(icon.size, 12);
    // Unknown names silently paint nothing; the cue needs real geometry.
    expect(ourneyIconPath(icon.name)?.getBounds().isEmpty, isFalse);
    expect(
      tester.getTopLeft(pin).dx,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('journey-tile-done'))).dx,
      ),
    );
  });

  testWidgets('tapping a tile selects it and moves the ring', (tester) async {
    await _pump(tester, _Host(journeys: [_gym, _weight], selectedId: 'j1'));
    expect(_ringOpacity(tester, 'j1'), 1);
    expect(_ringOpacity(tester, 'w'), 0);
    await tester.tap(_tile('w'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.state<_HostState>(find.byType(_Host)).taps, ['w']);
    expect(_ringOpacity(tester, 'j1'), 0);
    expect(_ringOpacity(tester, 'w'), 1);
    // Selection is not colour only: the name gets bolder and brighter.
    final style = tester
        .widget<AnimatedDefaultTextStyle>(
          find.descendant(
            of: _tile('w'),
            matching: find.byType(AnimatedDefaultTextStyle),
          ),
        )
        .style;
    expect(style.fontWeight, FontWeight.w700);
    expect(style.color, UiCamera.ink);
  });

  testWidgets('a check marks only the journeys checked in today', (
    tester,
  ) async {
    await _pump(
      tester,
      _Host(journeys: [_gym, _weight], selectedId: 'j1', shot: const {'w'}),
    );
    Finder done(String id) => find.descendant(
      of: _tile(id),
      matching: find.byKey(const ValueKey('journey-tile-done')),
    );
    expect(done('w'), findsOneWidget);
    expect(done('j1'), findsNothing);
  });

  testWidgets('semantics: title, day, check-in state, selected, button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _Host(
        journeys: [_gym, _weight],
        selectedId: 'j1',
        shot: const {'w'},
        pinned: const {'w'},
      ),
    );
    expect(
      tester.getSemantics(_tile('w')),
      isSemantics(
        label: 'Giảm cân, Ngày 16, Đã check-in hôm nay, Đã ghim',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
        isSelected: false,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    expect(
      tester.getSemantics(_tile('j1')),
      isSemantics(
        label: 'Tập gym, Ngày 16, Chưa check-in hôm nay',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('two journeys fit: centred, no scrolling', (tester) async {
    await _pump(tester, _Host(journeys: [_gym, _weight], selectedId: 'j1'));
    expect(find.byKey(const ValueKey('journey-strip-scroll')), findsNothing);
    expect(find.byKey(const ValueKey('journey-picker-open')), findsNothing);
  });

  testWidgets('twelve journeys: scrolls, keeps the selected one in view, '
      'ends with "All"', (tester) async {
    final handle = tester.ensureSemantics();
    final many = [
      for (var i = 1; i <= 12; i++)
        testJourney(id: 'j$i', title: 'Hành trình $i'),
    ];
    var opened = 0;
    await _pump(
      tester,
      _Host(journeys: many, selectedId: 'j11', onOpenAll: () => opened++),
      width: 216,
      screen: 360,
    );
    final strip = tester.getRect(find.byType(JourneyPickerStrip));
    final selected = tester.getRect(_tile('j11'));
    expect(strip.contains(selected.center), isTrue);
    expect(selected.left, greaterThanOrEqualTo(strip.left));
    expect(selected.right, lessThanOrEqualTo(strip.right));
    // The edge with more tiles behind it fades.
    expect(find.byKey(const ValueKey('journey-strip-fade')), findsOneWidget);

    // Selecting the first journey from elsewhere scrolls back to it.
    await tester.drag(
      find.byKey(const ValueKey('journey-strip-scroll')),
      const Offset(2000, 0),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_tile('j2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final j2 = tester.getRect(_tile('j2'));
    expect(j2.left, greaterThanOrEqualTo(strip.left));
    expect(j2.right, lessThanOrEqualTo(strip.right));

    await tester.dragUntilVisible(
      find.byKey(const ValueKey('journey-picker-open')),
      find.byKey(const ValueKey('journey-strip-scroll')),
      const Offset(-150, 0),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('journey-picker-open')));
    expect(opened, 1);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('journey-picker-open')))
          .label,
      'Tất cả hành trình (12)',
    );
    handle.dispose();
  });

  testWidgets('reordering and resizing keep the selected journey visible', (
    tester,
  ) async {
    final many = [
      for (var i = 1; i <= 9; i++) testJourney(id: 'j$i', title: 'Journey $i'),
    ];
    await _pump(tester, _Host(journeys: many, selectedId: 'j8'), width: 280);
    final reordered = [many[7], ...many.where((j) => j.id != 'j8')];
    await _pump(
      tester,
      _Host(journeys: reordered, selectedId: 'j8'),
      width: 216,
    );
    final strip = tester.getRect(find.byType(JourneyPickerStrip));
    final selected = tester.getRect(_tile('j8'));
    expect(selected.left, greaterThanOrEqualTo(strip.left));
    expect(selected.right, lessThanOrEqualTo(strip.right));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinned journeys come first; check-ins never reorder', (
    tester,
  ) async {
    final order = journeyStripOrder(
      [_gym, _weight, _english16],
      pinnedIds: const {'e16'},
    );
    expect(order.map((j) => j.id), ['e16', 'j1', 'w']);
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name}: 360dp at 1.35x text fits, tiles stay '
        '48dp, names keep line height 1.3', (tester) async {
      await _pump(
        tester,
        _Host(
          journeys: [_english16, _gym, _english7, _weight],
          selectedId: 'j1',
          shot: const {'e16'},
        ),
        width: 216,
        screen: 360,
        textScale: 1.35,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      for (final id in ['e16', 'j1', 'e7', 'w']) {
        final size = tester.getSize(_tile(id));
        expect(size.width, greaterThanOrEqualTo(48), reason: id);
        expect(size.height, greaterThanOrEqualTo(48), reason: id);
      }
      final style = tester
          .widget<AnimatedDefaultTextStyle>(
            find.descendant(
              of: _tile('e7'),
              matching: find.byType(AnimatedDefaultTextStyle),
            ),
          )
          .style;
      expect(style.height, 1.3);
      // The tile column fits the strip height at this scale.
      final strip = tester.getRect(find.byType(JourneyPickerStrip));
      final text = tester.getRect(
        find.descendant(of: _tile('e7'), matching: find.byType(Text)).last,
      );
      expect(text.bottom, lessThanOrEqualTo(strip.bottom + 0.01));
    });
  }

  testWidgets('Reduce Motion: the ring switches without animating', (
    tester,
  ) async {
    await _pump(
      tester,
      _Host(journeys: [_gym, _weight], selectedId: 'j1'),
      reduceMotion: true,
    );
    final ring = tester.widget<AnimatedOpacity>(
      find.descendant(
        of: _tile('j1'),
        matching: find.byKey(const ValueKey('journey-tile-ring')),
      ),
    );
    expect(ring.duration, Duration.zero);
    await tester.tap(_tile('w'));
    await tester.pump();
    expect(_ringOpacity(tester, 'w'), 1);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
