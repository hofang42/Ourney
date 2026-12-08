import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../app/redirect.dart' show ProfileGateStatus;
import '../../../ui/ui.dart';
import '../../journeys/data/journeys_providers.dart' show rootError;
import '../../profile/profile_providers.dart' show profileGateStatusProvider;
import '../../profile/share_privacy_sync.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../data/groups_providers.dart';
import '../domain/invite_code.dart';
import '../groups_paths.dart';
import '../l10n/generated/groups_localizations.dart';
import 'group_errors.dart';
import 'group_preview_card.dart';

/// `/join` (manual entry) and `/join/:code` (`ourney://join/<code>`), FR-D1.
///
/// Figma `JoinScreen`: an 8-box code input; once 8 characters are typed the
/// group is previewed (`preview_group_by_code`: name, owner, members, length,
/// progress) without joining. Confirming calls `GroupRepository.joinByCode`
/// and opens the group's "Today" screen. When the preview is unavailable
/// (offline, not wired) the plain join flow still works.
class JoinScreen extends ConsumerStatefulWidget {
  const JoinScreen({this.initialCode, super.key});

  final String? initialCode;

  @override
  ConsumerState<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends ConsumerState<JoinScreen> {
  late final TextEditingController _code = TextEditingController(
    text: parseInviteInput(widget.initialCode ?? ''),
  );
  final FocusNode _focus = FocusNode();
  bool _busy = false;
  int _codeRevision = 0;
  late bool _showCodeError =
      (widget.initialCode?.trim().isNotEmpty ?? false) &&
      !isValidInviteCode(parseInviteInput(widget.initialCode!));
  String? _error;
  ({String code, int? capacity})? _lastFull;

  Future<void> _pasteCode() async {
    if (_busy) return;
    final revision = ++_codeRevision;
    final l10n = GroupsL10n.of(context);
    final String? raw;
    try {
      raw = await ref.read(groupClipboardReaderProvider)();
    } on Object catch (e) {
      if (mounted && revision == _codeRevision) {
        showGroupSnack(context, groupErrorMessage(context, e));
      }
      return;
    }
    if (!mounted || revision != _codeRevision) return;
    if (raw == null || raw.trim().isEmpty) {
      showGroupSnack(context, l10n.groups_pasteNoCode);
      return;
    }
    final parsed = parseInviteInput(raw);
    final text = parsed.isEmpty ? raw.trim() : parsed;
    _code.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _showCodeError = !isValidInviteCode(text);
      _error = null;
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Error of the lookup that proves the join cannot work (unknown code,
  /// throttled). Offline/other failures return null: the plain join flow
  /// stays available.
  OurneyException? _blockingError(AsyncValue<GroupPreview> async) {
    final error = async.error;
    if (error == null) return null;
    final e = rootError(error);
    if (e is OurneyException &&
        (e.error == OurneyErrorCode.notFound ||
            e.error == OurneyErrorCode.rateLimited)) {
      return e;
    }
    return null;
  }

  bool _awaitingFullCheck(AsyncValue<GroupPreview>? async) =>
      _lastFull?.code == _code.text &&
      (async == null || async.isLoading || async.hasError);

  Future<void> _checkCapacity(String code, int? capacity) async {
    setState(() {
      _busy = false;
      _lastFull = (code: code, capacity: capacity);
      _error = null;
    });
    try {
      final updated = await ref.refresh(groupPreviewProvider(code).future);
      if (mounted &&
          _lastFull?.code == code &&
          updated.state != GroupPreviewState.full) {
        setState(() => _lastFull = null);
      }
    } on Object {
      // Keep the confirmed full state and the recheck action while offline.
    }
  }

  bool _canConfirm(AsyncValue<GroupPreview>? async) {
    if (_busy || !isValidInviteCode(_code.text) || _awaitingFullCheck(async)) {
      return false;
    }
    if (async == null) return true;
    if (_blockingError(async) != null) return false;
    final p = async.asData?.value;
    if (p == null) return true; // loading, or no preview available
    return p.state == GroupPreviewState.open ||
        p.state == GroupPreviewState.member;
  }

  Future<void> _join() async {
    final code = _code.text;
    if (_busy) return;
    if (!isValidInviteCode(code)) {
      setState(() => _showCodeError = true);
      return;
    }
    final ready =
        ref.read(profileGateStatusProvider) == ProfileGateStatus.ready;
    final preview = ready ? ref.read(groupPreviewProvider(code)) : null;
    if (!_canConfirm(preview)) return;
    setState(() {
      _codeRevision++;
      _busy = true;
      _error = null;
    });
    final reminders = ref.read(reminderSchedulerProvider);
    try {
      final journeyId = await ref
          .read(groupRepositoryProvider)
          .joinByCode(code);
      unawaited(reminders.reschedule());
      // Carry the Settings share-privacy switches over to the new membership.
      unawaited(pushSharePrivacyToJourney(ref, journeyId));
      if (!mounted) return;
      context.go(GroupsPaths.today(journeyId));
    } on Object catch (e) {
      if (!mounted) return;
      final cause = rootError(e);
      if (cause is OurneyException && cause.error == OurneyErrorCode.full) {
        await _checkCapacity(code, preview?.asData?.value.maxMembers);
        return;
      }
      setState(() {
        _busy = false;
        _error = groupErrorMessage(context, e);
      });
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.groups);
    }
  }

  Widget _rules(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    return UiCard(
      radius: UiRadius.menu,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const OurneyIcon(name: 'squad', size: 26),
          const SizedBox(width: UiSpace.md),
          Expanded(
            child: Text(
              l10n.groups_joinRules,
              style: UiText.body(size: 13, height: 1.5, color: ui.ink),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewSection(
    BuildContext context,
    AsyncValue<GroupPreview>? async,
  ) {
    final l10n = GroupsL10n.of(context);
    if (_awaitingFullCheck(async)) {
      return _fullNotice(
        context,
        capacity: _lastFull?.capacity,
        checking: async?.isLoading ?? false,
      );
    }
    if (async == null) return _rules(context);
    final blocking = _blockingError(async);
    if (blocking != null) {
      return UiInlineError(
        key: const ValueKey('groups-join-preview-error'),
        message: groupErrorMessage(context, blocking),
      );
    }
    final preview = async.asData?.value;
    if (preview != null) {
      final stateMessage = switch (preview.state) {
        GroupPreviewState.ended => l10n.groups_errorEnded,
        GroupPreviewState.full => null,
        GroupPreviewState.member => l10n.groups_previewAlreadyMember,
        GroupPreviewState.open => null,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GroupPreviewCard(preview: preview),
          if (preview.state == GroupPreviewState.full) ...[
            const SizedBox(height: UiSpace.md),
            _fullNotice(context, capacity: preview.maxMembers),
          ],
          if (stateMessage != null) ...[
            const SizedBox(height: UiSpace.md),
            UiInlineError(
              key: const ValueKey('groups-join-preview-state'),
              message: stateMessage,
            ),
          ],
        ],
      );
    }
    if (async.isLoading) {
      return Semantics(
        label: l10n.groups_previewLoading,
        child: const UiSkeleton(
          key: ValueKey('groups-join-preview-loading'),
          height: 180,
          radius: UiRadius.menu,
        ),
      );
    }
    return _rules(context);
  }

  Widget _fullNotice(
    BuildContext context, {
    int? capacity,
    bool checking = false,
  }) {
    final l10n = GroupsL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiInlineError(
          key: const ValueKey('groups-join-preview-state'),
          message: capacity == null
              ? l10n.groups_errorFull
              : l10n.groups_errorFullCapacity(capacity),
        ),
        const SizedBox(height: UiSpace.sm),
        UiButton.secondary(
          key: const ValueKey('groups-join-check-capacity'),
          label: l10n.groups_checkCapacity,
          loading: checking,
          onPressed: checking
              ? null
              : () => _checkCapacity(_code.text, capacity),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    final backHeader = UiBackHeader(
      onBack: _back,
      backLabel: MaterialLocalizations.of(context).backButtonTooltip,
      title: l10n.groups_joinTitle,
    );
    if (ref.watch(appConfigProvider).localOnly) {
      return UiScaffold(
        key: const ValueKey('groups-join-screen'),
        scroll: false,
        padTop: 0,
        child: Column(
          children: [
            backHeader,
            const Expanded(child: UiFillScroll(child: GroupsNeedsServer())),
          ],
        ),
      );
    }
    final code = _code.text;
    final invalidInput =
        _showCodeError ||
        code.length > inviteCodeLength ||
        code.contains(RegExp('[^A-Z0-9]'));
    final gateReady =
        ref.watch(profileGateStatusProvider) == ProfileGateStatus.ready;
    final async = gateReady && isValidInviteCode(code)
        ? ref.watch(groupPreviewProvider(code))
        : null;
    final preview = async?.asData?.value;
    final hasLinkCode = widget.initialCode != null;
    return UiScaffold(
      key: const ValueKey('groups-join-screen'),
      padTop: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          backHeader,
          const SizedBox(height: UiSpace.sm),
          if (hasLinkCode) ...[
            Semantics(
              header: true,
              child: Text(
                l10n.groups_joinPreviewTitle,
                style: UiText.h2(color: ui.ink),
              ),
            ),
            const SizedBox(height: UiSpace.lg),
          ],
          _CodeBoxes(
            controller: _code,
            focusNode: _focus,
            enabled: !_busy,
            invalid: invalidInput,
            onChanged: () => setState(() {
              _codeRevision++;
              _showCodeError = false;
              _error = null;
            }),
            onSubmitted: _join,
          ),
          if (invalidInput) ...[
            const SizedBox(height: UiSpace.sm),
            UiInlineError(
              key: const ValueKey('groups-join-error'),
              message: l10n.groups_joinInvalidCode,
            ),
          ],
          const SizedBox(height: UiSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: UiButton.secondary(
              key: const ValueKey('groups-join-paste'),
              label: l10n.groups_pasteCode,
              glyph: const OurneyIcon(name: 'copy', size: 17),
              compact: true,
              expand: false,
              onPressed: _busy ? null : _pasteCode,
            ),
          ),
          const SizedBox(height: UiSpace.md),
          _previewSection(context, async),
          if (_error != null) ...[
            const SizedBox(height: UiSpace.lg),
            UiInlineError(
              key: const ValueKey('groups-join-error'),
              message: _error!,
            ),
          ],
          const SizedBox(height: UiSpace.xl),
          UiButton(
            key: const ValueKey('groups-join-submit'),
            label: preview?.state == GroupPreviewState.member
                ? l10n.groups_previewOpenGroup
                : l10n.groups_joinButton,
            glyph: const OurneyIcon(name: 'login', size: 20),
            loading: _busy,
            onPressed: _canConfirm(async) ? _join : null,
          ),
          const SizedBox(height: UiSpace.sm),
          // `.join-later`: leave without joining.
          UiButton.ghost(
            key: const ValueKey('groups-join-later'),
            label: l10n.groups_joinLater,
            onPressed: _busy ? null : _back,
          ),
        ],
      ),
    );
  }
}

/// The same editable field stays in the semantics tree while the eight
/// decorative boxes are shown at rest. Editing exposes the caret and selection.
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.invalid,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool invalid;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  static TextEditingValue _formatCode(
    TextEditingValue old,
    TextEditingValue value,
  ) {
    if (!value.composing.isCollapsed) return value;
    final parsed = parseInviteInput(value.text);
    if (parsed == value.text) return value;
    final link = value.text.contains('/');
    if (link && parsed.isEmpty) return value; // Keep an invalid paste editable.
    int offset(int index) => index < 0 || link
        ? parsed.length
        : parseInviteInput(value.text.substring(0, index)).length;
    return TextEditingValue(
      text: parsed,
      selection: value.selection.copyWith(
        baseOffset: offset(value.selection.baseOffset),
        extentOffset: offset(value.selection.extentOffset),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GroupsL10n.of(context);
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: focusNode,
          builder: (context, _) {
            final showBoxes = !focusNode.hasFocus && !invalid;
            return Stack(
              children: [
                Opacity(
                  opacity: showBoxes ? 0 : 1,
                  alwaysIncludeSemantics: true,
                  child: UiTextField(
                    fieldKey: const ValueKey('groups-join-code'),
                    label: l10n.groups_joinCodeLabel,
                    showLabel: false,
                    controller: controller,
                    focusNode: focusNode,
                    enabled: enabled,
                    invalid: invalid,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      TextInputFormatter.withFunction(_formatCode),
                    ],
                    onChanged: (_) => onChanged(),
                    onSubmitted: (_) => onSubmitted(),
                  ),
                ),
                if (showBoxes)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Row(
                          children: [
                            for (var i = 0; i < inviteCodeLength; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(
                                child: Container(
                                  key: ValueKey('groups-join-box-$i'),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: ui.fill,
                                    borderRadius: BorderRadius.circular(
                                      UiRadius.otp,
                                    ),
                                    border: Border.all(
                                      color: ui.fieldBorder,
                                      width: UiBorder.thin,
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      i < controller.text.length
                                          ? controller.text[i]
                                          : '',
                                      style: UiText.h2(color: ui.ink)
                                          .copyWith(height: 1.3),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (!invalid) ...[
          const SizedBox(height: UiSpace.xs),
          Text(
            l10n.groups_joinCodeHint,
            style: UiText.body(size: 13, color: ui.inkMuted),
          ),
        ],
      ],
    );
  }
}
