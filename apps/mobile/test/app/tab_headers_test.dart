import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/ui/ui.dart';

import '../features/journeys/journeys_fakes.dart';
import 'test_helpers.dart';

/// Every Dock root tab shares one header: the kit [UiTopBar], no back
/// button. Text titles follow the app's heading convention: lowercase with a
/// trailing period ("nhóm.", "hoạt động.", "hồ sơ."). The Journeys hub shows
/// the Ourney wordmark in the same bar instead of a text title.
void main() {
  Future<void> open(WidgetTester tester, String path, Locale locale) async {
    await pumpJourneys(tester, location: path, locale: locale);
    await pumpAppFrames(tester);
  }

  for (final locale in const [Locale('vi'), Locale('en')]) {
    for (final path in const ['/groups', '/inbox', '/profile']) {
      testWidgets('$path uses the shared tab header (${locale.languageCode})', (
        tester,
      ) async {
        await open(tester, path, locale);

        final bar = find.byType(UiTopBar);
        expect(bar, findsOneWidget);
        expect(find.byType(UiBackHeader), findsNothing);
        final title = tester.widget<UiTopBar>(bar).title;
        expect(title, isNotNull);
        expect(title, title!.toLowerCase());
        expect(title, endsWith('.'));
      });
    }
  }

  testWidgets('/journeys uses the shared tab header with the wordmark', (
    tester,
  ) async {
    await open(tester, '/journeys', const Locale('vi'));

    final bar = find.byType(UiTopBar);
    expect(bar, findsOneWidget);
    expect(find.byType(UiBackHeader), findsNothing);
    expect(
      find.descendant(
        of: bar,
        matching: find.byKey(const ValueKey('hub-logo')),
      ),
      findsOneWidget,
    );
  });

  // Compact phone at the largest supported Dynamic Type: the titles,
  // including the longest renamed ones, ellipsize instead of overflowing.
  for (final path in const [
    '/groups',
    '/inbox',
    '/profile',
    '/friends',
    '/friends/add',
    '/join',
    '/safety/report/user/u2',
  ]) {
    testWidgets('$path header fits at 360dp and 1.35x text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpJourneys(tester, location: path);
      tester.view.physicalSize = const Size(360, 780);
      await pumpAppFrames(tester);

      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate((w) => w is UiTopBar || w is UiBackHeader),
        findsOneWidget,
      );
    });
  }
}
