// Renders the screen headers (light + dark, 390dp, Vietnamese) to PNGs for
// the heading-consistency audit. Skipped unless OURNEY_SHOTS_DIR is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/profile/settings_providers.dart';

import '../features/journeys/journeys_fakes.dart';
import 'test_helpers.dart';

final String? _shotsDir = () {
  final raw = Platform.environment['OURNEY_SHOTS_DIR']?.trim();
  return (raw == null || raw.isEmpty) ? null : raw;
}();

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
    'Space Grotesk': ['assets/fonts/SpaceGrotesk-Variable.ttf'],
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
        final bytes = file.readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
    }
    await loader.load();
  }
}

const _routes = <String, String>{
  'tab-journeys': '/journeys',
  'tab-groups': '/groups',
  'tab-inbox': '/inbox',
  'tab-profile': '/profile',
  'settings': '/profile/settings',
  'reminders': '/reminders',
  'widgets': '/widgets',
  'feedback': '/feedback',
  'safety': '/safety',
  'safety-eula': '/safety/eula',
  'safety-report-user': '/safety/report/user/u2',
  'friends': '/friends',
  'friends-add': '/friends/add',
  'join': '/join',
  'journey-new': '/journeys/new',
};

void main() {
  for (final dark in [false, true]) {
    for (final entry in _routes.entries) {
      final name = '${entry.key}-${dark ? 'dark' : 'light'}';
      testWidgets('shot $name', skip: _shotsDir == null, (tester) async {
        await _loadFonts();
        final h = await pumpJourneys(tester, location: entry.value);
        tester.view.physicalSize = const Size(390, 844);
        await h.container
            .read(themeModeProvider.notifier)
            .set(dark ? ThemeMode.dark : ThemeMode.light);
        await pumpAppFrames(tester);
        final layer =
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & const Size(390, 844),
            pixelRatio: 1.5,
          );
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          Directory(_shotsDir!).createSync(recursive: true);
          File('$_shotsDir/$name.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      });
    }
  }
}
