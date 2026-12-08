import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/redirect.dart' show kMalformedInviteSegment;
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/ui/ui.dart' show UiButton;
import 'package:ourney_core/ourney_core.dart';

import 'groups_fakes.dart';

void main() {
  group('Join by code (FR-D1/D2)', () {
    testWidgets('typing after Paste keeps the typed group at submit', (
      tester,
    ) async {
      final clipboard = Completer<String?>();
      final h = await pumpGroups(
        tester,
        location: '/join',
        overrides: [
          groupClipboardReaderProvider.overrideWithValue(
            () => clipboard.future,
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('groups-join-paste')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('groups-join-code')),
        'ZZ99YY88',
      );
      clipboard.complete('ABCD2345');
      await tester.pumpAndSettle();
      expect(find.text('ZZ99YY88'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:ZZ99YY88']);
    });

    testWidgets('only the most recent Paste provides the join code', (
      tester,
    ) async {
      final old = Completer<String?>();
      var reads = 0;
      final h = await pumpGroups(
        tester,
        location: '/join',
        overrides: [
          groupClipboardReaderProvider.overrideWithValue(() {
            if (++reads == 1) return old.future;
            return Future.value('ZZ99YY88');
          }),
        ],
      );
      final paste = find.byKey(const ValueKey('groups-join-paste'));
      await tester.tap(paste);
      await tester.pump();
      await tester.tap(paste);
      await tester.pumpAndSettle();
      expect(find.text('ZZ99YY88'), findsOneWidget);
      old.complete('ABCD2345');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:ZZ99YY88']);
    });

    testWidgets(
      'clipboard failure preserves the code and paste can be retried',
      (tester) async {
        var reads = 0;
        final h = await pumpGroups(
          tester,
          location: '/join',
          overrides: [
            groupClipboardReaderProvider.overrideWithValue(() async {
              if (++reads == 1) throw StateError('clipboard unavailable');
              return 'ZZ99YY88';
            }),
          ],
        );
        await tester.enterText(
          find.byKey(const ValueKey('groups-join-code')),
          'ABCD2345',
        );
        final paste = find.byKey(const ValueKey('groups-join-paste'));
        await tester.tap(paste);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('ABCD2345'), findsOneWidget);
        await tester.tap(paste);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
        await tester.pumpAndSettle();
        expect(h.groups.calls, ['join:ZZ99YY88']);
      },
    );

    testWidgets('deep link pre-fills the code; joining opens Today', (
      tester,
    ) async {
      final g = groupJourney();
      final h = await pumpGroups(
        tester,
        location: AppRoutes.join('abcd1234'),
        journeys: FakeJourneyRepository(journeys: [g]),
        groups: FakeGroupRepository(
          today: {
            'g1': [memberToday(me, 'Me')],
          },
        ),
      );
      expect(find.text("You're invited to a squad journey"), findsOneWidget);
      expect(find.text('ABCD1234'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:ABCD1234']);
      expect(h.location, '/groups/g1');
      expect(find.byKey(const ValueKey('group-today')), findsOneWidget);
    });

    testWidgets('manual entry: button enabled only for 8 characters', (
      tester,
    ) async {
      final h = await pumpGroups(tester, location: '/join');
      final submit = find.byKey(const ValueKey('groups-join-submit'));
      await tester.enterText(
        find.byKey(const ValueKey('groups-join-code')),
        'ab-12',
      );
      await tester.pump();
      await tester.tap(submit);
      await tester.pump();
      expect(h.groups.calls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('groups-join-code')),
        'zz99yy88',
      );
      await tester.pump();
      expect(find.text('ZZ99YY88'), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(h.groups.calls, ['join:ZZ99YY88']);
    });

    testWidgets('UX-30: changing the invite path resets the join screen', (
      tester,
    ) async {
      final invites = FakeGroupInviteRepository(preview: groupPreview());
      final h = await pumpGroups(
        tester,
        location: AppRoutes.join('ABCD1234'),
        invites: invites,
      );
      final error = find.byKey(const ValueKey('groups-join-error'));
      expect(find.text('ABCD1234'), findsOneWidget);
      expect(error, findsNothing);

      await h.go(tester, AppRoutes.join(kMalformedInviteSegment));
      expect(error, findsOneWidget);
      expect(find.text('ABCD1234'), findsNothing);

      await h.go(tester, AppRoutes.join('ZZ99YY88'));
      expect(error, findsNothing);
      expect(find.text('ZZ99YY88'), findsOneWidget);
      expect(invites.calls.where((call) => call.startsWith('preview:')), [
        'preview:ABCD1234',
        'preview:ZZ99YY88',
      ]);
    });

    testWidgets(
      'UX-15 & UX-30: Paste button fills code from clipboard, and malformed deep link shows error',
      (tester) async {
        final h = await pumpGroups(
          tester,
          location: AppRoutes.join('bad'),
          clipboardText: 'https://ourney.tech/j/abcd2345',
        );
        // Malformed initial deep link `/join/bad` immediately shows invalid-code error (UX-30).
        expect(find.byKey(const ValueKey('groups-join-error')), findsOneWidget);

        // Tapping Paste extracts the 8-char invite code from the clipboard URL (UX-15).
        await tester.tap(find.byKey(const ValueKey('groups-join-paste')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('groups-join-error')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
        await tester.pumpAndSettle();
        expect(h.groups.calls, ['join:ABCD2345']);
      },
    );

    for (final lang in ['en', 'vi']) {
      final vi = lang == 'vi';
      testWidgets(
        'one editable invite field supports semantics and paste ($lang)',
        (tester) async {
          final invites = FakeGroupInviteRepository(preview: groupPreview());
          await pumpGroups(
            tester,
            location: '/join',
            locale: Locale(lang),
            invites: invites,
            clipboardText: 'https://ourney.tech/j/zz99-yy88',
          );
          final field = find.semantics.byPredicate(
            (n) => n.flagsCollection.isTextField,
          );
          expect(field, findsOne);
          expect(field.evaluate().single.label, vi ? 'Mã mời' : 'Invite code');
          tester.semantics.tap(field);
          await tester.pump();
          expect(
            field.evaluate().single.getSemanticsData().hasAction(
              SemanticsAction.setText,
            ),
            isTrue,
          );
          tester.semantics.setText(field, 'ab12');
          await tester.pump();
          expect(field.evaluate().single.value, 'AB12');
          await tester.tap(find.byKey(const ValueKey('groups-join-paste')));
          await tester.pumpAndSettle();
          expect(field.evaluate().single.value, 'ZZ99YY88');
          tester.semantics.setText(field, 'zz99xy88');
          await tester.pumpAndSettle();
          expect(field.evaluate().single.value, 'ZZ99XY88');
          expect(
            invites.calls,
            containsAllInOrder(['preview:ZZ99YY88', 'preview:ZZ99XY88']),
          );
          final traversal = tester.semantics
              .simulatedAccessibilityTraversal()
              .map((n) => n.label);
          expect(
            traversal,
            containsAllInOrder([
              vi ? 'Mã mời' : 'Invite code',
              contains('Hoi IELTS'),
              vi ? 'Tham gia' : 'Join squad',
            ]),
          );
          tester.semantics.setText(field, '');
          await tester.pumpAndSettle();
          expect(field.evaluate().single.value, isEmpty);
          expect(
            find.byKey(const ValueKey('groups-join-preview')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'overlength entry and paste stay visible and can be corrected ($lang)',
        (tester) async {
          final invites = FakeGroupInviteRepository(preview: groupPreview());
          final h = await pumpGroups(
            tester,
            location: '/join',
            locale: Locale(lang),
            invites: invites,
            clipboardText: 'https://ourney.tech/j/zz99yy887',
          );
          final field = find.byKey(const ValueKey('groups-join-code'));
          final submit = find.byKey(const ValueKey('groups-join-submit'));
          final preview = find.byKey(const ValueKey('groups-join-preview'));
          final error = find.text(
            vi
                ? 'Mã mời gồm đúng 8 chữ cái hoặc chữ số.'
                : 'Invite codes have exactly 8 letters or digits.',
          );
          await tester.enterText(field, 'abcd-1234');
          await tester.pumpAndSettle();
          expect(preview, findsOneWidget);
          await tester.enterText(field, 'ABCD12345');
          await tester.pumpAndSettle();
          expect(find.text('ABCD12345'), findsOneWidget);
          expect(error, findsOneWidget);
          expect(preview, findsNothing);
          expect(tester.widget<UiButton>(submit).onPressed, isNull);
          await tester.tap(find.byKey(const ValueKey('groups-join-paste')));
          await tester.pumpAndSettle();
          expect(find.text('ZZ99YY887'), findsOneWidget);
          expect(error, findsOneWidget);
          expect(invites.calls.where((c) => c.startsWith('preview:')), [
            'preview:ABCD1234',
          ]);
          // Delete the extra digit and correct a lowercase letter in the middle.
          await tester.showKeyboard(field);
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'ZZ99xY88',
              selection: TextSelection.collapsed(offset: 5),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(field).controller!.selection.extentOffset,
            5,
          );
          expect(error, findsNothing);
          expect(preview, findsOneWidget);
          await tester.tap(submit);
          await tester.pumpAndSettle();
          expect(h.groups.calls, ['join:ZZ99XY88']);
        },
      );
    }

    final errors = {
      OurneyErrorCode.notFound: 'No squad uses this code.',
      OurneyErrorCode.blocked: "You can't join this squad.",
      OurneyErrorCode.ended: 'This journey has ended.',
      OurneyErrorCode.offline: "You're offline.",
    };
    for (final entry in errors.entries) {
      testWidgets('maps ${entry.key.wireName}', (tester) async {
        final repo = FakeGroupRepository()
          ..joinError = GroupException(entry.key.wireName);
        final h = await pumpGroups(
          tester,
          location: AppRoutes.join('ABCD1234'),
          groups: repo,
        );
        await tester.tap(find.byKey(const ValueKey('groups-join-submit')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('groups-join-error')), findsOneWidget);
        expect(find.textContaining(entry.value), findsOneWidget);
        expect(h.location, '/join/ABCD1234');
      });
    }
  });
}
