import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney/app/localization.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/profile/profile_edit_screen.dart';
import 'package:ourney/features/profile/profile_providers.dart';
import 'package:ourney/ui/ui.dart';

import 'fakes.dart';

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _PendingProfileRepository extends FakeProfileRepository {
  _PendingProfileRepository() : super(aliceProfile);
  final pending = Completer<void>();

  @override
  Future<void> upsertMe({
    required String username,
    required String displayName,
  }) async {
    await pending.future;
    await super.upsertMe(username: username, displayName: displayName);
  }
}

class _PendingAvatarRepository extends FakeProfileRepository {
  _PendingAvatarRepository() : super(aliceProfile);
  final pending = Completer<void>();

  @override
  Future<void> setAvatar(List<int> bytes) async {
    await pending.future;
    await super.setAvatar(bytes);
  }
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  FakeProfileRepository? repo,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 1000);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/profile',
        builder: (_, _) => const Scaffold(body: Text('profile home')),
        routes: [
          GoRoute(
            path: 'edit',
            pageBuilder: uiPage((_, _) => const ProfileEditScreen()),
          ),
        ],
      ),
    ],
    initialLocation: '/profile/edit',
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myProfileProvider.overrideWith((ref) => Stream.value(aliceProfile)),
        profileRepositoryProvider.overrideWithValue(
          repo ?? FakeProfileRepository(aliceProfile),
        ),
        avatarPickerProvider.overrideWithValue(
          FakeAvatarPicker(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
            ),
          ),
        ),
      ],
      child: MaterialApp.router(
        theme: OurneyTheme.build(Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: ourneyLocalizationsDelegates,
        supportedLocales: ourneySupportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await _frames(tester);
  return router;
}

Future<void> _headerBack(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(UiBackHeader),
      matching: find.byType(UiBarIconButton),
    ),
  );
  await _frames(tester);
}

Future<void> _edge(WidgetTester tester) async {
  final g = await tester.startGesture(const Offset(5, 400));
  for (var i = 0; i < 14; i++) {
    await g.moveBy(const Offset(22, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await _frames(tester);
}

void main() {
  testWidgets(
    'dirty profile blocks iOS edge pop',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final router = await _pump(tester);
      await tester.enterText(byKey('profile-display-name'), 'Unsaved name');
      await tester.pump();
      final route = ModalRoute.of(
        tester.element(find.byType(ProfileEditScreen)),
      )!;
      expect(route.popGestureEnabled, isFalse);
      await _edge(tester);
      expect(router.state.uri.path, '/profile/edit');
      expect(find.text('Unsaved name'), findsOneWidget);
      expect(byKey('profile-discard-sheet'), findsNothing);
    },
  );

  for (final systemBack in [true, false]) {
    testWidgets(
      '${systemBack ? "Android" : "header"} back asks; cancel retains fields and avatar',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        final router = await _pump(tester);
        await tester.tap(byKey('profile-avatar-pick'));
        await _frames(tester);
        await tester.tap(byKey('profile-avatar-gallery'));
        await _frames(tester);
        expect(
          tester.widget<UiAvatarPicker>(byKey('profile-avatar-pick')).image,
          isA<MemoryImage>(),
        );
        await tester.enterText(byKey('profile-display-name'), 'Unsaved name');
        await tester.enterText(byKey('profile-username'), 'changed.handle');
        await _frames(tester);
        if (systemBack) {
          await tester.binding.handlePopRoute();
          await _frames(tester);
        } else {
          await _headerBack(tester);
        }
        expect(byKey('profile-discard-sheet'), findsOneWidget);
        expect(
          find.text(
            "You haven't saved your profile edits. Leaving now loses them.",
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Keep editing'));
        await _frames(tester);
        expect(router.state.uri.path, '/profile/edit');
        expect(find.text('Unsaved name'), findsOneWidget);
        expect(find.text('changed.handle'), findsOneWidget);
        expect(
          tester.widget<UiAvatarPicker>(byKey('profile-avatar-pick')).image,
          isA<MemoryImage>(),
        );
        await _headerBack(tester);
        await tester.tap(byKey('profile-discard-confirm'));
        await _frames(tester);
        expect(router.state.uri.path, '/profile');
      },
    );
  }

  testWidgets('avatar-only edit blocks pop throughout upload', (tester) async {
    final repo = _PendingAvatarRepository();
    final router = await _pump(tester, repo: repo);
    await tester.tap(byKey('profile-avatar-pick'));
    await _frames(tester);
    await tester.tap(byKey('profile-avatar-gallery'));
    await _frames(tester);
    final route = ModalRoute.of(
      tester.element(find.byType(ProfileEditScreen)),
    )!;
    expect(route.popDisposition, RoutePopDisposition.doNotPop);
    await tester.tap(byKey('profile-save'));
    await tester.pump();
    await _headerBack(tester);
    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(router.state.uri.path, '/profile/edit');
    expect(byKey('profile-discard-sheet'), findsNothing);
    repo.pending.complete();
    await _frames(tester);
    expect(router.state.uri.path, '/profile');
    expect(repo.avatarBytes, isNotNull);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'pending save cannot exit; successful save closes',
      variant: TargetPlatformVariant.only(platform),
      (tester) async {
        final repo = _PendingProfileRepository();
        final router = await _pump(tester, repo: repo);
        await tester.enterText(byKey('profile-display-name'), 'Saved name');
        await tester.tap(byKey('profile-save'));
        await tester.pump();
        expect(tester.widget<UiButton>(byKey('profile-save')).loading, isTrue);
        await _headerBack(tester);
        await tester.binding.handlePopRoute();
        await _frames(tester);
        if (platform == TargetPlatform.iOS) await _edge(tester);
        expect(router.state.uri.path, '/profile/edit');
        expect(byKey('profile-discard-sheet'), findsNothing);
        repo.pending.complete();
        await _frames(tester);
        expect(router.state.uri.path, '/profile');
        expect(repo.profile!.displayName, 'Saved name');
      },
    );
  }
}
