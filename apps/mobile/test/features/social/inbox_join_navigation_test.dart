import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney_core/ourney_core.dart';

import '../groups/groups_fakes.dart';
import '../reminders/reminders_fakes.dart' show FakeNotificationGateway;
import 'social_fakes.dart' as social;

class _SlowJoin extends FakeGroupInviteRepository {
  _SlowJoin() : super(invitations: [groupInvitation('i1')]);
  final response = Completer<void>();
  int starts = 0;

  @override
  Future<String> accept(String invitationId) async {
    starts++;
    await response.future;
    return super.accept(invitationId);
  }
}

void main() {
  for (final (succeeds, fromReplies) in [
    (false, true),
    (true, true),
    (true, false),
  ]) {
    testWidgets(
      'late join preserves the draft (success=$succeeds, replies=$fromReplies)',
      (tester) async {
        final invite = _SlowJoin();
        final group = groupJourney(ownerId: 'ha', title: 'Hoi IELTS');
        final chat = social.FakeChatRepository(
          conversations: [
            social.conversation('c1', journey: 'Đọc sách cùng nhau'),
          ],
        );
        final h = await pumpGroups(
          tester,
          location: '/journeys',
          locale: const Locale('vi'),
          invites: invite,
          journeys: FakeJourneyRepository(
            journeys: [group],
            memberships: {'g1': groupMembership(group)},
          ),
          overrides: [
            notificationGatewayProvider.overrideWithValue(
              FakeNotificationGateway(),
            ),
            friendRepositoryProvider.overrideWithValue(
              social.FakeFriendRepository(),
            ),
            chatRepositoryProvider.overrideWithValue(chat),
            shareConsentRepositoryProvider.overrideWithValue(
              social.FakeShareConsentRepository(),
            ),
            insightsRepositoryProvider.overrideWithValue(
              social.FakeInsightsRepository(),
            ),
          ],
        );
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        Finder key(String id) => find.byKey(ValueKey(id));
        Future<void> tap(Finder widget) async {
          await tester.ensureVisible(widget);
          await tester.tap(widget);
          await tester.pumpAndSettle();
        }

        await tap(key('dock-activity'));
        expect(find.text('Ha mời bạn vào Hoi IELTS'), findsOneWidget);
        await tap(
          find.descendant(
            of: key('inbox-group-invite-i1'),
            matching: find.text('Tham gia'),
          ),
        );
        expect(invite.starts, 1);
        if (fromReplies) await tap(find.text('Trả lời'));
        await tap(find.text('Nam Tran'));
        final input = key('chat-input');
        const draft = 'Mai mình đọc tiếp nhé';
        await tester.enterText(input, draft);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.widget<TextField>(input).controller!.text, draft);
        expect(chat.calls.where((call) => call.startsWith('text:')), isEmpty);
        if (succeeds) {
          invite.response.complete();
        } else {
          invite.response.completeError(
            const GroupException.of(OurneyErrorCode.offline),
          );
        }
        await tester.pumpAndSettle();
        expect(h.location, '/chat/c1');
        expect(tester.widget<TextField>(input).controller!.text, draft);
        expect(chat.calls.where((call) => call.startsWith('text:')), isEmpty);
        expect(invite.starts, 1);
        expect(key('ui-toast'), findsOneWidget);
        if (!succeeds) {
          expect(
            find.text('Bạn đang offline. Ourney sẽ tự đồng bộ khi có mạng.'),
            findsOneWidget,
          );
        } else {
          expect(find.text('Bạn đã tham gia Hoi IELTS.'), findsOneWidget);
          expect(find.text('Mở nhóm'), findsOneWidget);
          expect(invite.invitations, isEmpty);
        }
        await tap(key('social-back'));
        await tap(key('inbox-filter-invites'));
        expect(
          key('inbox-group-invite-i1'),
          succeeds ? findsNothing : findsOneWidget,
        );
        if (succeeds) {
          await tap(find.text('Mở nhóm'));
          expect(h.location, '/groups/g1');
        }
        await tester.pump(const Duration(seconds: 12));
        await tester.pumpAndSettle();
        expect(key('ui-toast'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
