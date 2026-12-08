import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../data/repositories/chat_repository.dart' show messageLength;
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../../safety/data/safety_providers.dart';
import '../../safety/ui/block_dialogs.dart';
import '../../safety/ui/report_form.dart';
import '../data/social_providers.dart';
import '../l10n/generated/social_localizations.dart';
import '../social_paths.dart';
import 'social_common.dart';

/// Server limit on a text message (SCR-86).
const int kChatMessageMaxLength = 500;

/// SCR-86 `/chat/:id`: 1-1 conversation tied to a journey (S17, S37).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    required this.conversationId,
    this.replyToCheckInId,
    super.key,
  });

  final String conversationId;

  /// Check-in the first message answers ("Reply" under a shared photo).
  final String? replyToCheckInId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _controller = TextEditingController();
  final _inputFocus = FocusNode();
  bool _sending = false;

  /// Identity of the text being composed: a retry of the same text reuses it
  /// (idempotent send); editing the text or a success starts a new one.
  String? _draftId;
  String? _draftText;
  int _draftSeq = 0;
  int _editRevision = 0;

  /// Pending photo context for the next message; cleared once sent.
  String? _replyTo;

  /// Hidden at once while `hideMessage` reaches the stream.
  final Set<String> _hidden = {};

  @override
  void initState() {
    super.initState();
    _replyTo = widget.replyToCheckInId;
    _inputFocus.addListener(_onInputFocus);
    if (!ref.read(appConfigProvider).localOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _markRead());
    }
  }

  void _onInputFocus() => setState(() {});

  @override
  void dispose() {
    _inputFocus
      ..removeListener(_onInputFocus)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _markRead() async {
    if (!mounted) return;
    try {
      await ref.read(chatRepositoryProvider).markRead(widget.conversationId);
    } on Object {
      // Best effort: the unread count catches up on the next open.
    }
  }

  Future<void> _sendText() async {
    final revision = _editRevision;
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final replyTo = _replyTo;
    if (_draftId == null || _draftText != body) {
      _draftId = '${DateTime.now().microsecondsSinceEpoch}-${_draftSeq++}';
      _draftText = body;
    }
    final draftId = _draftId;
    final ok = await runSocialAction(
      context,
      () => ref
          .read(chatRepositoryProvider)
          .sendText(
            widget.conversationId,
            body,
            replyToCheckInId: replyTo,
            draftId: draftId,
          ),
    );
    if (ok) {
      _draftId = null;
      _draftText = null;
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) _replyTo = null;
    });
    if (ok && _editRevision == revision) _controller.clear();
  }

  Future<void> _sendPhoto({required bool camera}) async {
    if (_sending) return;
    final l10n = SocialL10n.of(context);
    List<int>? bytes;
    try {
      bytes = await ref.read(chatPhotoPickerProvider).pick(camera: camera);
    } on Object {
      if (mounted) showSocialSnack(context, l10n.social_photoFailed);
      return;
    }
    if (bytes == null || !mounted) return;
    if (!camera) {
      final confirmed = await showUiSheet<bool>(
        context: context,
        builder: (sheet) {
          final ui = sheet.ui;
          return Column(
            key: const ValueKey('chat-photo-preview-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.social_sendPhotoTitle,
                style: UiText.h2(size: 20, color: ui.ink),
              ),
              const SizedBox(height: UiSpace.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(UiRadius.card),
                child: Container(
                  height: 200,
                  color: ui.fill,
                  alignment: Alignment.center,
                  child: Image.memory(
                    Uint8List.fromList(bytes!),
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: 200,
                    errorBuilder: (_, _, _) => OurneyIcon(
                      name: 'image',
                      size: 40,
                      flat: true,
                      color: ui.inkMuted,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: UiSpace.lg),
              UiButton(
                key: const ValueKey('chat-photo-send'),
                label: l10n.social_sendPhotoConfirm,
                onPressed: () => Navigator.of(sheet).pop(true),
              ),
              const SizedBox(height: UiSpace.sm),
              UiButton.secondary(
                key: const ValueKey('social-cancel'),
                label: AppLocalizations.of(sheet).common_cancel,
                onPressed: () => Navigator.of(sheet).pop(false),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _sending = true);
    final replyTo = _replyTo;
    final ok = await runSocialAction(
      context,
      () => ref
          .read(chatRepositoryProvider)
          .sendPhoto(widget.conversationId, bytes!, replyToCheckInId: replyTo),
    );
    if (mounted) {
      setState(() {
        _sending = false;
        if (ok) _replyTo = null;
      });
    }
  }

  Future<void> _deleteConversation(Conversation? conv) async {
    final l10n = SocialL10n.of(context);
    final name = conv == null ? '' : displayNameOf(conv.other);
    final ok = await confirmSocialAction(
      context,
      title: l10n.social_deleteConversation,
      message: l10n.social_deleteConversationBody(name),
      confirmLabel: l10n.social_delete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runSocialAction(
      context,
      () => ref.read(chatRepositoryProvider).clear(widget.conversationId),
    );
    if (!done || !mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (router != null) {
      router.go(SocialPaths.inbox);
    }
  }

  Future<void> _messageActions(ChatMessage m, Conversation? conv) async {
    final l10n = SocialL10n.of(context);
    final mine = m.senderId == ref.read(currentUserIdProvider);
    final action = await showUiSheet<String>(
      context: context,
      builder: (sheet) => Column(
        key: const ValueKey('message-actions'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.kind == MessageKind.text && (m.body ?? '').isNotEmpty)
            UiMenuItem(
              key: const ValueKey('message-copy'),
              glyph: 'copy',
              label: l10n.social_copy,
              onPressed: () => Navigator.of(sheet).pop('copy'),
            ),
          UiMenuItem(
            key: const ValueKey('message-delete'),
            glyph: 'trash',
            label: l10n.social_deleteForMe,
            onPressed: () => Navigator.of(sheet).pop('delete'),
          ),
          if (!mine)
            UiMenuItem(
              key: const ValueKey('message-report'),
              glyph: 'flag',
              label: l10n.social_report,
              onPressed: () => Navigator.of(sheet).pop('report'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await ref.read(socialClipboardProvider)(m.body ?? '');
        if (mounted) showSocialSnack(context, l10n.social_copied);
      case 'delete':
        final confirmed = await confirmSocialAction(
          context,
          title: l10n.social_deleteMessageTitle,
          message: l10n.social_deleteMessageBody,
          confirmLabel: l10n.social_deleteForMe,
          destructive: true,
        );
        if (!confirmed || !mounted) return;
        setState(() => _hidden.add(m.id));
        final ok = await runSocialAction(
          context,
          () => ref.read(chatRepositoryProvider).hideMessage(m.id),
        );
        if (!ok && mounted) setState(() => _hidden.remove(m.id));
      case 'report':
        await showReportSheet(
          context,
          userId: m.senderId,
          name: conv == null ? null : displayNameOf(conv.other),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = SocialL10n.of(context);
    final localOnly = ref.watch(appConfigProvider).localOnly;
    if (localOnly) {
      return SocialScaffold(
        key: const ValueKey('chat-screen'),
        title: l10n.social_message,
        body: const SizedBox.shrink(),
      );
    }

    Conversation? conv;
    for (final c
        in ref.watch(conversationsProvider).value ?? const <Conversation>[]) {
      if (c.id == widget.conversationId) conv = c;
    }
    final messagesAsync = ref.watch(
      chatMessagesProvider(widget.conversationId),
    );
    final myId = ref.watch(currentUserIdProvider);
    // Blocking the other person hides their messages and closes the
    // composer at once, before the server's next sync (C-B3).
    final blockedIds =
        ref.watch(blockedUserIdsProvider).value ?? const <String>{};
    final blocked = conv != null && blockedIds.contains(conv.other.userId);

    // New incoming messages while the chat is open are read at once.
    ref.listen(chatMessagesProvider(widget.conversationId), (prev, next) {
      final before = prev?.value?.length ?? 0;
      final now = next.value;
      if (now != null && now.length > before && now.last.senderId != myId) {
        _markRead();
      }
    });

    final error = messagesAsync.hasError ? messagesAsync.error : null;
    final gone =
        error != null &&
        (socialErrorCode(error) == OurneyErrorCode.notFound ||
            socialErrorCode(error) == OurneyErrorCode.forbidden);
    final Widget bodyState;
    // Blocked or cleared while open: drop the stale thread.
    if (messagesAsync.hasValue && !gone) {
      final messages = [
        for (final m in messagesAsync.value!)
          if (!_hidden.contains(m.id) && !blockedIds.contains(m.senderId)) m,
      ];
      bodyState = messages.isEmpty
          ? KeyedSubtree(
              key: const ValueKey('chat-state-empty'),
              child: UiEmptyState(
                key: const ValueKey('chat-empty'),
                glyph: const OurneyIcon(name: 'chat', flat: true),
                title: l10n.social_chatEmpty,
              ),
            )
          : KeyedSubtree(
              key: const ValueKey('chat-state-thread'),
              child: _thread(context, messages, myId, conv),
            );
    } else if (error != null) {
      bodyState = KeyedSubtree(
        key: const ValueKey('chat-state-error'),
        child: UiEmptyState(
          key: const ValueKey('chat-error'),
          glyph: OurneyIcon(name: gone ? 'chat-off' : 'error', flat: true),
          title: gone
              ? l10n.social_conversationGone
              : socialErrorMessage(context, error),
          actionLabel: gone ? null : AppLocalizations.of(context).common_retry,
          onAction: gone
              ? null
              : () => ref.invalidate(
                  chatMessagesProvider(widget.conversationId),
                ),
        ),
      );
    } else {
      bodyState = const KeyedSubtree(
        key: ValueKey('chat-state-loading'),
        child: SocialLoading(),
      );
    }

    final Widget body = UiFadeThroughSwitcher(
      duration: UiMotion.normal,
      scaleBegin: 1.0,
      alignment: Alignment.topCenter,
      child: bodyState,
    );

    return SocialScaffold(
      key: const ValueKey('chat-screen'),
      title: conv == null ? l10n.social_message : displayNameOf(conv.other),
      body: body,
      bottom: blocked || (conv?.readOnly ?? false)
          ? const _ReadOnlyBanner()
          : _composer(context),
      header: conv == null ? null : _ChatTitle(conversation: conv),
      action: UiIconButton(
        key: const ValueKey('chat-menu'),
        glyph: const OurneyIcon(name: 'more', flat: true),
        label: l10n.social_more,
        onPressed: () => _openMenu(context, conv),
      ),
    );
  }

  Future<void> _openMenu(BuildContext context, Conversation? conv) async {
    final l10n = SocialL10n.of(context);
    final action = await showUiSheet<String>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          UiMenuItem(
            key: const ValueKey('chat-menu-delete'),
            glyph: 'trash',
            label: l10n.social_deleteConversation,
            destructive: true,
            onPressed: () => Navigator.of(sheet).pop('delete'),
          ),
          if (conv != null) ...[
            UiMenuItem(
              key: const ValueKey('chat-menu-report'),
              glyph: 'flag',
              label: l10n.social_report,
              onPressed: () => Navigator.of(sheet).pop('report'),
            ),
            UiMenuItem(
              key: const ValueKey('chat-menu-block'),
              glyph: 'block',
              label: l10n.social_block,
              onPressed: () => Navigator.of(sheet).pop('block'),
            ),
          ],
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'delete':
        await _deleteConversation(conv);
      case 'report':
        if (conv != null) {
          await showReportSheet(
            this.context,
            userId: conv.other.userId,
            name: displayNameOf(conv.other),
          );
        }
      case 'block':
        if (conv != null) {
          await confirmBlock(
            this.context,
            userId: conv.other.userId,
            name: displayNameOf(conv.other),
          );
        }
    }
  }

  Widget _thread(
    BuildContext context,
    List<ChatMessage> messages,
    String? myId,
    Conversation? conv,
  ) {
    final l10n = SocialL10n.of(context);
    final lastMine = messages.lastIndexWhere((m) => m.senderId == myId);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return ListView.builder(
          key: const ValueKey('chat-thread'),
          reverse: true,
          padding: const EdgeInsets.symmetric(vertical: UiSpace.xl),
          itemCount: messages.length,
          itemBuilder: (context, i) {
            final index = messages.length - 1 - i;
            final m = messages[index];
            final mine = m.senderId == myId;
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _Bubble(
                message: m,
                mine: mine,
                maxWidth: width * 0.78,
                status: mine && index == lastMine ? l10n.social_sent : null,
                onLongPress: () => _messageActions(m, conv),
              ),
            );
          },
        );
      },
    );
  }

  Widget _composer(BuildContext context) {
    final l10n = SocialL10n.of(context);
    final ui = context.ui;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        UiIconButton(
          key: const ValueKey('chat-camera'),
          glyph: const OurneyIcon(name: 'camera', flat: true),
          label: l10n.social_camera,
          onPressed: _sending ? null : () => _sendPhoto(camera: true),
        ),
        UiIconButton(
          key: const ValueKey('chat-library'),
          glyph: const OurneyIcon(name: 'gallery', flat: true),
          label: l10n.social_library,
          onPressed: _sending ? null : () => _sendPhoto(camera: false),
        ),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: UiSize.tap),
            decoration: BoxDecoration(
              color: ui.fill,
              borderRadius: BorderRadius.circular(UiRadius.capsule),
              // Rest: 3:1 field outline; focus: the 2dp accent like UiTextField.
              border: Border.all(
                color: _inputFocus.hasFocus ? ui.accent : ui.fieldBorder,
                width: _inputFocus.hasFocus ? UiBorder.standard : UiBorder.thin,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            child: TextField(
              key: const ValueKey('chat-input'),
              controller: _controller,
              focusNode: _inputFocus,
              inputFormatters: [ChatLengthFormatter(kChatMessageMaxLength)],
              minLines: 1,
              maxLines: 4,
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) {
                    // Same unit as the repository and the server (code points).
                    final used = messageLength(_controller.text);
                    const max = kChatMessageMaxLength;
                    if (max - used > 50) return null;
                    return Text(
                      l10n.social_messageCounter(used, max),
                      style: UiText.body(
                        size: 11,
                        height: 1.4,
                        color: used >= max ? ui.danger : ui.inkMuted,
                      ),
                    );
                  },
              textInputAction: TextInputAction.send,
              onChanged: (_) => _editRevision++,
              onSubmitted: (_) => _sendText(),
              cursorColor: ui.ink,
              style: UiText.body(size: 15, height: 1.4, color: ui.ink),
              decoration: InputDecoration(
                hintText: l10n.social_messageHint,
                hintStyle: UiText.body(
                  size: 15,
                  height: 1.4,
                  color: ui.inkMuted,
                ),
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                // 13.5 + 21 + 13.5: a 48dp tap target (U5).
                contentPadding: const EdgeInsets.symmetric(vertical: 13.5),
              ),
            ),
          ),
        ),
        UiFadeThroughSwitcher(
          duration: UiMotion.fast,
          scaleBegin: 0.92,
          instantOnReduceMotion: true,
          alignment: Alignment.center,
          child: _sending
              ? SizedBox(
                  key: const ValueKey('chat-sending-spinner'),
                  width: UiSize.tap,
                  height: UiSize.tap,
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: UiSpinner(
                        strokeWidth: 2,
                        color: ui.ink,
                        semanticsLabel: AppLocalizations.of(
                          context,
                        ).common_loading,
                      ),
                    ),
                  ),
                )
              : UiIconButton(
                  key: const ValueKey('chat-send'),
                  glyph: const OurneyIcon(name: 'send', flat: true),
                  label: l10n.social_send,
                  background: ui.brand,
                  color: ui.onBrand,
                  onPressed: _sendText,
                ),
        ),
      ],
    );
    final replyBanner = _replyTo != null
        ? Padding(
            key: const ValueKey('chat-reply-pending'),
            padding: const EdgeInsets.only(left: UiSpace.md),
            child: Row(
              children: [
                OurneyIcon(
                  name: 'gallery',
                  size: 18,
                  color: ui.inkMuted,
                  flat: true,
                ),
                const SizedBox(width: UiSpace.sm),
                Expanded(
                  child: Text(
                    l10n.social_replyingTo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(
                      size: 13,
                      height: 1.4,
                      color: ui.inkMuted,
                    ),
                  ),
                ),
                UiIconButton(
                  key: const ValueKey('chat-reply-cancel'),
                  glyph: const OurneyIcon(name: 'close', flat: true),
                  label: AppLocalizations.of(context).common_cancel,
                  onPressed: () => setState(() => _replyTo = null),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border(top: BorderSide(color: ui.divider)),
      ),
      // No bottom inset here: UiScaffold wraps the pinned slot in a SafeArea
      // (U1), so adding it again would double the gap and leave a strip.
      padding: const EdgeInsets.fromLTRB(4, UiSpace.sm, UiSpace.sm, UiSpace.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (UiMotion.reduced(context))
            replyBanner
          else
            AnimatedSize(
              duration: UiMotion.fast,
              curve: UiCurves.easeOutStrong,
              alignment: Alignment.bottomCenter,
              child: replyBanner,
            ),
          row,
        ],
      ),
    );
  }
}

class _ChatTitle extends StatelessWidget {
  const _ChatTitle({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final name = displayNameOf(conversation.other);
    return Row(
      children: [
        ExcludeSemantics(
          child: UiAvatar(
            name: name,
            colorIndex: UiAvatar.indexFor(name),
            size: 36,
            ring: false,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  key: const ValueKey('chat-title-name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.h2(size: 17, color: ui.ink),
                ),
              ),
              Text(
                conversation.journeyTitle,
                key: const ValueKey('chat-title-journey'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.body(size: 12, height: 1.4, color: ui.inkMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReadOnlyBanner extends StatelessWidget {
  const _ReadOnlyBanner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('chat-read-only'),
      padding: EdgeInsets.fromLTRB(
        UiSpace.lg,
        UiSpace.sm,
        UiSpace.lg,
        UiSpace.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: UiBanner(
        kind: UiBannerKind.readOnly,
        message: SocialL10n.of(context).social_readOnly,
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.mine,
    required this.maxWidth,
    required this.onLongPress,
    this.status,
  });

  final ChatMessage message;
  final bool mine;
  final double maxWidth;
  final VoidCallback onLongPress;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final l10n = SocialL10n.of(context);
    final ui = context.ui;
    final m = message;
    final fg = mine ? ui.onBrand : ui.ink;
    final muted = mine ? ui.onBrand.withValues(alpha: 0.86) : ui.inkMuted;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(mine ? 16 : 4),
      bottomRight: Radius.circular(mine ? 4 : 16),
    );
    final time = socialTime(context, m.createdAt);
    final body = m.body?.trim();
    final rich = m.kind == MessageKind.photo || m.replyToThumbPath != null;
    final inset = rich
        ? const EdgeInsets.symmetric(horizontal: 4)
        : EdgeInsets.zero;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Semantics(
          onLongPress: onLongPress,
          onLongPressHint: MaterialLocalizations.of(context).showMenuTooltip,
          // Long-press has an alternative for screen-reader and switch users.
          customSemanticsActions: {
            CustomSemanticsAction(
              label: MaterialLocalizations.of(context).showMenuTooltip,
            ): onLongPress,
          },
          child: GestureDetector(
            key: ValueKey('message-${m.id}'),
            excludeFromSemantics: true,
            onLongPress: onLongPress,
            child: Container(
              padding: rich
                  ? const EdgeInsets.all(8)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? ui.brand : ui.surface,
                borderRadius: radius,
                border: ui.stickerBorder(UiBorder.thin),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.replyToThumbPath != null) ...[
                    Row(
                      key: const ValueKey('message-reply-context'),
                      children: [
                        Expanded(
                          child: Text(
                            l10n.social_replyingTo,
                            style: UiText.body(
                              size: 12,
                              weight: FontWeight.w700,
                              height: 1.4,
                              color: muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 56,
                          height: 56,
                          child: _MediaImage(
                            path: m.replyToThumbPath!,
                            radius: 8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                  ],
                  if (m.kind == MessageKind.photo && m.mediaPath != null) ...[
                    Semantics(
                      label: l10n.social_photoSemantics,
                      image: true,
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: _MediaImage(
                          key: const ValueKey('message-photo'),
                          path: m.mediaPath!,
                          radius: 10,
                        ),
                      ),
                    ),
                    if (body != null && body.isNotEmpty)
                      const SizedBox(height: 6),
                  ],
                  if (body != null && body.isNotEmpty)
                    Padding(
                      padding: inset,
                      child: Text(
                        body,
                        style: UiText.body(size: 15, height: 1.4, color: fg),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: inset,
                    child: Text(
                      status == null ? time : '$time · $status',
                      style: UiText.body(size: 11, height: 1.3, color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A chat photo or replied-to thumbnail through the [MediaStore] cache.
class _MediaImage extends ConsumerWidget {
  const _MediaImage({required this.path, required this.radius, super.key});

  final String path;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = context.ui;
    final file = ref.watch(socialMediaFileProvider(path)).value;
    final placeholder = ColoredBox(
      color: ui.fill,
      child: Center(
        child: OurneyIcon(
          name: 'gallery',
          color: ui.inkMuted,
          size: 22,
          flat: true,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: file == null
          ? placeholder
          : Image.file(
              File(file),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}

/// Caps the text at [max] Unicode code points (what the server counts), not
/// UTF-16 units or grapheme clusters.
///
/// - While an IME composition is active (Vietnamese Telex rewrites the
///   composing text in place) nothing is cut: the commit that follows is
///   checked instead, so a half-typed syllable is never destroyed.
/// - A typed character that would overflow is rejected (the old value comes
///   back, so the caret and the rest of the text stay put).
/// - Only a larger insertion (a paste) is truncated to fit.
class ChatLengthFormatter extends TextInputFormatter {
  const ChatLengthFormatter(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (messageLength(newValue.text) <= max) return newValue;
    final composing = newValue.composing;
    if (composing.isValid && !composing.isCollapsed) return newValue;
    final added = messageLength(newValue.text) - messageLength(oldValue.text);
    final oldComposing = oldValue.composing;
    final committed = oldComposing.isValid && !oldComposing.isCollapsed;
    // A composition that just committed over the limit (Telex) is trimmed
    // whatever its net length change was: the syllable is kept, the overflow
    // is not. Otherwise:
    if (!committed) {
      // Deletions are always allowed, even while the text is still over the
      // limit (e.g. a long paste into a draft that was already full).
      if (added <= 0) return newValue;
      // One typed character over the limit is rejected.
      if (added <= 1) return oldValue;
    }
    final cut = String.fromCharCodes(newValue.text.runes.take(max));
    return TextEditingValue(
      text: cut,
      selection: TextSelection.collapsed(offset: cut.length),
    );
  }
}
