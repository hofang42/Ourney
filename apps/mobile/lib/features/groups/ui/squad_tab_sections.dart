import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../ui/ui.dart';
import '../../journeys/l10n/generated/journeys_localizations.dart';
import '../../journeys/ui/journey_actions.dart';
import '../data/groups_providers.dart';
import '../domain/invite_code.dart';
import '../groups_paths.dart';
import '../l10n/generated/groups_localizations.dart';
import 'group_errors.dart';
import 'group_photo.dart' show groupAvatarImage;
import 'group_preview_card.dart' show groupTypeBadgeId;
import 'group_safety_hooks.dart';

/// Formats raw input as `XXXX-XXXX` (V2 `join-inline` input).
class _InviteCodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = parseInviteInput(newValue.text);
    final clipped = raw.length > inviteCodeLength
        ? raw.substring(0, inviteCodeLength)
        : raw;
    final text = clipped.length > 4
        ? '${clipped.substring(0, 4)}-${clipped.substring(4)}'
        : clipped;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// V2 `.join-inline`: label, code field with a paste button and a primary
/// "Join" that opens the join screen with the code (enabled at 8 characters).
class SquadJoinInline extends StatefulWidget {
  const SquadJoinInline({
    required this.enabled,
    this.focusNode,
    this.onPasteRead,
    super.key,
  });

  final bool enabled;
  final FocusNode? focusNode;

  /// Test hook replacing the clipboard read.
  final Future<String?> Function()? onPasteRead;

  @override
  State<SquadJoinInline> createState() => _SquadJoinInlineState();
}

class _SquadJoinInlineState extends State<SquadJoinInline> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _code => parseInviteInput(_controller.text);
  bool get _valid => isValidInviteCode(_code);

  Future<void> _paste() async {
    final text =
        await (widget.onPasteRead?.call() ??
            Clipboard.getData(Clipboard.kTextPlain).then((d) => d?.text));
    if (!mounted) return;
    final formatted = _InviteCodeFormatter().formatEditUpdate(
      TextEditingValue.empty,
      TextEditingValue(text: text ?? ''),
    );
    if (!isValidInviteCode(parseInviteInput(formatted.text))) {
      showUiToast(context, GroupsL10n.of(context).groups_pasteNoCode);
      return;
    }
    _controller.value = formatted;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiTextField(
          label: l10n.groups_codeLabel,
          fieldKey: const ValueKey('squad-join-field'),
          controller: _controller,
          focusNode: widget.focusNode,
          hint: l10n.groups_codeHint,
          enabled: widget.enabled,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [_InviteCodeFormatter()],
          onChanged: (_) => setState(() {}),
          trailing: IntrinsicWidth(
            child: UiTextAction(
              key: const ValueKey('squad-join-paste'),
              label: l10n.groups_pasteCode,
              size: 14,
              onPressed: widget.enabled ? _paste : null,
            ),
          ),
        ),
        const SizedBox(height: UiSpace.md),
        UiButton(
          key: const ValueKey('squad-join-submit'),
          label: l10n.groups_joinAction,
          onPressed: widget.enabled && _valid
              ? () => context.push(AppRoutes.join(_code))
              : null,
        ),
      ],
    );
  }
}

/// V2 `.groups-today`: one overview card per group with the day's
/// check-ins, an avatar row (checked time or "not yet") and a member sheet.
class SquadTodayStrip extends StatelessWidget {
  const SquadTodayStrip({required this.groups, this.buildCard, super.key});

  final List<Journey> groups;
  final Widget Function(Journey, int index)? buildCard;

  @override
  Widget build(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    // Ended groups cannot take check-ins any more: keep them out of "Today"
    // (C-B13).
    var index = 0;
    Widget card(Journey g) =>
        buildCard?.call(g, index++) ?? SquadTodayCard(journey: g);
    final active = [
      for (final g in groups)
        if (g.status == JourneyStatus.active && !g.whenProgress) g,
    ];
    final occasional = [
      for (final g in groups)
        if (g.status == JourneyStatus.active && g.whenProgress) g,
    ];
    final finished = [
      for (final g in groups)
        if (g.status != JourneyStatus.active) g,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active.isNotEmpty) UiListHeading(title: l10n.groups_todayHeading),
        for (final g in active) card(g),
        if (occasional.isNotEmpty)
          UiListHeading(title: JourneysL10n.of(context).journeys_whenProgress),
        for (final g in occasional) card(g),
        if (finished.isNotEmpty) ...[
          UiListHeading(
            key: const ValueKey('squad-finished-heading'),
            title: l10n.groups_finishedSection,
          ),
          for (final g in finished) card(g),
        ],
      ],
    );
  }
}

