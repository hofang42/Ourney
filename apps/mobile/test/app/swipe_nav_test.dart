import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney/app/app_dock.dart';
import 'package:ourney/app/app_shell.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart' show createRouter, routerProvider;
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/features/groups/ui/groups_list_screen.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../features/feedback/feature_requests_test.dart'
    show FakeFeatureRequestRepository;
import '../features/journeys/journeys_fakes.dart';
import '../features/social/social_fakes.dart' as social;
import 'test_helpers.dart';

/// Real router and shell from a cold launch, with bounded startup pumps.
Future<GoRouter> _pumpProduction(
  WidgetTester tester, {
  List<Override> overrides = const [],
  social.SocialFakes? socialFakes,
}) async {
  _phone(tester);
  final container = await pumpOurneyApp(
    tester,
    config: testBackendConfig,
    auth: FakeAuthRepository(userId: 'u1'),
    overrides: [
      ...(socialFakes ?? social.SocialFakes()).overrides,
      journeyRepositoryProvider.overrideWithValue(FakeJourneyRepository()),
      checkInRepositoryProvider.overrideWithValue(FakeCheckInRepository()),
      routerProvider.overrideWith((ref) {
        final router = createRouter(initialLocation: '/journeys');
        ref.onDispose(router.dispose);
        return router;
      }),
      ...overrides,
    ],
  );
  await _settle(tester);
  return container.read(routerProvider);
}

/// Bounded settle: transitions here run well under 600ms.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _width = 400.0;
const _height = 800.0;

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(_width, _height);
  addTearDown(tester.view.reset);
}

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

String _path(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.path;

// ---------------------------------------------------------------------------
// Shell harness: the real UiShellBranchContainer + ShellSwipeScope, with the
// same enable rule as AppShell, and a counter per tab to prove state is kept.
// ---------------------------------------------------------------------------

class _Counter extends StatefulWidget {
  const _Counter(this.name, {this.chips = false});

  final String name;
  final bool chips;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _n = 0;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: ValueKey('tab-${widget.name}'),
    color: const Color(0xFFFFFFFF),
    child: Column(
      children: [
        const SizedBox(height: 100),
        TextButton(
          key: ValueKey('inc-${widget.name}'),
          onPressed: () => setState(() => _n++),
          child: Text('${widget.name}:$_n'),
        ),
        if (widget.chips)
          SizedBox(
            key: const ValueKey('chips'),
            height: 60,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < 20; i++)
                  SizedBox(width: 90, child: Text('chip $i')),
              ],
            ),
          ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _n++),
            child: const SizedBox.expand(),
          ),
        ),
      ],
    ),
  );
}

class _Host extends StatefulWidget {
  const _Host({required this.shell, required this.path, required this.log});

  final StatefulNavigationShell shell;
  final String path;
  final List<ShellSwipeProgress?> log;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _blocked = false;
  void blockSwipes() => setState(() => _blocked = true);
  final _progress = ValueNotifier<ShellSwipeProgress?>(null);

