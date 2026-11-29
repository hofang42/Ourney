import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/localization.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/theme/app_theme.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/create_journey_screen.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import 'journeys_fakes.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

bool _switchValue(WidgetTester tester, String key) =>
    tester.widget<UiSwitchRow>(_key(key)).value;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Opens "More options" unless the template preset already opened it.
Future<void> _openMore(WidgetTester tester) async {
  if (_key('journey-blur').evaluate().isEmpty) {
    await _tap(tester, _key('journey-more-options'));
  }
}

void main() {
  group('Create journey (FR-B1/B2/B7)', () {
    testWidgets('picker lists the five templates and Couple', (tester) async {
      await pumpJourneys(
        tester,
        location: AppRoutes.journeyNew,
        locale: const Locale('en'),
      );
      for (final t in TemplateId.values) {
        expect(_key('template-${t.wireName}'), findsOneWidget);
      }
      expect(_key('template-couple'), findsOneWidget);
      expect(find.text('Weight loss'), findsOneWidget);
    });

    testWidgets('quick setup (weight loss): hides kg and blurs shares', (
      tester,
    ) async {
      final h = await pumpJourneys(
        tester,
        location: JourneysPaths.newFromTemplate(TemplateId.weightLoss),
        locale: const Locale('en'),
      );

      final title = tester.widget<TextField>(_key('journey-title'));
      expect(title.controller!.text, 'Weight loss');
      expect(_switchValue(tester, 'journey-metric'), isTrue);
      expect(
        tester.widget<TextField>(_key('journey-metric-unit')).controller!.text,
        'kg',
      );
      expect(_switchValue(tester, 'journey-hide-metric'), isTrue);
      expect(_switchValue(tester, 'journey-blur'), isTrue);
      expect(tester.widget<Text>(_key('journey-timezone')).data, testTz);

      await _tap(tester, _key('journey-create'));

      expect(h.journeys.created, hasLength(1));
      final draft = h.journeys.created.single;
      expect(draft.templateId, TemplateId.weightLoss);
      expect(draft.kind, JourneyKind.solo);
      expect(draft.durationDays, 30);
      expect(draft.metricUnit, 'kg');
      expect(draft.hideMetricDefault, isTrue);
      expect(draft.visibility, JourneyVisibility.private);
      expect(draft.timezone, testTz);
      expect(draft.startDate, testToday);
      expect(h.journeys.prefUpdates.single, (
        id: 'new-1',
        hideMetric: true,
        blurMedia: true,
      ));
      expect(h.location, AppRoutes.journey('new-1'));
    });

    testWidgets('other templates use their own defaults, no blur', (
      tester,
    ) async {
      final h = await pumpJourneys(
        tester,
        location: JourneysPaths.newFromTemplate(TemplateId.travel),
        locale: const Locale('en'),
      );
      final travel = templateFor(TemplateId.travel);
      expect(
        tester.widget<TextField>(_key('journey-title')).controller!.text,
        travel.titleEn,
      );
      // Nothing privacy-related is preset: the options start collapsed.
      expect(_key('journey-blur'), findsNothing);
      await _openMore(tester);
      expect(_switchValue(tester, 'journey-blur'), isFalse);
      expect(_switchValue(tester, 'journey-metric'), isFalse);
      expect(_key('journey-duration-open'), findsOneWidget);

      await _tap(tester, _key('journey-duration-open'));
      await _tap(tester, _key('journey-create'));

      final draft = h.journeys.created.single;
      expect(draft.durationDays, isNull);
      expect(draft.metricName, isNull);
      expect(h.journeys.prefUpdates, isEmpty);
    });

    testWidgets('custom: validates title, duration and metric name', (
      tester,
    ) async {
      final h = await pumpJourneys(
        tester,
        location: JourneysPaths.newFromTemplate(TemplateId.custom),
        locale: const Locale('en'),
      );
      expect(
        tester.widget<TextField>(_key('journey-title')).controller!.text,
        isEmpty,
      );

      await _tap(tester, _key('journey-create'));
      expect(find.text('Give your journey a name.'), findsOneWidget);
      expect(h.journeys.created, isEmpty);

      await tester.enterText(
        _key('journey-title'),
        'x' * (journeyTitleMax + 1),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Names can be up to $journeyTitleMax characters.'),
        findsOneWidget,
      );

      await tester.enterText(_key('journey-title'), 'Uống nước');
      await tester.enterText(_key('journey-duration'), '${durationMax + 1}');
      await tester.pumpAndSettle();
      expect(
        find.text('Duration must be $durationMin to $durationMax days.'),
        findsOneWidget,
      );

      await tester.enterText(_key('journey-duration'), '21');
      await _openMore(tester);
      await _tap(tester, _key('journey-metric'));
      await _tap(tester, _key('journey-create'));
      expect(find.text('Enter a metric name.'), findsOneWidget);
      expect(h.journeys.created, isEmpty);

      await tester.enterText(_key('journey-metric-name'), 'Lít');
      await tester.pumpAndSettle();
      await _tap(tester, _key('journey-create'));

      final draft = h.journeys.created.single;
      expect(draft.title, 'Uống nước');
      expect(draft.durationDays, 21);
      expect(draft.metricName, 'Lít');
      expect(draft.metricUnit, isNull);
      expect(h.location, AppRoutes.journey('new-1'));
    });

    testWidgets('local-only: group and link are unavailable', (tester) async {
      final h = await pumpJourneys(
        tester,
        location: JourneysPaths.newFromTemplate(TemplateId.workout30),
        locale: const Locale('en'),
      );
      expect(
        find.text(
          'Squad journeys need a server. This build runs on this device only.',
        ),
        findsOneWidget,
      );
      await _tap(tester, _key('journey-kind-group'));
      await _openMore(tester);
      await _tap(tester, _key('journey-visibility-link'));
      await _tap(tester, _key('journey-create'));
      final draft = h.journeys.created.single;
      expect(draft.kind, JourneyKind.solo);
      expect(draft.visibility, JourneyVisibility.private);
    });

    testWidgets('with a server: group journeys use fixed group visibility', (
      tester,
    ) async {
      final h = await pumpJourneys(
        tester,
        config: testBackendConfig,
        userId: 'u1',
        location: JourneysPaths.newFromTemplate(TemplateId.workout30),
        locale: const Locale('en'),
      );
      await _openMore(tester);
      await _tap(tester, _key('journey-visibility-link'));
      await _tap(tester, _key('journey-kind-group'));
      expect(_key('journey-visibility-link'), findsNothing);
      expect(find.text('Squad members'), findsOneWidget);
      await _tap(tester, _key('journey-create'));
      final draft = h.journeys.created.single;
      expect(draft.kind, JourneyKind.group);
      expect(draft.visibility, JourneyVisibility.group);
    });

    testWidgets('solo link visibility with a server', (tester) async {
      final h = await pumpJourneys(
        tester,
        config: testBackendConfig,
        userId: 'u1',
        location: JourneysPaths.newFromTemplate(TemplateId.englishDaily),
      );
      await _openMore(tester);
      await _tap(tester, _key('journey-visibility-link'));
      await _tap(tester, _key('journey-create'));
      expect(h.journeys.created.single.visibility, JourneyVisibility.link);
    });

    testWidgets('a retry after a failure reuses the same client id', (
      tester,
    ) async {
      final repo = FakeJourneyRepository()
        ..createError = const OurneyException(OurneyErrorCode.offline);
      final h = await pumpJourneys(
        tester,
        journeys: repo,
        location: JourneysPaths.newFromTemplate(TemplateId.workout30),
        locale: const Locale('en'),
      );
      await _tap(tester, _key('journey-create'));
      repo.createError = null;
      await _tap(tester, _key('journey-create'));
      expect(repo.attempts, hasLength(2));
      expect(repo.attempts.first.id, isNotNull);
      expect(repo.attempts.last.id, repo.attempts.first.id);
      expect(h.journeys.created, hasLength(1));
    });

    testWidgets('unknown template in the URL falls back to Custom', (
      tester,
    ) async {
      await pumpJourneys(tester, location: '${AppRoutes.journeyNew}/nope');
      expect(_key('journeys-create'), findsOneWidget);
      expect(
        tester.widget<TextField>(_key('journey-title')).controller!.text,
        isEmpty,
      );
    });

    testWidgets(
      'back when !canPop() falls back to /journeys or /follow/:id safely (DE-21)',
      (tester) async {
        final prefs = await testPrefs();
        final router = GoRouter(
          initialLocation: '/create',
          routes: [
            GoRoute(
              path: '/create',
              builder: (_, _) =>
                  const CreateJourneyScreen(templateId: TemplateId.workout30),
            ),
            GoRoute(
              path: AppRoutes.journeys,
              builder: (_, _) => const Scaffold(body: Text('hub-root')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              journeyRepositoryProvider.overrideWithValue(
                FakeJourneyRepository(),
              ),
              deviceTimezoneProvider.overrideWith((ref) => testTz),
            ],
            child: MaterialApp.router(
              theme: buildAppTheme(Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: ourneyLocalizationsDelegates,
              supportedLocales: ourneySupportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(router.canPop(), isFalse);
        await tester.tap(find.bySemanticsLabel('Back').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('hub-root'), findsOneWidget);
      },
    );
  });
}