/// Loading placeholder of the strip (V2 `groups-skeleton`).
class SquadTodaySkeleton extends StatelessWidget {
  const SquadTodaySkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    key: ValueKey('squad-skeleton'),
    children: [
      UiSkeleton(height: 112, radius: UiRadius.card),
      SizedBox(height: UiSpace.md),
      UiSkeleton(height: 112, radius: UiRadius.card),
    ],
  );
}

class SquadTodayCard extends ConsumerWidget {
  const SquadTodayCard({required this.journey, super.key});

  final Journey journey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    final blocked = ref.watch(groupBlockedIdsProvider).asData?.value ?? {};
    final roster = ref.watch(groupTodayProvider(journey.id)).asData?.value;
    final members = [
      for (final m in roster ?? const <MemberToday>[])
        if (!blocked.contains(m.userId)) m,
    ];
    final done = members.where((m) => m.checkedIn).length;
    final maxShown = MediaQuery.sizeOf(context).width < 360 ? 4 : 5;
    final shown = members.take(maxShown).toList();
    final status = journey.status != JourneyStatus.active
        ? l10n.groups_statusEnded
        : journey.whenProgress
        ? (roster == null ? null : l10n.groups_memberCount(members.length))
        : l10n.groups_checkedInCount(done, members.length);
    final openLabel = journey.whenProgress
        ? l10n.groups_openSquad(journey.title)
        : l10n.groups_openTodayOf(journey.title);
    // The whole card is one pressable (sticker press, button semantics named
    // after the group, >= 48dp): not just the title text. Member chips keep
    // their own nested hit areas, which win over the card.
    return Padding(
      key: ValueKey('squad-today-${journey.id}'),
      padding: const EdgeInsets.only(bottom: UiSpace.md),
      child: UiCard(
        key: ValueKey('squad-today-open-${journey.id}'),
        padding: EdgeInsets.zero,
        radius: UiRadius.card,
        shadowOffset: UiShadow.small,
        onPressed: () => context.push(GroupsPaths.today(journey.id)),
        semanticLabel: status == null ? openLabel : '$openLabel, $status',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: UiSize.tap),
                child: Padding(
                  padding: const EdgeInsets.all(UiSpace.md),
                  child: Row(
                    children: [
                      UiTypeBadge(
                        type: groupTypeBadgeId(journey.templateId.wireName),
                        size: 44,
                      ),
                      const SizedBox(width: UiSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              journey.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.body(
                                size: 16,
                                weight: FontWeight.w700,
                                height: 1.35,
                                color: ui.ink,
                              ),
                            ),
                            if (status != null)
                              Text(
                                status,
                                style: UiText.body(
                                  size: 12,
                                  height: 1.4,
                                  color: ui.inkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (shown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  UiSpace.sm,
                  0,
                  UiSpace.sm,
                  UiSpace.md,
                ),
                child: Row(
                  children: [
                    for (final m in shown)
                      Expanded(
                        child: _MemberChip(journey: journey, member: m),
                      ),
                    if (members.length > maxShown)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        // Part of the card's tap area, but kept out of its
                        // spoken label (the label names the group only).
                        child: ExcludeSemantics(
                          child: Text(
                            l10n.groups_overflowMore(members.length - maxShown),
                            key: ValueKey('squad-overflow-${journey.id}'),
                            style: UiText.body(
                              size: 12,
                              weight: FontWeight.w800,
                              height: 1.3,
                              color: ui.inkMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _hhmm(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}';
}

class _MemberChip extends ConsumerWidget {
  const _MemberChip({required this.journey, required this.member});

  final Journey journey;
  final MemberToday member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    final checked = member.checkedIn;
    final shot = member.todayCheckIn;
    // A reported photo (L7) still counts, without its time.
    final caption = journey.whenProgress
        ? member.displayName
        : shot != null
        ? _hhmm(shot.capturedAt)
        : checked
        ? l10n.groups_statusDone
        : journey.status != JourneyStatus.active
        ? l10n.groups_statusEnded
        : l10n.groups_memberWaiting;
    return UiPressable(
      key: ValueKey('squad-member-${member.userId}'),
      onPressed: () => showSquadMemberSheet(context, journey, member),
      semanticLabel: journey.whenProgress
          ? member.displayName
          : '${member.displayName}, $caption',
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(UiRadius.input),
      minSize: const Size(UiSize.tap, UiSize.tap),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(
              opacity: journey.whenProgress || checked ? 1 : 0.55,
              child: UiAvatar(
                name: member.displayName,
                colorIndex: UiAvatar.indexFor(member.userId),
                size: UiSize.avatarLarge,
                image: groupAvatarImage(ref, member.avatarPath),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!journey.whenProgress) ...[
                  OurneyIcon(
                    name: checked ? 'check' : 'clock',
                    size: 12,
                    flat: true,
                    color: checked ? ui.ink : ui.inkMuted,
                  ),
                  const SizedBox(width: 2),
                ],
                Flexible(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(
                      size: 11,
                      height: 1.3,
                      color: journey.whenProgress || checked
                          ? ui.ink
                          : ui.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// V2 `MemberSheet` (member view): avatar, name, handle, today's status +
/// streak, check-in action for the caller or safety actions for other members.
Future<void> showSquadMemberSheet(
  BuildContext context,
  Journey journey,
  MemberToday member,
) {
  return showUiSheet<void>(
    context: context,
    builder: (sheetContext) =>
        _MemberSheet(journey: journey, member: member, hostContext: context),
  );
}

class _MemberSheet extends ConsumerWidget {
  const _MemberSheet({
    required this.journey,
    required this.member,
    required this.hostContext,
  });

  final Journey journey;
  final MemberToday member;
  final BuildContext hostContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    final hooks = ref.watch(groupSafetyHooksProvider);
    final isMe = ref.watch(currentUserIdProvider) == member.userId;
    final checked = member.checkedIn;
    final username = member.username;
    void close() => Navigator.of(context).pop();
    return Padding(
      padding: const EdgeInsets.fromLTRB(UiSpace.xl, 0, UiSpace.xl, UiSpace.xl),
      child: Column(
        key: const ValueKey('squad-member-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: UiAvatar(
              name: member.displayName,
              colorIndex: UiAvatar.indexFor(member.userId),
              size: UiSize.avatarXL,
              image: groupAvatarImage(ref, member.avatarPath),
            ),
          ),
          const SizedBox(height: UiSpace.md),
          Semantics(
            header: true,
            child: Text(
              member.displayName,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: UiText.heading(
                font: 'Space Grotesk',
                size: 24,
                height: 1.3,
                color: ui.ink,
              ),
            ),
          ),
          if (username != null && username.isNotEmpty)
            Text(
              l10n.groups_memberHandle(username),
              textAlign: TextAlign.center,
              style: UiText.muted(color: ui.inkMuted, size: 14),
            ),
          if (!journey.whenProgress) ...[
            const SizedBox(height: UiSpace.sm),
            Wrap(
              key: const ValueKey('squad-member-status'),
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: UiSpace.md,
              runSpacing: UiSpace.xs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OurneyIcon(
                      name: checked ? 'check-circle' : 'clock',
                      size: 16,
                      flat: true,
                      color: checked ? ui.success : ui.inkMuted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        switch (member.todayCheckIn) {
                          final shot? => l10n.groups_memberCheckedAt(
                            _hhmm(shot.capturedAt),
                          ),
                          null when checked => l10n.groups_doneSection,
                          null when journey.status != JourneyStatus.active =>
                            l10n.groups_statusEnded,
                          null => l10n.groups_memberNotYetToday,
                        },
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 13,
                          weight: FontWeight.w600,
                          height: 1.4,
                          color: checked ? ui.ink : ui.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (member.currentStreak > 0)
                  Row(
                    key: const ValueKey('squad-member-streak'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const OurneyIcon(name: 'flame', size: 16),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l10n.groups_memberStreak(member.currentStreak),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.body(
                            size: 13,
                            weight: FontWeight.w700,
                            height: 1.4,
                            color: ui.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          const SizedBox(height: UiSpace.xl),
          if (isMe)
            journey.status != JourneyStatus.active
                ? const SizedBox.shrink()
                : journey.whenProgress || checked
                ? UiButton.secondary(
                    key: const ValueKey('squad-member-checkin'),
                    glyph: const OurneyIcon(name: 'camera', flat: true),
                    label: l10n.groups_memberAddPhoto,
                    onPressed: () async {
                      close();
                      await checkInNow(hostContext, ref, journey.id);
                    },
                  )
                : UiButton(
                    key: const ValueKey('squad-member-checkin'),
                    glyph: const OurneyIcon(name: 'camera', flat: true),
                    label: l10n.groups_memberCheckInNow,
                    onPressed: () async {
                      close();
                      await checkInNow(hostContext, ref, journey.id);
                    },
                  )
          else if (hooks.onReport != null || hooks.onBlock != null)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: UiSpace.md,
              runSpacing: UiSpace.xs,
              children: [
                if (hooks.onReport != null)
                  _MemberSheetAction(
                    key: const ValueKey('squad-member-report'),
                    icon: 'warning',
                    label: l10n.groups_memberReport,
                    onPressed: () async {
                      close();
                      await hooks.onReport!(
                        hostContext,
                        userId: member.userId,
                        displayName: member.displayName,
                        checkInId: member.todayCheckIn?.id,
                      );
                    },
                  ),
                if (hooks.onBlock != null)
                  _MemberSheetAction(
                    key: const ValueKey('squad-member-block'),
                    icon: 'block',
                    label: l10n.groups_memberBlock,
                    color: ui.danger,
                    onPressed: () async {
                      close();
                      await hooks.onBlock!(
                        hostContext,
                        userId: member.userId,
                        displayName: member.displayName,
                      );
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MemberSheetAction extends StatelessWidget {
  const _MemberSheetAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    super.key,
  });

  final String icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = color ?? ui.inkSoft;
    return UiPressable(
      onPressed: onPressed,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: UiSize.tap),
        padding: const EdgeInsets.symmetric(horizontal: UiSpace.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OurneyIcon(name: icon, size: 16, flat: true, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.body(
                  size: 14,
                  weight: FontWeight.w700,
                  height: 1.35,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// V2 `.pending-invites`: "{inviter} invited you to {group}" with Join/Skip.
class SquadPendingInvites extends ConsumerStatefulWidget {
  const SquadPendingInvites({super.key});

  @override
  ConsumerState<SquadPendingInvites> createState() =>
      _SquadPendingInvitesState();
}

class _SquadPendingInvitesState extends ConsumerState<SquadPendingInvites> {
  final _busy = <String>{};

  Future<void> _respond(GroupInvitation inv, {required bool accept}) async {
    if (!_busy.add(inv.id)) return;
    setState(() {});
    try {
      if (accept) {
        final id = await acceptGroupInvitation(
          ProviderScope.containerOf(context, listen: false),
          inv.id,
        );
        if (mounted) context.go(GroupsPaths.today(id));
      } else {
        await ref.read(groupInviteRepositoryProvider).decline(inv.id);
        ref.invalidate(groupInvitationsProvider);
      }
    } on Object catch (e) {
      if (mounted) showGroupSnack(context, groupErrorMessage(context, e));
    } finally {
      if (mounted) {
        setState(() => _busy.remove(inv.id));
      } else {
        _busy.remove(inv.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    // An invite from someone just blocked disappears at once (C-B3).
    final blocked =
        ref.watch(groupBlockedIdsProvider).value ?? const <String>{};
    final invites = [
      for (final inv
          in ref.watch(groupInvitationsProvider).asData?.value ??
              const <GroupInvitation>[])
        if (!blocked.contains(inv.inviter.userId)) inv,
    ];
    if (invites.isEmpty) return const SizedBox.shrink();
    final radius = BorderRadius.circular(UiRadius.card);
    return Column(
      key: const ValueKey('squad-pending-invites'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiListHeading(title: l10n.groups_pendingInvitesHeading),
        for (final inv in invites)
          Padding(
            padding: const EdgeInsets.only(bottom: UiSpace.md),
            child: Container(
              key: ValueKey('squad-invite-${inv.id}'),
              padding: const EdgeInsets.all(UiSpace.md),
              decoration: BoxDecoration(
                color: ui.surface,
                borderRadius: radius,
                border: ui.stickerBorder(),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.groups_inviteLine(
                      inv.inviter.displayName.isEmpty
                          ? inv.inviter.username
                          : inv.inviter.displayName,
                      inv.title,
                    ),
                    style: UiText.body(
                      size: 14,
                      weight: FontWeight.w700,
                      height: 1.4,
                      color: ui.ink,
                    ),
                  ),
                  const SizedBox(height: UiSpace.sm),
                  Row(
                    children: [
                      Expanded(
                        child: UiButton(
                          key: ValueKey('squad-invite-accept-${inv.id}'),
                          compact: true,
                          label: l10n.groups_inviteAccept,
                          onPressed: _busy.contains(inv.id)
                              ? null
                              : () => _respond(inv, accept: true),
                        ),
                      ),
                      const SizedBox(width: UiSpace.sm),
                      Expanded(
                        child: UiButton.secondary(
                          key: ValueKey('squad-invite-skip-${inv.id}'),
                          compact: true,
                          label: l10n.groups_inviteSkip,
                          onPressed: _busy.contains(inv.id)
                              ? null
                              : () => _respond(inv, accept: false),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
