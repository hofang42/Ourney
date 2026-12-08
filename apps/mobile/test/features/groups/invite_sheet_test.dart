import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/features/groups/ui/invite_sheet.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import 'groups_fakes.dart';

class _FakeAdmin implements GroupInviteAdminRepository {
  final List<SentGroupInvitation> rows = [
    SentGroupInvitation(
      id: 'i1',
      invitee: const PersonSummary(
        userId: 'u9',
        username: 'lan',
        displayName: 'Lan',
      ),
      inviter: const PersonSummary(
        userId: 'u1',
        username: 'me',
        displayName: 'Me',
      ),
      canRevoke: true,
      createdAt: DateTime(2026, 1, 1),
      expiresAt: DateTime(2026, 1, 8),
    ),
  ];
  final calls = <String>[];

  @override
  Future<List<SentGroupInvitation>> sent(String journeyId) async =>
      List.of(rows);
  @override
  Future<void> revoke(String invitationId) async {
    calls.add('revoke:$invitationId');
    rows.removeWhere((r) => r.id == invitationId);
  }

  @override
  Future<void> renameCouple(String j, String s, String p) async {}
}

class _DelayedInvites extends FakeGroupInviteRepository {
  final firstSend = Completer<void>();
  final handles = <String>[];

  @override
  Future<void> send(String journeyId, {String? userId, String? handle}) async {
    handles.add(handle!);
    if (handles.length == 1) await firstSend.future;
  }
}

Future<void> _openInviteSheet(
  WidgetTester tester,
  FakeGroupInviteRepository invites,
  _FakeAdmin admin, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        groupInviteAdminRepositoryProvider.overrideWithValue(admin),
        groupInviteRepositoryProvider.overrideWithValue(invites),
      ],
      child: testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showGroupInviteSheet(context, 'g1'),
            child: const Text('open'),
          ),
        ),
        brightness: brightness,
        locale: const Locale('en'),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  for (final succeeds in [true, false]) {
    testWidgets(
      'invite completion preserves the next handle (success=$succeeds)',
      (tester) async {
        final invites = _DelayedInvites();
        await _openInviteSheet(tester, invites, _FakeAdmin());
        final field = find.byKey(const ValueKey('invite-handle'));
        final send = find.byKey(const ValueKey('invite-send'));
        await tester.enterText(field, 'minh');
        await tester.tap(send);
        await tester.pump();
        await tester.enterText(field, 'linh');
        // A keyboard submit while the first invitation is pending must also wait.
        await tester.testTextInput.receiveAction(TextInputAction.send);
        expect(invites.handles, ['minh']);
        if (succeeds) {
          invites.firstSend.complete();
        } else {
          invites.firstSend.completeError(StateError('unavailable'));
        }
        await tester.pumpAndSettle();
        expect(find.text('linh'), findsOneWidget);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(invites.handles, ['minh', 'linh']);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          isEmpty,
        );
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('invite sheet sends and revokes ($brightness)', (tester) async {
      final admin = _FakeAdmin();
      final invites = FakeGroupInviteRepository();
      await _openInviteSheet(tester, invites, admin, brightness: brightness);
      expect(find.byKey(const ValueKey('invite-pending-i1')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('invite-handle')),
        'minh',
      );
      await tester.tap(find.byKey(const ValueKey('invite-send')));
      await tester.pumpAndSettle();
      expect(invites.calls, contains('send:g1'));

      await tester.tap(find.byKey(const ValueKey('invite-revoke-i1')));
      await tester.pumpAndSettle();
      expect(admin.calls, isEmpty, reason: 'revoke asks first');
      await tester.tap(find.byKey(const ValueKey('groups-confirm')));
      await tester.pumpAndSettle();
      expect(admin.calls, ['revoke:i1']);
      expect(
        find.byKey(const ValueKey('invite-pending-empty')),
        findsOneWidget,
      );
      // UX-15: GroupInviteSheet offers "Share the code instead" link.
      expect(find.byKey(const ValueKey('invite-share-code')), findsOneWidget);
    });
  }
}
