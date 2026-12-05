import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/ui/ui.dart' show UiButton;
import 'package:ourney_core/ourney_core.dart';

import 'groups_fakes.dart';

void main() {
  const code = 'ABCD1234';
  Finder submit() => find.byKey(const ValueKey('groups-join-submit'));

  group('Join preview (Figma JoinScreen)', () {
    testWidgets('shows 8 boxes and previews the group before joining', (
      tester,
    ) async {
      final invites = FakeGroupInviteRepository(preview: groupPreview());
      final h = await pumpGroups(
        tester,
        location: '/join/$code',
        invites: invites,
      );
      for (var i = 0; i < 8; i++) {
        expect(find.byKey(ValueKey('groups-join-box-$i')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('groups-join-preview')), findsOneWidget);
      expect(find.text('Hoi IELTS'), findsOneWidget);
      expect(find.text('5 of 10 people'), findsOneWidget);
      expect(find.text('Day 21 of 30'), findsOneWidget);
      // Preloading Squad reads pending invitations before the join preview.
      expect(invites.calls, ['pending', 'preview:$code']);
      expect(h.groups.calls, isEmpty, reason: 'previewing must not join');

      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:$code']);
      expect(h.location, '/groups/g1');
    });

    testWidgets('no preview lookup until 8 characters are typed', (
      tester,
    ) async {
      final invites = FakeGroupInviteRepository(preview: groupPreview());
      await pumpGroups(tester, location: '/join', invites: invites);
      await tester.enterText(
        find.byKey(const ValueKey('groups-join-code')),
        'abcd',
      );
      await tester.pump();
      // The preloaded Squad tab fetches invitations, but no code preview yet.
      expect(invites.calls, ['pending']);
      expect(find.byKey(const ValueKey('groups-join-preview')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('groups-join-code')),
        'abcd1234',
      );
      await tester.pumpAndSettle();
      // Preloading Squad reads pending invitations before the join preview.
      expect(invites.calls, ['pending', 'preview:$code']);
      expect(find.byKey(const ValueKey('groups-join-preview')), findsOneWidget);
    });

    testWidgets('unknown code: error shown and join disabled', (tester) async {
      final invites = FakeGroupInviteRepository()
        ..previewError = const GroupException.of(OurneyErrorCode.notFound);
      final h = await pumpGroups(
        tester,
        location: '/join/$code',
        invites: invites,
      );
      expect(
        find.byKey(const ValueKey('groups-join-preview-error')),
        findsOneWidget,
      );
      await tester.tap(submit(), warnIfMissed: false);
      await tester.pump();
      expect(h.groups.calls, isEmpty);
    });

    for (final lang in ['en', 'vi']) {
      final vi = lang == 'vi';
      String full(int capacity) => vi
          ? 'Nhóm này đã đủ $capacity thành viên.'
          : 'This squad is full ($capacity members).';

      for (final capacity in [2, 10]) {
        testWidgets(
          'full $capacity-person squad uses its actual capacity ($lang)',
          (tester) async {
            final invites = FakeGroupInviteRepository(
              preview: groupPreview(
                state: GroupPreviewState.full,
                memberCount: capacity,
                maxMembers: capacity,
              ),
            );
            final h = await pumpGroups(
              tester,
              location: '/join/$code',
              locale: Locale(lang),
              invites: invites,
            );
            expect(find.text(full(capacity)), findsOneWidget);
            expect(tester.widget<UiButton>(submit()).onPressed, isNull);
            await tester.showKeyboard(
              find.byKey(const ValueKey('groups-join-code')),
            );
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pump();
            expect(h.groups.calls, isEmpty);
          },
        );
      }

      testWidgets(
        'last place taken refreshes 9/10 to 10/10 and prevents repeat joins ($lang)',
        (tester) async {
          final invites = FakeGroupInviteRepository(
            preview: groupPreview(memberCount: 9),
          );
          final h = await pumpGroups(
            tester,
            location: '/join/$code',
            locale: Locale(lang),
            invites: invites,
          );
          expect(
            find.text(vi ? '9/10 người' : '9 of 10 people'),
            findsOneWidget,
          );
          h.groups.joinError = const GroupException.of(OurneyErrorCode.full);
          invites.preview = groupPreview(
            state: GroupPreviewState.full,
            memberCount: 10,
          );
          final refresh = invites.previewGate = Completer<void>();
          await tester.tap(submit());
          await tester.pump();
          await tester.pump();
          expect(find.text(full(10)), findsOneWidget);
          expect(find.text(vi ? '9/10 người' : '9 of 10 people'), findsNothing);
          expect(tester.widget<UiButton>(submit()).onPressed, isNull);
          refresh.complete();
          await tester.pumpAndSettle();
          expect(
            invites.calls.where((c) => c == 'preview:$code'),
            hasLength(2),
          );
          expect(
            find.text(vi ? '10/10 người' : '10 of 10 people'),
            findsOneWidget,
          );
          expect(find.text(full(10)), findsOneWidget);
          expect(tester.widget<UiButton>(submit()).onPressed, isNull);
          await tester.tap(submit(), warnIfMissed: false);
          expect(h.groups.calls, ['join:$code']);
        },
      );

      testWidgets(
        'full rejection survives an unavailable preview until a successful recheck ($lang)',
        (tester) async {
          final invites = FakeGroupInviteRepository()
            ..previewError = const GroupException.of(OurneyErrorCode.offline);
          final h = await pumpGroups(
            tester,
            location: '/join/$code',
            locale: Locale(lang),
            invites: invites,
          );
          h.groups.joinError = const GroupException.of(OurneyErrorCode.full);
          await tester.tap(submit());
          await tester.pumpAndSettle();
          final fullNotice = find.text(
            vi ? 'Nhóm đã đầy.' : 'This squad is full.',
          );
          expect(fullNotice, findsOneWidget);
          expect(tester.widget<UiButton>(submit()).onPressed, isNull);
          final recheck = find.byKey(
            const ValueKey('groups-join-check-capacity'),
          );
          await tester.tap(recheck);
          await tester.pumpAndSettle();
          expect(fullNotice, findsOneWidget);
          expect(h.groups.calls, ['join:$code']);
          invites.previewError = null;
          invites.preview = groupPreview(memberCount: 9);
          h.groups.joinError = null;
          await tester.tap(recheck);
          await tester.pumpAndSettle();
          expect(fullNotice, findsNothing);
          expect(recheck, findsNothing);
          expect(
            find.text(vi ? '9/10 người' : '9 of 10 people'),
            findsOneWidget,
          );
          await tester.tap(submit());
          await tester.pumpAndSettle();
          expect(h.groups.calls, ['join:$code', 'join:$code']);
          expect(h.location, '/groups/g1');
        },
      );
    }

    testWidgets('offline preview falls back to the plain join flow', (
      tester,
    ) async {
      final invites = FakeGroupInviteRepository()
        ..previewError = const GroupException.of(OurneyErrorCode.offline);
      final h = await pumpGroups(
        tester,
        location: '/join/$code',
        invites: invites,
      );
      expect(find.byKey(const ValueKey('groups-join-preview')), findsNothing);
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:$code']);
    });
  });
}