  @override
  void initState() {
    super.initState();
    _progress.addListener(() => widget.log.add(_progress.value));
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShellSwipeScope(
    enabled:
        !_blocked &&
        widget.shell.currentIndex != AppShell.captureIndex &&
        AppShell.tabRootPaths.contains(widget.path),
    onCommit: widget.shell.goBranch,
    progress: _progress,
    child: widget.shell,
  );
}

GoRouter _shellRouter(List<ShellSwipeProgress?> log) {
  StatefulShellBranch branch(
    String path,
    Widget child, [
    List<RouteBase>? kids,
  ]) => StatefulShellBranch(
    preload: path != '/capture',
    routes: [
      GoRoute(path: path, builder: (_, _) => child, routes: kids ?? const []),
    ],
  );
  return GoRouter(
    initialLocation: '/journeys',
    routes: [
      StatefulShellRoute(
        builder: (context, state, shell) =>
            _Host(shell: shell, path: state.uri.path, log: log),
        navigatorContainerBuilder: (context, shell, children) =>
            UiShellBranchContainer(
              currentIndex: shell.currentIndex,
              children: children,
            ),
        branches: [
          branch('/journeys', const _Counter('journeys', chips: true), [
            GoRoute(
              path: 'detail',
              pageBuilder: (context, state) => buildUiPage<void>(
                context: context,
                state: state,
                child: const _Counter('detail'),
              ),
            ),
          ]),
          branch('/groups', const _Counter('groups')),
          branch('/capture', const _Counter('capture')),
          branch('/inbox', const _Counter('inbox')),
          branch('/profile', const _Counter('profile')),
        ],
      ),
    ],
  );
}

Future<GoRouter> _pumpShell(
  WidgetTester tester, {
  List<ShellSwipeProgress?>? log,
}) async {
  _phone(tester);
  final router = _shellRouter(log ?? []);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pump();
  return router;
}

const _mid = Offset(_width / 2, 500);

Future<void> _fling(WidgetTester tester, Offset from, double dx) =>
    tester.flingFrom(from, Offset(dx, 0), 1500);

double _branchDx(WidgetTester tester, int i) => tester
    .widget<Transform>(find.byKey(ValueKey('shell-branch-translate-$i')))
    .transform
    .getTranslation()
    .x;

// ---------------------------------------------------------------------------
// Back-swipe harness: a root page and pushed pages of each kind.
// ---------------------------------------------------------------------------

class _Guarded extends StatelessWidget {
  const _Guarded();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('discard?')),
      );
    },
    child: const ColoredBox(
      color: Color(0xFFFFFFFF),
      child: Center(child: Text('guarded')),
    ),
  );
}

Widget _page(String label) => ColoredBox(
  color: const Color(0xFFFFFFFF),
  child: Center(child: Text(label)),
);

GoRouter _stackRouter() => GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => _page('home'),
      routes: [
        for (final kind in UiPageTransition.values)
          GoRoute(
            path: kind.name,
            pageBuilder: (context, state) => buildUiPage<void>(
              context: context,
              state: state,
              kind: kind,
              child: _page('page ${kind.name}'),
            ),
          ),
        // go_router 18 turns `builder:` into a NoTransitionPage here, so
        // build the theme-driven MaterialPage explicitly.
        GoRoute(
          path: 'material',
          pageBuilder: (_, state) => MaterialPage<void>(
            key: state.pageKey,
            child: _page('page material'),
          ),
        ),
        GoRoute(
          path: 'guarded',
          pageBuilder: (context, state) => buildUiPage<void>(
            context: context,
            state: state,
            child: const _Guarded(),
          ),
        ),
      ],
    ),
  ],
);

Future<GoRouter> _pumpStack(WidgetTester tester) async {
  _phone(tester);
  final router = _stackRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      theme: OurneyTheme.build(Brightness.light),
    ),
  );
  await tester.pump();
  return router;
}

