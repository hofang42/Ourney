import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/ui/ui.dart';

Widget host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(390, 844),
}) {
  return MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
    child: MaterialApp(
      theme: OurneyTheme.build(brightness),
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    ),
  );
}

OurneyUi paletteOf(Brightness b) =>
    b == Brightness.dark ? OurneyUi.dark : OurneyUi.light;

BoxDecoration decorOf(WidgetTester t, Finder f) =>
    (t.widget<Container>(f).decoration! as BoxDecoration);

void main() {
  testWidgets('pasting a complete OTP filters digits and submits one change', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    final changes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': '12 34-56'};
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(host(UiOtpField(controller: controller, focusNode: focus, digitLabel: 'code', onChanged: changes.add)));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, '123456');
    expect(changes, ['123456']);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    focus.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('person row with actions is named once, actions keep nodes', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      host(
        UiPersonRow(
          name: 'Lan',
          title: 'Lan Nguyen',
          subtitle: 'Moi tham gia',
          onPressed: () {},
          actions: [
            UiButton(
              label: 'Accept',
              compact: true,
              expand: false,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Lan Nguyen')), findsOneWidget);
    expect(find.bySemanticsLabel('Accept'), findsOneWidget);
    handle.dispose();
  });

  for (final b in Brightness.values) {
    final ui = paletteOf(b);
    group('V2 sticker kit ($b)', () {
      testWidgets('chip: selected is brand + ink label, 44 visual in 48 hit', (
        t,
      ) async {
        await t.pumpWidget(
          host(
            Column(
              children: [
                UiChip(label: 'Off', onPressed: () {}),
                UiChip(label: 'On', selected: true, onPressed: () {}),
              ],
            ),
            brightness: b,
          ),
        );
        final containers = outlined(find.byType(UiChip));
        final off = decorOf(t, containers.at(0));
        final on = decorOf(t, containers.at(1));
        expect(off.color, ui.surface);
        expect(on.color, ui.brand);
        expect(
          (on.border! as Border).top,
          BorderSide(color: ui.outline, width: UiBorder.thin),
        );
        expect(
          t
              .widget<Text>(
                find.descendant(
                  of: find.byType(UiChip).at(1),
                  matching: find.text('On'),
                ),
              )
              .style!
              .color,
          ui.onBrand,
        );
        expect(t.getSize(containers.at(0)).height, 44);
        expect(t.getSize(find.byType(UiPressable).first).height, 48);
        // 3dp hard shadow on a selectable chip.
        final shadowTransform = t.widget<Transform>(
          find
              .descendant(
                of: find.byType(UiPressable).first,
                matching: find.byType(Transform),
              )
              .first,
        );
        final shadowVec = shadowTransform.transform.getTranslation();
        expect(Offset(shadowVec.x, shadowVec.y), const Offset(3, 3));
      });

      testWidgets('tag has the 1.5dp outline', (t) async {
        await t.pumpWidget(host(const UiTag(label: 'Tag'), brightness: b));
        final d = decorOf(
          t,
          find.descendant(
            of: find.byType(UiTag),
            matching: find.byType(Container),
          ),
        );
        expect((d.border! as Border).top.width, UiBorder.thin);
        expect(d.boxShadow, isNull);
      });

      testWidgets('card: outline, radius, shadow, sticker press', (t) async {
        var taps = 0;
        await t.pumpWidget(
          host(
            UiCard(onPressed: () => taps++, child: const Text('Card')),
            brightness: b,
          ),
        );
        final box = outlined(find.byType(UiCard));
        final d = decorOf(t, box.first);
        expect(d.borderRadius, BorderRadius.circular(16));
        expect((d.border! as Border).top.width, 2);
        final shadowTransform = t.widget<Transform>(
          find
              .descendant(
                of: find.byType(UiPressable),
                matching: find.byType(Transform),
              )
              .first,
        );
        final shadowVec = shadowTransform.transform.getTranslation();
        expect(Offset(shadowVec.x, shadowVec.y), const Offset(4, 4));
        final before = t.getTopLeft(box.first);
        final g = await t.startGesture(t.getCenter(box.first));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        expect(t.getTopLeft(box.first) - before, const Offset(4, 4));
        await g.up();
        await t.pumpAndSettle();
        expect(taps, 1);
        expect(t.getTopLeft(box.first), before);
      });

      testWidgets('static card carries the hard shadow, menu is 16dp', (
        t,
      ) async {
        await t.pumpWidget(
          host(
            Column(
              children: [
                const UiCard(child: Text('x')),
                UiMenuSurface(
                  children: [UiMenuItem(label: 'Item', onPressed: () {})],
                ),
              ],
            ),
            brightness: b,
          ),
        );
        final card = decorOf(
          t,
          find.descendant(
            of: find.byType(UiCard),
            matching: find.byType(Container),
          ),
        );
        expect(card.boxShadow!.single.color, ui.hardShadowColor);
        final menu = decorOf(
          t,
          find
              .descendant(
                of: find.byType(UiMenuSurface),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(menu.borderRadius, BorderRadius.circular(16));
        expect(menu.boxShadow!.single.offset, const Offset(4, 4));
        expect(
          t.getSize(find.byType(UiMenuItem)).height,
          greaterThanOrEqualTo(48),
        );
      });

      testWidgets('text field: label, radius, outline, error under field', (
        t,
      ) async {
        final c = TextEditingController();
        await t.pumpWidget(
          host(
            UiTextField(label: 'Email', controller: c, error: 'Sai email'),
            brightness: b,
          ),
        );
        expect(find.text('Email'), findsOneWidget);
        expect(find.text('Sai email'), findsOneWidget);
        final deco = t.widget<TextField>(find.byType(TextField)).decoration!;
        final border = deco.enabledBorder! as OutlineInputBorder;
        expect(border.borderRadius, BorderRadius.circular(16));
        expect(border.borderSide.width, 1.5);
        expect(border.borderSide.color, ui.danger);
        expect(
          t.getTopLeft(find.text('Sai email')).dy,
          greaterThan(t.getBottomLeft(find.byType(TextField)).dy - 1),
        );
      });

      testWidgets(
        'text field: 52dp, 1.5dp border, no shadow, 2dp accent focus',
        (t) async {
          final c = TextEditingController();
          final f = FocusNode();
          await t.pumpWidget(
            host(
              UiTextField(label: 'Ten', controller: c, focusNode: f),
              brightness: b,
            ),
          );
          InputDecoration deco() =>
              t.widget<TextField>(find.byType(TextField)).decoration!;
          expect(t.getSize(find.byType(TextField)).height, 52);
          final rest = deco().enabledBorder! as OutlineInputBorder;
          expect(rest.borderSide.color, ui.fieldBorder);
          expect(rest.borderSide.width, 1.5);
          final focus = deco().focusedBorder! as OutlineInputBorder;
          expect(focus.borderSide.color, ui.accent);
          expect(focus.borderSide.width, 2);
          expect(find.byKey(const ValueKey('ui-field-ring')), findsNothing);
          // No hard shadow anywhere around the field.
          expect(
            find.descendant(
              of: find.byType(UiTextField),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).boxShadow?.isNotEmpty ==
                        true,
              ),
            ),
            findsNothing,
          );
        },
      );

      testWidgets('text field: pill search uses a capsule outline', (t) async {
        final c = TextEditingController();
        await t.pumpWidget(
          host(
            UiTextField(label: 'Tim', controller: c, pill: true),
            brightness: b,
          ),
        );
        final deco = t.widget<TextField>(find.byType(TextField)).decoration!;
        expect(
          (deco.enabledBorder! as OutlineInputBorder).borderRadius,
          BorderRadius.circular(999),
        );
      });

      testWidgets('caption field: label-less, rounded, counter on demand', (
        t,
      ) async {
        final c = TextEditingController();
        await t.pumpWidget(
          host(
            UiCaptionField(
              controller: c,
              semanticLabel: 'Caption',
              hint: 'Today?',
              counter: '121/140',
              counterKey: const ValueKey('cc'),
            ),
            brightness: b,
          ),
        );
        final deco = t.widget<TextField>(find.byType(TextField)).decoration!;
        expect(deco.fillColor, ui.fill);
        expect(deco.hintText, 'Today?');
        final rest = deco.enabledBorder! as OutlineInputBorder;
        expect(rest.borderRadius, BorderRadius.circular(16));
        expect(rest.borderSide.width, 1.5);
        expect(
          (deco.focusedBorder! as OutlineInputBorder).borderSide.color,
          ui.accent,
        );
        expect(
          t.getSize(find.byType(TextField)).height,
          greaterThanOrEqualTo(52),
        );
        expect(find.text('121/140'), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField)).textInputAction,
          TextInputAction.done,
        );
      });

      testWidgets('otp: 48x52 boxes, 8 gap, 2dp accent active, error outline', (
        t,
      ) async {
        final c = TextEditingController();
        final f = FocusNode();
        var error = false;
        late StateSetter set;
        await t.pumpWidget(
          host(
            StatefulBuilder(
              builder: (_, s) {
                set = s;
                return UiOtpField(
                  controller: c,
                  focusNode: f,
                  digitLabel: 'code',
                  hasError: error,
                );
              },
            ),
            brightness: b,
          ),
        );
        Finder box(int i) => find.byKey(ValueKey('ui-otp-box-$i'));
        expect(t.getSize(box(0)), const Size(48, 52));
        expect(t.getTopLeft(box(1)).dx - t.getTopRight(box(0)).dx, 8);
        f.requestFocus();
        await t.pump();
        await t.enterText(find.byType(TextField), '12');
        await t.pump();
        expect(find.text('1'), findsOneWidget);
        BoxDecoration d(int i) => decorOf(t, box(i));
        expect(d(2).boxShadow, isNull);
        expect((d(2).border! as Border).top.color, ui.accent);
        expect((d(2).border! as Border).top.width, 2);
        expect(d(0).boxShadow, isNull);
        expect((d(0).border! as Border).top.color, ui.fieldBorder);
        expect((d(0).border! as Border).top.width, 1.5);
        expect(d(0).borderRadius, BorderRadius.circular(10));
        set(() => error = true);
        await t.pump();
        expect((d(0).border! as Border).top.color, ui.danger);
        expect(
          t.widget<Text>(find.text('1')).style!.fontFamily,
          UiFonts.spaceGrotesk,
        );
        expect(t.widget<Text>(find.text('1')).style!.fontSize, 28);
      });

      testWidgets('switch row: 46x27 track, 18 thumb, brand when on', (
        t,
      ) async {
        var v = false;
        late StateSetter set;
        await t.pumpWidget(
          host(
            StatefulBuilder(
              builder: (_, s) {
                set = s;
                return UiSwitchRow(
                  label: 'Nhac nho',
                  value: v,
                  onChanged: (x) => set(() => v = x),
                );
              },
            ),
            brightness: b,
          ),
        );
        const track = ValueKey('ui-switch-track');
        expect(t.getSize(find.byKey(track)), const Size(46, 27));
        expect(
          t.getSize(find.byKey(const ValueKey('ui-switch-thumb'))).width,
          18,
        );
        expect(
          t.getSize(find.byType(UiPressable)).height,
          greaterThanOrEqualTo(48),
        );
        await t.tap(find.byType(UiSwitchRow));
        await t.pumpAndSettle();
        expect(v, isTrue);
        final d =
            t.widget<AnimatedContainer>(find.byKey(track)).decoration!
                as BoxDecoration;
        expect(d.color, ui.brand);
        expect((d.border! as Border).top.width, 1.5);
      });

      testWidgets('back header: 44 outlined button in a 48 hit area', (
        t,
      ) async {
        var back = 0;
        await t.pumpWidget(
          host(
            UiBackHeader(
              onBack: () => back++,
              backLabel: 'Quay lai',
              title: 'Hanh trinh',
            ),
            brightness: b,
          ),
        );
        final btn = find.byKey(const ValueKey('ui-bar-icon-button'));
        expect(t.getSize(btn), const Size(44, 44));
        final d = decorOf(t, btn);
        expect(d.shape, BoxShape.circle);
        expect((d.border! as Border).top.width, 1.5);
        expect(t.getSize(find.byType(UiPressable)), const Size(48, 48));
        final bar = decorOf(
          t,
          find
              .descendant(
                of: find.byType(UiBackHeader),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(
          (bar.border! as Border).bottom,
          BorderSide(color: ui.ink.withValues(alpha: 0.12)),
        );
        expect(t.widget<Text>(find.text('Hanh trinh')).style!.fontSize, 27);
        await t.tap(btn);
        expect(back, 1);
      });

      testWidgets('top bar glass flag defaults off', (t) async {
        await t.pumpWidget(
          host(const UiTopBar(title: 'Hom nay'), brightness: b),
        );
        expect(find.byType(BackdropFilter), findsNothing);
        await t.pumpWidget(
          host(const UiTopBar(title: 'Hom nay', glass: true), brightness: b),
        );
        expect(find.byType(BackdropFilter), findsOneWidget);
      });

      testWidgets('keyboard focus ring on a chip', (t) async {
        await t.pumpWidget(
          host(
            UiChip(label: 'Focus', onPressed: () {}),
            brightness: b,
          ),
        );
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final ring = t
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .where((d) {
              final dec = d.decoration;
              return dec is BoxDecoration &&
                  dec.border is Border &&
                  (dec.border! as Border).top.color == ui.focus &&
                  (dec.border! as Border).top.width == 3;
            });
        expect(ring, isNotEmpty);
      });

      testWidgets('no overflow at 1.35x text on 320dp', (t) async {
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final c = TextEditingController();
        final f = FocusNode();
        await t.pumpWidget(
          host(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const UiBackHeader(
                  onBack: _noop,
                  backLabel: 'Quay lai',
                  title: 'Mot tieu de rat dai de kiem tra cat chu Viet',
                  subtitle: 'Phu de cung kha dai de kiem tra',
                ),
                UiTopBar(
                  title: 'Mot tieu de rat dai de kiem tra cat chu',
                  actions: [
                    UiBarIconButton(
                      icon: Icons.add_rounded,
                      label: 'Them',
                      onPressed: () {},
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    UiChip(
                      label: 'Mot nhan chip kha dai de kiem tra cat chu',
                      selected: true,
                      onPressed: () {},
                    ),
                    const UiTag(label: 'Tag rat dai de kiem tra cat chu viet'),
                  ],
                ),
                UiCard(onPressed: () {}, child: const Text('Noi dung the')),
                UiRow(
                  title: 'Mot dong rat dai de kiem tra cat chu tieng Viet',
                  onPressed: () {},
                  sticker: true,
                ),
                UiTextField(
                  label: 'Ten dang nhap',
                  controller: c,
                  error: 'Loi kha dai de kiem tra xuong dong tren man hinh nho',
                ),
                UiOtpField(controller: c, focusNode: f, digitLabel: 'code'),
                UiSwitchRow(
                  label: 'Mot cai dat co nhan rat dai de kiem tra xuong dong',
                  subtitle: 'Mo ta',
                  value: true,
                  onChanged: (_) {},
                ),
              ],
            ),
            brightness: b,
            textScale: 1.35,
            size: const Size(320, 640),
          ),
        );
        await t.pump();
        expect(t.takeException(), isNull);
      });
    });
  }

  testWidgets('UiOtpField with 8 cells fits a 288dp-wide area', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = TextEditingController();
    final f = FocusNode();
    addTearDown(c.dispose);
    addTearDown(f.dispose);
    await t.pumpWidget(
      host(
        UiOtpField(controller: c, focusNode: f, digitLabel: 'code', length: 8),
        size: const Size(320, 640),
      ),
    );
    expect(t.takeException(), isNull);
    final last = t.getTopRight(find.byKey(const ValueKey('ui-otp-box-7')));
    expect(last.dx, lessThanOrEqualTo(320 - 16));
    expect(t.getTopLeft(find.byKey(const ValueKey('ui-otp-box-0'))).dx, 16);
  });
}

void _noop() {}

/// Containers inside [of] that draw an outline (skips AnimatedContainer's
/// internal shadow/translate container).
Finder outlined(Finder of) => find.descendant(
  of: of,
  matching: find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration! as BoxDecoration).border != null,
  ),
);