/// iOS edge swipe: from x=5 across 70% of the screen, slowly.
Future<void> _edgeSwipe(WidgetTester tester) async {
  final g = await tester.startGesture(const Offset(5, 400));
  for (var i = 0; i < 14; i++) {
    await g.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await _settle(tester);
}

Future<void> _androidBackGesture(WidgetTester tester) async {
  const codec = StandardMethodCodec();
  Future<void> send(String method, [Object? args]) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
  await send('startBackGesture', <String, Object?>{
    'touchOffset': <double>[5, 400],
    'progress': 0.0,
    'swipeEdge': 0,
  });
  await send('updateBackGestureProgress', <String, Object?>{
    'touchOffset': <double>[200, 400],
    'progress': 0.6,
    'swipeEdge': 0,
  });
  await tester.pump();
  await send('commitBackGesture');
  await _settle(tester);
}

void main() {
  group('Tab swipe', () {
    testWidgets('a touch during commit settle does not cancel the switch', (
      tester,
    ) async {
      final router = await _pumpShell(tester);
      await _fling(tester, _mid, -130);
      await tester.pump(const Duration(milliseconds: 20));
      expect(_path(router), '/journeys');
      expect(_branchDx(tester, AppShell.journeysIndex), lessThan(-120));
      expect(_branchDx(tester, AppShell.journeysIndex), greaterThan(-200));
      // Compete with a real tap target, as a card/button does in the app.
      // An empty surface lets the drag recognizer win the tap and re-commit.
      await tester.tapAt(_mid);
      await _settle(tester);
      expect(_path(router), '/groups');
    });

    testWidgets('a fling pages between tabs, skips the camera and keeps each '
        "tab's state", (tester) async {
      final router = await _pumpShell(tester);
      await tester.tap(find.byKey(const ValueKey('inc-journeys')));
      await tester.pump();
      expect(find.text('journeys:1'), findsOneWidget);

      await _fling(tester, _mid, -300);
      await _settle(tester);
      expect(_path(router), '/groups');

      await tester.tap(find.byKey(const ValueKey('inc-groups')));
      await tester.pump();

      // Groups -> (camera skipped) -> Activity.
      await _fling(tester, _mid, -300);
      await _settle(tester);
      expect(_path(router), '/inbox');

      await _fling(tester, _mid, 300);
      await _settle(tester);
      expect(_path(router), '/groups');
      expect(find.text('groups:1'), findsOneWidget);

      await _fling(tester, _mid, 300);
      await _settle(tester);
      expect(_path(router), '/journeys');
      expect(find.text('journeys:1'), findsOneWidget);

      // First tab: nothing further left, it only rubber-bands.
      await _fling(tester, _mid, 300);
      await _settle(tester);
      expect(_path(router), '/journeys');
      expect(_branchDx(tester, AppShell.journeysIndex), 0);
    });

    testWidgets('the page and the dock progress follow the finger; a short '
        'slow drag springs back', (tester) async {
      final log = <ShellSwipeProgress?>[];
      final router = await _pumpShell(tester, log: log);

      final g = await tester.startGesture(_mid);
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_branchDx(tester, AppShell.journeysIndex), closeTo(-100, 0.5));
      // The neighbour is onstage, entering from the right.
      expect(
        _branchDx(tester, AppShell.groupsIndex),
        closeTo(_width - 100, 0.5),
      );
      expect(find.text('groups:0'), findsOneWidget);
      final destination = tester.getRect(
        find.byKey(const ValueKey('tab-groups')),
      );
      expect(destination.left, lessThan(_width));
      expect(destination.right, greaterThan(0));
      expect(
        log.whereType<ShellSwipeProgress>().last.target,
        AppShell.groupsIndex,
      );
      expect(log.whereType<ShellSwipeProgress>().last.t, closeTo(0.25, 0.01));

      // Hold still, then let go: 25% < 30% and no fling.
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await _settle(tester);
      expect(_path(router), '/journeys');
      expect(_branchDx(tester, AppShell.journeysIndex), 0);
      expect(log.last, isNull);
    });

    for (final duringSettle in [false, true]) {
      testWidgets('same-branch navigation survives a swipe during '
          '${duringSettle ? "settling" : "dragging"}', (tester) async {
        final router = await _pumpShell(tester);
        final g = await tester.startGesture(_mid);
        for (var i = 0; i < 9; i++) {
          await g.moveBy(const Offset(-20, 0));
          await tester.pump(const Duration(milliseconds: 30));
        }
        if (duringSettle) {
          await g.up();
          await tester.pump(const Duration(milliseconds: 20));
        }
        router.go('/journeys/detail');
        await tester.pump();
        if (!duringSettle) {
          await g.moveBy(const Offset(-60, 0));
          await g.up();
        }
        await _settle(tester);
        expect(_path(router), '/journeys/detail');
        expect(find.text('detail:0'), findsOneWidget);
        expect(_branchDx(tester, AppShell.journeysIndex), 0);
      });
    }

    for (final overlay in [false, true]) {
      testWidgets(
        'settling is invalidated by ${overlay ? "root coverage" : "scope disable"}',
        (tester) async {
          final log = <ShellSwipeProgress?>[];
          final router = await _pumpShell(tester, log: log);
          await _fling(tester, _mid, -180);
          await tester.pump(const Duration(milliseconds: 20));
          if (overlay) {
            unawaited(
              showDialog<void>(
                context: tester.element(find.byType(_Host)),
                builder: (_) => const AlertDialog(content: Text('overlay')),
              ),
            );
          } else {
            tester.state<_HostState>(find.byType(_Host)).blockSwipes();
          }
          await _settle(tester);
          expect(_path(router), '/journeys');
          expect(_branchDx(tester, AppShell.journeysIndex), 0);
          expect(log.last, isNull);
          if (overlay) {
            expect(find.text('overlay'), findsOneWidget);
            Navigator.of(tester.element(find.text('overlay'))).pop();
            await _settle(tester);
          }
        },
      );
    }

    testWidgets('no switch from inside a horizontal scroller or the screen '
        'edges', (tester) async {
      final router = await _pumpShell(tester);

      await tester.fling(
        find.byKey(const ValueKey('chips')),
        const Offset(-300, 0),
        1500,
      );
      await _settle(tester);
      expect(_path(router), '/journeys');

      router.go('/groups');
      await _settle(tester);
      await _fling(tester, const Offset(_width - 8, 500), -300);
      await _settle(tester);
      expect(_path(router), '/groups');
      await _fling(tester, const Offset(8, 500), 300);
      await _settle(tester);
      expect(_path(router), '/groups');
    });

    testWidgets('no switch while a child route is pushed in the tab', (
      tester,
    ) async {
      final router = await _pumpShell(tester);
      router.go('/journeys/detail');
      await _settle(tester);
      await _fling(tester, _mid, -300);
      await _settle(tester);
      expect(_path(router), '/journeys/detail');
    });

    testWidgets('no switch on the camera tab', (tester) async {
      final router = await _pumpShell(tester);
      router.go('/capture');
      await _settle(tester);
      await _fling(tester, _mid, -300);
      await _settle(tester);
      expect(_path(router), '/capture');
    });

    testWidgets('Reduce Motion: nothing follows the finger, a long drag still '
        'switches on release', (tester) async {
      _reduceMotion(tester);
      final log = <ShellSwipeProgress?>[];
      final router = await _pumpShell(tester, log: log);

      final g = await tester.startGesture(_mid);
      for (var i = 0; i < 8; i++) {
        await g.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_branchDx(tester, AppShell.journeysIndex), 0);
      expect(log.whereType<ShellSwipeProgress>(), isEmpty);
      // The neighbour stays offstage.
      expect(find.text('groups:0'), findsNothing);

      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await _settle(tester);
      expect(_path(router), '/groups');
    });

    testWidgets('the dock capsule sits between the two tabs mid-swipe', (
      tester,
    ) async {
      _phone(tester);
      Future<Rect> capsuleAt(int? drag, double t) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: OurneyTheme.build(Brightness.light),
            home: Scaffold(
              bottomNavigationBar: UiDock(
                left: UiDockItem(
                  glyph: 'journeys',
                  label: 'A',
                  active: true,
                  onPressed: () {},
                ),
                extraLeft: [
                  UiDockItem(glyph: 'squad', label: 'B', onPressed: () {}),
                ],
                extraRight: [
                  UiDockItem(glyph: 'activity', label: 'C', onPressed: () {}),
                ],
                right: UiDockItem(
                  glyph: 'profile',
                  label: 'D',
                  onPressed: () {},
                ),
                snapLabel: 'snap',
                onSnap: () {},
                dragItemIndex: drag,
                dragT: t,
              ),
            ),
          ),
        );
        await tester.pump();
        return tester.getRect(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_DockSelection',
          ),
        );
      }

      final atA = await capsuleAt(null, 0);
      final half = await capsuleAt(1, 0.5);
      final atB = await capsuleAt(1, 1);
      expect(atB.center.dx, greaterThan(atA.center.dx));
      expect(half.center.dx, closeTo((atA.center.dx + atB.center.dx) / 2, 1));
    });
  });

  group('iOS edge-swipe back', () {
    for (final kind in [
      UiPageTransition.sharedZ,
      UiPageTransition.sharedX,
      UiPageTransition.verticalSheet,
      UiPageTransition.fadeThrough,
    ]) {
      testWidgets(
        'pops a pushed ${kind.name} page',
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
        (tester) async {
          final router = await _pumpStack(tester);
          router.go('/${kind.name}');
          await _settle(tester);
          expect(find.text('page ${kind.name}'), findsOneWidget);

          await _edgeSwipe(tester);
          expect(_path(router), '/');
          expect(find.text('page ${kind.name}'), findsNothing);
        },
      );
    }

    testWidgets(
      'Reduce Motion keeps the swipe on buildUiPage and MaterialPage routes',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        _reduceMotion(tester);
        final router = await _pumpStack(tester);
        for (final path in ['sharedZ', 'material']) {
          router.go('/$path');
          await _settle(tester);
          expect(find.text('page $path'), findsOneWidget);
          await _edgeSwipe(tester);
          expect(_path(router), '/', reason: path);
        }
      },
    );

    testWidgets(
      'a swipe from mid-screen does not pop',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final router = await _pumpStack(tester);
        router.go('/sharedZ');
        await _settle(tester);
        await tester.flingFrom(
          const Offset(200, 400),
          const Offset(300, 0),
          1500,
        );
        await _settle(tester);
        expect(_path(router), '/sharedZ');
      },
    );

    testWidgets(
      'a guarded page does not swipe away; the back button still asks',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final router = await _pumpStack(tester);
        router.go('/guarded');
        await _settle(tester);

        await _edgeSwipe(tester);
        expect(_path(router), '/guarded');
        expect(find.text('guarded'), findsOneWidget);
        expect(find.text('discard?'), findsNothing);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.text('discard?'), findsOneWidget);
      },
    );
  });

  group('Android back gesture', () {
    test('MaterialPage routes use predictive back', () {
      final builder = OurneyTheme.build(Brightness.light)
          .pageTransitionsTheme
          .builders[TargetPlatform.android];
      expect(builder, isA<ReducedMotionAwareTransitionsBuilder>());
      expect(
        (builder! as ReducedMotionAwareTransitionsBuilder).platform,
        isA<PredictiveBackPageTransitionsBuilder>(),
      );
    });

    testWidgets(
      'the system back gesture pops a buildUiPage route and still asks on '
      'a guarded one',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        final router = await _pumpStack(tester);
        router.go('/sharedZ');
        await _settle(tester);
        await _androidBackGesture(tester);
        expect(_path(router), '/');

        router.go('/material');
        await _settle(tester);
        await _androidBackGesture(tester);
        expect(_path(router), '/');

        router.go('/guarded');
        await _settle(tester);
        await _androidBackGesture(tester);
        expect(_path(router), '/guarded');
        expect(find.text('discard?'), findsOneWidget);
      },
    );
  });

  group('Real app', () {
    for (final swipe in [false, true]) {
      testWidgets('Activity stays unread through preload and a cancelled peek; '
          '${swipe ? "swipe commit" : "dock selection"} marks it seen', (
        tester,
      ) async {
        final repo = FakeFeatureRequestRepository(
          shippedNotifications: [
            ShippedRequestNotification(
              requestId: 'shipped',
              title: 'Camera timer',
              category: FeatureRequestCategory.camera,
              isAuthor: false,
              shippedAt: DateTime.now().toUtc(),
              createdAt: DateTime.now().toUtc(),
              seen: false,
            ),
          ],
        );
        final router = await _pumpProduction(
          tester,
          socialFakes: social.SocialFakes(
            friends: social.FakeFriendRepository([social.request('khoa')]),
          ),
          overrides: [featureRequestRepositoryProvider.overrideWithValue(repo)],
        );
        Finder dots({bool offstage = false}) =>
            find.byKey(const ValueKey('unread-dot'), skipOffstage: !offstage);
        expect(repo.markedSeenCalls, isEmpty);
        // The muted feed switcher may still hold its skeleton offstage. The
        // first preview below must reveal both dots without consuming them.
        expect(
          find.byKey(const ValueKey('inbox-screen'), skipOffstage: false),
          findsOneWidget,
        );

        router.go('/groups');
        await _settle(tester);
        final g = await tester.startGesture(_mid);
        for (var i = 0; i < 5; i++) {
          await g.moveBy(const Offset(-20, 0));
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(dots(), findsNWidgets(2));
        expect(repo.markedSeenCalls, isEmpty);
        await g.cancel();
        await _settle(tester);
        expect(dots(offstage: true), findsNWidgets(2));
        expect(repo.markedSeenCalls, isEmpty);

        if (swipe) {
          await _fling(tester, _mid, -180);
        } else {
          await tester.tap(find.byKey(const ValueKey('dock-activity')));
        }
        await _settle(tester);
        expect(_path(router), '/inbox');
        expect(dots(), findsNothing);
        expect(repo.markedSeenCalls, [
          ['shipped'],
        ]);
        router.go('/groups');
        await _settle(tester);
        router.go('/inbox');
        await _settle(tester);
        expect(repo.markedSeenCalls, [
          ['shipped'],
        ]);
      });
    }

    testWidgets('first Squad swipe paints its active group card mid-drag', (
      tester,
    ) async {
      await _pumpProduction(
        tester,
        overrides: [
          groupJourneysProvider.overrideWith(
            (ref) => Stream.value([
              testJourney(id: 'group', kind: JourneyKind.group),
            ]),
          ),
        ],
      );
      final g = await tester.startGesture(_mid);
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 40));
      }
      final stagger = find.byKey(const ValueKey('squad-stagger-group'));
      expect(stagger, findsOneWidget);
      final fades = find.descendant(
        of: stagger,
        matching: find.byType(FadeTransition),
      );
      expect(fades, findsWidgets);
      for (final fade in tester.widgetList<FadeTransition>(fades)) {
        expect(fade.opacity.value, greaterThan(0));
      }
      await g.cancel();
      await _settle(tester);
    });

    test('only swipeable production branches preload', () {
      final router = createRouter();
      addTearDown(router.dispose);
      final shell = router.configuration.routes.first as StatefulShellRoute;
      expect(shell.branches.map((branch) => branch.preload), [
        true,
        true,
        false,
        true,
        true,
      ]);
    });

    testWidgets('fresh production router reveals Squad content mid-drag', (
      tester,
    ) async {
      await pumpJourneys(tester);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      expect(find.byType(GroupsListScreen), findsNothing);
      final g = await tester.startGesture(const Offset(210, 900));
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(find.byType(GroupsListScreen), findsOneWidget);
      final content = find.descendant(
        of: find.byType(GroupsListScreen),
        matching: find.byType(Text),
      );
      expect(content, findsWidgets);
      final rect = tester.getRect(find.byType(GroupsListScreen));
      expect(rect.left, lessThan(420));
      expect(rect.right, greaterThan(0));
      await g.cancel();
      await _settle(tester);
    });

    testWidgets('swiping the Journeys tab opens Squad and back', (
      tester,
    ) async {
      await pumpJourneys(tester);
      int tab() => tester.widget<AppDock>(find.byType(AppDock)).currentIndex;
      expect(tab(), AppShell.journeysIndex);

      await tester.flingFrom(
        const Offset(210, 900),
        const Offset(-300, 0),
        1500,
      );
      await _settle(tester);
      expect(tab(), AppShell.groupsIndex);

      await tester.flingFrom(
        const Offset(210, 900),
        const Offset(300, 0),
        1500,
      );
      await _settle(tester);
      expect(tab(), AppShell.journeysIndex);
    });

    testWidgets('pushed builder routes get a real page, not NoTransitionPage', (
      tester,
    ) async {
      final h = await pumpJourneys(tester);
      for (final path in ['/reminders', '/safety', '/profile/settings']) {
        await h.go(tester, path);
        final route = ModalRoute.of(tester.element(find.byType(Scaffold).last));
        expect(
          route.runtimeType.toString(),
          startsWith('_UiTransitionPageRoute'),
          reason: path,
        );
      }
    });
  });
}
