import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../data/group_daily_checkins_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../personas/persona_contract.dart' show personaSkinOf;
import '../../../ui/ui.dart';
import '../../camera/capture_services.dart' show appSettingsOpenerProvider;
import '../../journeys/domain/journey_progress.dart';
import '../../journeys/domain/journey_title.dart';
import '../../profile/settings_providers.dart';
import '../../sharing/data/sharing_providers.dart';
import '../data/share_card_exporter.dart';
import '../data/share_card_providers.dart';
import '../domain/share_card_content.dart';
import '../l10n/generated/share_card_localizations.dart';
import 'public_link_section.dart';
import 'share_card.dart';
import 'share_skin_chrome.dart';

/// `/share/:journeyId`: card preview (story / feed), photo and number
/// options, share sheet (FR-E1/E2) and the solo public link (FR-E3).
class ShareCardScreen extends ConsumerStatefulWidget {
  const ShareCardScreen({
    required this.journeyId,
    this.initialFormat,
    this.initialBlur,
    this.initialHideBrand,
    this.initialHideMetric,
    this.weightNumbersOptIn = false,
    super.key,
  });

  final String journeyId;

  /// Choices handed over from the Wrapped summary (U4).
  final ShareCardFormat? initialFormat;
  final bool? initialBlur;
  final bool? initialHideBrand;

  /// `true` hides the kg / metric on the card.
  final bool? initialHideMetric;

  /// The user's card-only opt-in from Wrapped's privacy toggle.
  final bool weightNumbersOptIn;

  @override
  ConsumerState<ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends ConsumerState<ShareCardScreen> {
  late ShareCardFormat _format = widget.initialFormat ?? ShareCardFormat.story;
  ShareCardNumber _number = ShareCardNumber.streak;
  String? _photoCheckInId;
  bool _useIllustration = false;
  final _pickerKey = GlobalKey();
  Object? _exportSelection;
  ModalRoute<void>? _openSheet;
  late bool? _blurOverride = widget.initialBlur;
  late bool? _hideBrand = widget.initialHideBrand;
  bool _busy = false;

  final _boundaryKeys = {
    for (final f in ShareCardFormat.values)
      f: GlobalKey(debugLabel: 'share-card-boundary-${f.name}'),
  };
  final _shareButtonKey = GlobalKey(debugLabel: 'share-card-share');

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.journeys);
    }
  }

  bool _privacyUnknown(AsyncValue<Membership?> membership, Journey journey) =>
      membership.isLoading ||
      membership.hasError ||
      (membership.value == null &&
          (journey.kind != JourneyKind.solo ||
              ref.read(appConfigProvider).hasBackend));

  @override
  Widget build(BuildContext context) {
    final l10n = ShareCardL10n.of(context);
    final app = AppLocalizations.of(context);
    final id = widget.journeyId;
    final journeyAsync = ref.watch(shareJourneyProvider(id));
    final backLabel = MaterialLocalizations.of(context).backButtonTooltip;

    if (journeyAsync.hasError && shareNotWired(journeyAsync.error!)) {
      _setExportSelection(null);
      return UiScaffold(
        key: const ValueKey('placeholder-share_card'),
        scroll: false,
        child: UiFillScroll(
          child: UiEmptyState(
            glyph: const OurneyIcon(name: 'warning', size: 30),
            title: l10n.share_card_title,
            body: app.placeholder_comingSoon,
          ),
        ),
      );
    }
    final journey = journeyAsync.value;
    if (journey == null || journeyAsync.hasError) {
      _setExportSelection(null);
      return UiScaffold(
        key: const ValueKey('share-card-empty'),
        scroll: false,
        padTop: 0,
        child: Column(
          children: [
            UiBackHeader(
              onBack: _back,
              backLabel: backLabel,
              title: l10n.share_card_title,
            ),
            Expanded(
              child: UiFillScroll(
                child: journeyAsync.isLoading
                    ? Center(
                        child: UiSpinner(semanticsLabel: app.common_loading),
                      )
                    : UiEmptyState(
                        glyph: OurneyIcon(
                          name: journeyAsync.hasError ? 'warning' : 'search',
                          size: 30,
                        ),
                        title: journeyAsync.hasError
                            ? l10n.share_card_journeyLoadError
                            : l10n.share_card_notFound,
                        actionLabel: journeyAsync.hasError
                            ? app.common_retry
                            : app.common_close,
                        onAction: journeyAsync.hasError
                            ? () => ref.invalidate(shareJourneyProvider(id))
                            : _back,
                      ),
              ),
            ),
          ],
        ),
      );
    }

    final membershipAsync = ref.watch(shareMembershipProvider(id));
    final membership = membershipAsync.value;
    final privacyUnknown = _privacyUnknown(membershipAsync, journey);
    final globalBlur = ref.watch(blurPhotosOnShareProvider);
    final hasBackend = ref.watch(appConfigProvider).hasBackend;
    final currentUserId = ref.watch(currentUserIdProvider);
    final skinId = uiSkinIdFor(personaSkinOf(journey));
    final coupleMosaic = skinId == 'couple' && isCoupleGroup(journey);
    // Every check-in counts for the streak / numbers; only the photos
    // offered on the card are filtered.
    final history = ref.watch(shareCheckInsProvider(id));
    if (history.isLoading || history.hasError || !history.hasValue) {
      _setExportSelection(null);
      return UiScaffold(
        key: const ValueKey('share-card-history-state'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiBackHeader(
              onBack: _back,
              backLabel: backLabel,
              title: l10n.share_card_title,
            ),
            const SizedBox(height: UiSpace.lg),
            if (history.hasError && !history.isLoading) ...[
              UiInlineError(message: l10n.share_card_historyError),
              UiButton.ghost(
                key: const ValueKey('share-card-history-retry'),
                label: app.common_retry,
                onPressed: () => ref.invalidate(shareCheckInsProvider(id)),
              ),
            ] else
              Text(app.common_loading, textAlign: TextAlign.center),
          ],
        ),
      );
    }
    final checkIns = history.requireValue;
    // S11: photos hidden from every share never reach the card. Only the
    // server knows the flag (`hidden_in_share`), so local-only has none.
    // Fail closed: with a backend, no photo is offered (and nothing can be
    // exported) until that flag has loaded; on error the user can retry.
    final stateAsync = hasBackend ? ref.watch(shareStateProvider(id)) : null;
    final stateReady =
        stateAsync == null ||
        (!stateAsync.isLoading && !stateAsync.hasError && stateAsync.hasValue);
    final stateFailed = stateAsync?.hasError ?? false;
    final hiddenInShare =
        stateAsync?.value?.hiddenCheckInIds ?? const <String>{};
    final shareable = stateReady
        ? [
            for (final c in checkIns)
              if (!hiddenInShare.contains(c.id)) c,
          ]
        : const <CheckIn>[];
    final progress = JourneyProgress.compute(
      journey: journey,
      membership: membership,
      checkIns: checkIns,
      now: ref.watch(shareCardClockProvider).now(),
    );
    final effectiveDayNumber = progress.isActive
        ? progress.dayNumber
        : (progress.elapsedDays < 1 ? 1 : progress.elapsedDays);
    final callerId = currentUserId ?? (hasBackend ? null : membership?.userId);
    final lastDay = progress.lastDay;
    final memberIds = coupleMosaic
        ? coupleMemberIds(
            journey: journey,
            myUserId: callerId,
            members:
                ref.watch(groupMembersTodaySafeProvider(id)).value ??
                ref.watch(groupCachedMembersSafeProvider(id)).value ??
                const <MemberToday>[],
          )
        : const <String?>[];
    final candidates = photoCandidates(
      coupleMosaic
          ? shareable.where(
              (c) =>
                  c.userId == callerId &&
                  memberIds.contains(callerId) &&
                  c.photoPath.isNotEmpty &&
                  !c.localDate.isBefore(journey.startDate) &&
                  !c.localDate.isAfter(lastDay),
            )
          : shareable.where(
              (c) =>
                  c.photoPath.isNotEmpty ||
                  (c.localPhotoFile?.isNotEmpty ?? false),
            ),
    );
    final couplePhotosByDay = {
      if (coupleMosaic)
        for (final c in candidates) c.localDate: c,
    };
    final couplePhotos = coupleMosaic
        ? [
            for (
              var offset = 0;
              offset < progress.elapsedDays &&
                  offset < _format.coupleTileCount ~/ 2;
              offset++
            )
              for (final memberId in memberIds)
                if (memberId != null && memberId == callerId)
                  _couplePhotoProvider(
                    couplePhotosByDay[lastDay.addDays(-offset)],
                  )
                else
                  null,
          ]
        : null;
    final content = ShareCardContent.from(
      journey: journey,
      membership: membership,
      streak: progress.summary,
      dayNumber: effectiveDayNumber,
      checkIns: checkIns,
      number: journey.whenProgress ? ShareCardNumber.streak : _number,
      forceHideMetric: privacyUnknown || (widget.initialHideMetric ?? false),
      weightNumbersOptIn:
          widget.weightNumbersOptIn &&
          (!hasBackend || membershipAsync.asData?.value != null),
      // Global Settings > privacy switches (FR-B7).
      hideMetricOnShare: ref.watch(hideWeightOnShareProvider),
      blurPhotosOnShare: globalBlur,
      photoCount: coupleMosaic ? candidates.length : null,
    );
    final selected = coupleMosaic || _useIllustration
        ? null
        : candidates.where((c) => c.id == _photoCheckInId).firstOrNull ??
              candidates.firstOrNull;
    final source = selected == null
        ? null
        : (storagePath: selected.photoPath, localFile: selected.localPhotoFile);
    final original = source == null
        ? null
        : ref.watch(shareCardOriginalProvider(source));
    final frame = original?.isLoading == false ? original?.asData?.value : null;
    final waitingForPhoto = selected != null && frame == null;
    final blurLocked =
        privacyUnknown || (globalBlur && membership?.blurMedia != true);
    final blur = blurLocked || (_blurOverride ?? content.blurPhoto);
    final showLink = canHavePublicLink(
      journey: journey,
      membership: membership,
      currentUserId: currentUserId,
      hasBackend: hasBackend,
    );

    final caption = shareCardCaption(l10n, content);
    final previewLabel = l10n.share_card_previewLabel(
      [?caption.kicker, '${content.number}'].join(' '),
      caption.caption,
      '${content.emoji} ${content.title}',
    );
    final hideBrand = _hideBrand ?? shareCardHidesBrandByDefault(skinId);
    final gallery = <ImageProvider>[
      if (!coupleMosaic && selected != null && frame != null)
        for (final c in candidates.where((c) => c.id != selected.id).take(36))
          ?_thumbnail(c),
    ];
    final screenHeight = MediaQuery.sizeOf(context).height;
    final previewHeight = (screenHeight * 0.55).clamp(280.0, 620.0);
    final quiet = skinId == 'quiet';
    // A sheet (or an export already encoding) belongs to the selection and
    // privacy state the user saw. Rebuilding it must not authorize a new card.
    final selection = (
      journey.id,
      _format,
      selected?.id,
      frame,
      _useIllustration,
      blur,
      content.metricHidden,
      skinId,
      stateAsync,
      callerId,
      memberIds.firstOrNull,
      memberIds.lastOrNull,
      checkIns,
    );
    final canExport = !waitingForPhoto && (stateReady || stateFailed);
    _setExportSelection(canExport ? selection : null);
    void share() => _export(journey, selection, save: false);
    void save() => _export(journey, selection, save: true);
    void openSheet() => showShareSheet(
      context: context,
      skinId: skinId,
      title: switch (skinId) {
        'squad' => l10n.share_card_squadSheetTitle,
        'memory' => l10n.share_card_memorySheetTitle,
        'couple' => l10n.share_card_coupleSheetTitle,
        'flexer' => l10n.share_card_flexerSheetTitle,
        _ => l10n.share_card_minimalSheetTitle,
      },
      hideBrand: hideBrand,
      onHideBrand: (v) => setState(() => _hideBrand = v),
      onRoute: (route) => _openSheet = route,
      onAction: share,
      onSave: save,
    );
    final actionLabel = switch (skinId) {
      'quiet' => l10n.share_card_export,
      'squad' => l10n.share_card_squadShare,
      'memory' => l10n.share_card_memoryShare,
      'couple' => l10n.share_card_coupleShare,
      'flexer' => l10n.share_card_export,
      _ => l10n.share_card_minimalExport,
    };

    return UiSkinScope(
      skinId: skinId,
      variant: journey.color ?? 0,
      child: Builder(
        builder: (context) {
          final ui = context.ui;
          final heading = switch (skinId) {
            'quiet' => Text(
              l10n.share_card_quietTitle,
              key: const ValueKey('share-card-heading'),
              style: UiText.heading(
                font: 'Fraunces',
                size: 28,
                weight: 300,
                height: 1.3,
                tracking: -0.025,
                color: ui.ink,
              ),
            ),
            'squad' => Text(
              l10n.share_card_squadTitle,
              key: const ValueKey('share-card-heading'),
              style: UiText.heading(
                font: 'Space Grotesk',
                size: 25,
                weight: 700,
                height: 1.3,
                tracking: -0.03,
                color: ui.ink,
              ),
            ),
            'memory' => Text(
              keepNumberWithUnit(
                titleStatesLength(content.title)
                    ? content.title.toUpperCase()
                    : l10n.share_card_tripPosterTitle(
                        content.totalDays ?? content.dayNumber,
                        content.title.toUpperCase(),
                      ),
              ),
              key: const ValueKey('share-card-heading'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: UiText.heading(
                font: 'Fraunces',
                size: 26,
                weight: 300,
                height: 1.3,
                color: ui.ink,
              ),
            ),
            'couple' => DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: ui.ink.withValues(alpha: 0.28)),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  l10n.share_card_coupleTitle(
                    content.dayNumber.clamp(1, 100000),
                    content.photoCount,
                  ),
                  key: const ValueKey('share-card-heading'),
                  style: UiText.heading(
                    font: 'Playfair Display',
                    size: 18,
                    weight: 600,
                    height: 1.35,
                    tracking: 0.08,
                    color: ui.ink,
                  ),
                ),
              ),
            ),
            _ => null,
          };
          return UiScaffold(
            key: const ValueKey('share-card-screen'),
            padTop: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ShareTopBar(
                  skinId: skinId,
                  title: journey.title,
                  onBack: _back,
                  backLabel: backLabel,
                ),
                const SizedBox(height: UiSpace.md),
                ?heading,
                if (heading != null) const SizedBox(height: UiSpace.md),
                ShareRatioTabs(
                  skinId: skinId,
                  value: _format,
                  onChanged: (f) {
                    if (_format != f) {
                      unawaited(UiHaptics.selection());
                      setState(() => _format = f);
                    }
                  },
                ),
                const SizedBox(height: UiSpace.lg),
                if (waitingForPhoto)
                  _OriginalPhotoStatus(
                    date: selected.localDate,
                    failed: original!.hasError && !original.isLoading,
                    onRetry: () {
                      ref.invalidate(shareCardPhotoFileProvider(source!));
                      ref.invalidate(shareCardOriginalProvider(source));
                    },
                    onSwitch: candidates.length > 1
                        ? () => Scrollable.ensureVisible(
                            _pickerKey.currentContext!,
                            alignment: 0.5,
                          )
                        : null,
                    onIllustration: () =>
                        setState(() => _useIllustration = true),
                  )
                else
                  SizedBox(
                    height: previewHeight,
                    child: Center(
                      child: UiHero(
                        tag: UiHeroTags.sharePreview(journey.id),
                        borderRadiusBegin: BorderRadius.circular(UiRadius.card),
                        borderRadiusEnd: BorderRadius.circular(UiRadius.card),
                        child: TweenAnimationBuilder<double>(
                          key: const ValueKey('share-card-aspect-morph'),
                          tween: Tween<double>(
                            end: _format == ShareCardFormat.story
                                ? 9 / 16
                                : 4 / 5,
                          ),
                          duration: UiMotion.of(context, UiMotion.medium),
                          curve: UiCurves.easeInOutStrong,
                          builder: (context, aspectRatio, child) => AspectRatio(
                            aspectRatio: aspectRatio,
                            child: child,
                          ),
                          child: UiFadeThroughSwitcher(
                            duration: UiMotion.medium,
                            scaleBegin: 0.96,
                            instantOnReduceMotion: true,
                            alignment: Alignment.center,
                            child: KeyedSubtree(
                              key: ValueKey(
                                'share-card-preview-${_format.name}',
                              ),
                              child: Semantics(
                                image: true,
                                label: previewLabel,
                                excludeSemantics: true,
                                child: Center(
                                  child: TweenAnimationBuilder<double>(
                                    key: const ValueKey(
                                      'share-card-blur-tween',
                                    ),
                                    tween: Tween<double>(
                                      end: (quiet || blur) ? 1.0 : 0.0,
                                    ),
                                    duration: UiMotion.of(
                                      context,
                                      const Duration(milliseconds: 180),
                                    ),
                                    curve: UiCurves.easeOutStrong,
                                    builder: (context, blurT, baseChild) {
                                      final targetBlur = quiet || blur;
                                      final overlayAlpha = targetBlur
                                          ? (1.0 - blurT)
                                          : blurT;
                                      if (blurLocked ||
                                          coupleMosaic ||
                                          overlayAlpha <= 0.001) {
                                        return baseChild!;
                                      }
                                      return Stack(
                                        key: const ValueKey(
                                          'share-card-blur-crossfade',
                                        ),
                                        fit: StackFit.passthrough,
                                        alignment: Alignment.center,
                                        children: [
                                          baseChild!,
                                          IgnorePointer(
                                            child: ExcludeSemantics(
                                              child: FadeTransition(
                                                key: const ValueKey(
                                                  'share-card-blur-overlay-fade',
                                                ),
                                                opacity:
                                                    AlwaysStoppedAnimation<
                                                      double
                                                    >(overlayAlpha),
                                                child: FittedBox(
                                                  child: ShareCard(
                                                    content: content,
                                                    format: _format,
                                                    blur: !targetBlur,
                                                    original: frame,
                                                    gallery: gallery,
                                                    skinId: skinId,
                                                    hideBrand: hideBrand,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                    child: FittedBox(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          boxShadow: [
                                            BoxShadow(
                                              color: ui.shadow,
                                              blurRadius: 24,
                                              offset: const Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                        child: RepaintBoundary(
                                          key: _boundaryKeys[_format],
                                          child: ShareCard(
                                            content: content,
                                            format: _format,
                                            // The quiet card always blurs its portrait.
                                            blur: quiet ? true : blur,
                                            original: frame,
                                            gallery: gallery,
                                            couplePhotos: couplePhotos,
                                            skinId: skinId,
                                            hideBrand: hideBrand,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: UiSpace.xl),
                if (quiet) ...[
                  QuietShareControls(
                    note: _quietNote(l10n, blur || quiet, content.metricHidden),
                    hideBrand: hideBrand,
                    onHideBrand: (v) => setState(() => _hideBrand = v),
                  ),
                  const SizedBox(height: UiSpace.md),
                ],
                if (!stateReady) ...[
                  if (stateFailed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: UiSpace.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            l10n.share_card_stateError,
                            key: const ValueKey('share-card-state-error'),
                            style: UiText.body(
                              size: 14,
                              height: 1.45,
                              color: ui.ink,
                            ),
                          ),
                          const SizedBox(height: UiSpace.sm),
                          UiButton.ghost(
                            key: const ValueKey('share-card-state-retry'),
                            label: app.common_retry,
                            onPressed: () =>
                                ref.invalidate(shareStateProvider(id)),
                          ),
                        ],
                      ),
                    ),
                ],
                KeyedSubtree(
                  key: _shareButtonKey,
                  child: ShareActionButton(
                    key: const ValueKey('share-card-share'),
                    skinId: skinId,
                    label: _busy ? l10n.share_card_preparing : actionLabel,
                    glyph: quiet ? null : 'share',
                    loading: _busy,
                    onPressed: _busy || !canExport
                        ? null
                        : quiet
                        ? share
                        : openSheet,
                  ),
                ),
                if (quiet) ...[
                  const SizedBox(height: UiSpace.sm),
                  UiButton.secondary(
                    key: const ValueKey('share-card-save'),
                    label: l10n.share_card_sheetSave,
                    glyph: const OurneyIcon(
                      name: 'download',
                      size: 18,
                      flat: true,
                    ),
                    onPressed: _busy || !canExport ? null : save,
                  ),
                ],
                const SizedBox(height: UiSpace.xl),
                _SectionLabel(l10n.share_card_moreOptions),
                if (!journey.whenProgress &&
                    journey.origin != JourneyOrigin.imported &&
                    skinId != 'memory' &&
                    skinId != 'couple') ...[
                  _SectionLabel(l10n.share_card_numberLabel),
                  KeyedSubtree(
                    key: const ValueKey('share-card-number-mode'),
                    child: UiSegmented<ShareCardNumber>(
                      segments: [
                        UiSegment(
                          value: ShareCardNumber.streak,
                          label: l10n.share_card_numberStreak,
                        ),
                        UiSegment(
                          value: ShareCardNumber.day,
                          label: l10n.share_card_numberDay(effectiveDayNumber),
                        ),
                      ],
                      value: _number,
                      onChanged: (n) {
                        unawaited(UiHaptics.selection());
                        setState(() => _number = n);
                      },
                    ),
                  ),
                  const SizedBox(height: UiSpace.xl),
                ],
                _SectionLabel(l10n.share_card_photoLabel),
                if (coupleMosaic)
                  Text(
                    l10n.share_card_coupleOwnPhotos,
                    style: UiText.muted(color: ui.inkMuted, size: 14),
                  )
                else if (candidates.isEmpty)
                  Text(
                    l10n.share_card_photoNone,
                    key: const ValueKey('share-card-photo-none'),
                    style: UiText.muted(color: ui.inkMuted, size: 14),
                  )
                else
                  _PhotoStrip(
                    key: _pickerKey,
                    candidates: candidates,
                    selectedId: selected?.id,
                    thumbnails: [for (final c in candidates) _thumbnail(c)],
                    onSelect: (c) => setState(() {
                      _useIllustration = false;
                      _photoCheckInId = c.id;
                    }),
                  ),
                if (candidates.isNotEmpty)
                  // The quiet card always blurs its portrait: the switch
                  // shows that and cannot be turned off there.
                  UiSwitchRow(
                    key: const ValueKey('share-card-blur'),
                    label: l10n.share_card_blurPhoto,
                    subtitle: quiet
                        ? l10n.share_card_blurPhotoLocked
                        : content.blurPhoto
                        ? l10n.share_card_blurPhotoHint
                        : null,
                    value: quiet || blur,
                    divider: false,
                    onChanged: quiet || blurLocked
                        ? null
                        : (v) {
                            unawaited(UiHaptics.selection());
                            setState(() => _blurOverride = v);
                          },
                  ),
                if (content.metricHidden && !quiet)
                  Padding(
                    padding: const EdgeInsets.only(top: UiSpace.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OurneyIcon(
                          name: 'lock',
                          flat: true,
                          size: 20,
                          color: ui.ink,
                        ),
                        const SizedBox(width: UiSpace.sm),
                        Expanded(
                          child: Text(
                            l10n.share_card_metricHidden,
                            key: const ValueKey('share-card-metric-hidden'),
                            style: UiText.body(
                              size: 14,
                              height: 1.45,
                              color: ui.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showLink) ...[
                  const SizedBox(height: UiSpace.xl),
                  PublicLinkSection(
                    journey: journey,
                    forceHideMetric:
                        privacyUnknown || (widget.initialHideMetric ?? false),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  String? _quietNote(ShareCardL10n l10n, bool blur, bool metricHidden) =>
      blur && metricHidden
      ? l10n.share_card_noteBoth
      : blur
      ? l10n.share_card_noteBlur
      : metricHidden
      ? l10n.share_card_noteMetric
      : null;

  /// Resolved photo (on-device file or MediaStore cache) as an image, or
  /// null while it is being resolved / when it cannot be.
  ImageProvider? _thumbnail(CheckIn c) {
    final key = (
      storagePath: c.thumbPath,
      // Thumbnails of uploaded check-ins come from the cache; until upload
      // the only file is the local photo.
      localFile: c.uploaded ? null : c.localPhotoFile,
    );
    final path = ref.watch(shareCardPhotoFileProvider(key)).value;
    if (path == null) return null;
    return ResizeImage(FileImage(File(path)), width: 216);
  }

  ImageProvider? _couplePhotoProvider(CheckIn? checkIn) {
    if (checkIn == null) return null;
    final path = ref
        .watch(
          shareCardPhotoFileProvider((
            storagePath: checkIn.photoPath,
            localFile: checkIn.uploaded ? null : checkIn.localPhotoFile,
          )),
        )
        .value;
    if (path == null) return null;
    return ResizeImage(FileImage(File(path)), width: 216);
  }

  void _setExportSelection(Object? selection) {
    if (selection == _exportSelection) return;
    _exportSelection = selection;
    final sheet = _openSheet;
    _openSheet = null;
    if (sheet != null && sheet.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sheet.isCurrent) sheet.navigator?.pop();
      });
    }
  }

  Future<void> _export(
    Journey journey,
    Object selection, {
    required bool save,
  }) async {
    bool current() => mounted && selection == _exportSelection;
    if (!current() || _busy) return;
    final l10n = ShareCardL10n.of(context);
    final format = _format;
    setState(() => _busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return;
      final boundary =
          _boundaryKeys[format]?.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('share card not laid out');
      final file = await ref
          .read(shareCardExporterProvider)
          .export(
            boundary,
            format,
            baseName: shareCardBaseName(journey.id, format),
          );
      if (!current()) return;
      if (save) {
        await ref
            .read(shareCardSaverProvider)
            .saveImage(path: file.path, mimeType: file.mimeType);
        if (mounted) _snack(l10n.share_card_exportSaved);
        return;
      }
      bool shouldHideTitle() =>
          !mounted ||
          _privacyUnknown(
            ref.read(shareMembershipProvider(journey.id)),
            journey,
          ) ||
          shareMetricHidden(
            journey,
            ref.read(shareMembershipProvider(journey.id)).value,
            forceHideMetric: widget.initialHideMetric ?? false,
            hideWeight: ref.read(hideWeightOnShareProvider),
          );

      final token = await publicAddressForCaption(
        journey,
        () => ref.read(appConfigProvider).hasBackend
            ? ref.read(sharingRepositoryProvider)
            : null,
        hideTitle: shouldHideTitle,
      );
      if (!current()) return;
      final link = token != null
          ? publicJourneyLink(token)
          : 'https://ourney.tech';
      final captionTitle = shouldHideTitle() ? shareCardLogo : journey.title;
      await ref
          .read(shareCardSharerProvider)
          .shareImage(
            path: file.path,
            mimeType: file.mimeType,
            text:
                '${l10n.share_card_shareText(journey.emoji, captionTitle)}\n$link',
            origin: _shareOrigin(),
          );
    } on ShareCardSaveException catch (e) {
      if (mounted) {
        if (e.isPermissionDenied) {
          final app = AppLocalizations.of(context);
          final opener = ref.read(appSettingsOpenerProvider);
          showUiToast(
            context,
            app.common_photoSavePermissionDenied,
            actionLabel: opener.supported ? app.common_openSettings : null,
            onAction: opener.supported ? () => unawaited(opener.open()) : null,
          );
        } else {
          _snack(l10n.share_card_shareError);
        }
      }
    } on Object {
      if (mounted) _snack(l10n.share_card_shareError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Rect? _shareOrigin() {
    final box = _shareButtonKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _snack(String message) => showUiToast(context, message);
}

class _OriginalPhotoStatus extends StatelessWidget {
  const _OriginalPhotoStatus({
    required this.date,
    required this.failed,
    required this.onRetry,
    required this.onSwitch,
    required this.onIllustration,
  });

  final LocalDate date;
  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback? onSwitch;
  final VoidCallback onIllustration;

  @override
  Widget build(BuildContext context) {
    final l10n = ShareCardL10n.of(context);
    final day = MaterialLocalizations.of(context)
        .formatMediumDate(DateTime(date.year, date.month, date.day));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            failed
                ? l10n.share_card_originalFailed(day)
                : l10n.share_card_originalLoading(day),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: UiSpace.md),
        if (failed)
          UiButton.secondary(
            key: const ValueKey('share-card-original-retry'),
            label: AppLocalizations.of(context).common_retry,
            onPressed: onRetry,
          ),
        if (onSwitch != null)
          UiButton.ghost(
            key: const ValueKey('share-card-switch-photo'),
            label: l10n.share_card_switchPhoto,
            onPressed: onSwitch,
          ),
        UiButton.ghost(
          key: const ValueKey('share-card-use-illustration'),
          label: l10n.share_card_useIllustration,
          onPressed: onIllustration,
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: UiSpace.sm),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: UiText.body(
          size: 14,
          weight: FontWeight.w700,
          height: 1.4,
          color: context.ui.ink,
        ),
      ),
    ),
  );
}

class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({
    super.key,
    required this.candidates,
    required this.selectedId,
    required this.thumbnails,
    required this.onSelect,
  });

  final List<CheckIn> candidates;
  final String? selectedId;

  /// Same order as [candidates]; null while unresolved.
  final List<ImageProvider?> thumbnails;
  final ValueChanged<CheckIn> onSelect;

  static const double _size = 72;

  @override
  Widget build(BuildContext context) {
    final l10n = ShareCardL10n.of(context);
    final material = MaterialLocalizations.of(context);
    final ui = context.ui;
    return SizedBox(
      height: _size + UiSpace.sm,
      child: ListView.separated(
        key: const ValueKey('share-card-photos'),
        scrollDirection: Axis.horizontal,
        itemCount: candidates.length,
        separatorBuilder: (_, _) => const SizedBox(width: UiSpace.sm),
        itemBuilder: (context, i) {
          final checkIn = candidates[i];
          final selected = checkIn.id == selectedId;
          final d = checkIn.localDate;
          final provider = thumbnails[i];
          return UiPressable(
            key: ValueKey('share-card-photo-${checkIn.id}'),
            onPressed: () => onSelect(checkIn),
            selected: selected,
            semanticLabel: l10n.share_card_photoOfDay(
              material.formatMediumDate(DateTime(d.year, d.month, d.day)),
            ),
            excludeChildSemantics: true,
            borderRadius: BorderRadius.circular(UiRadius.thumb),
            minSize: const Size.square(_size),
            child: Container(
              width: _size,
              height: _size,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: ui.surface,
                borderRadius: BorderRadius.circular(UiRadius.thumb),
                border: Border.all(
                  color: selected ? ui.outline : ui.border,
                  width: selected ? UiBorder.standard : UiBorder.hairline,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (provider == null)
                    OurneyIcon(name: 'image', flat: true, color: ui.inkMuted)
                  else
                    Image(
                      image: provider,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (context, error, stack) => OurneyIcon(
                        name: 'image',
                        flat: true,
                        color: ui.inkMuted,
                      ),
                    ),
                  // Selection is not shown by color alone.
                  if (selected)
                    Align(
                      alignment: Alignment.topRight,
                      child: Container(
                        margin: const EdgeInsets.all(UiSpace.xs),
                        decoration: BoxDecoration(
                          color: ui.ink,
                          shape: BoxShape.circle,
                        ),
                        child: OurneyIcon(
                          name: 'check',
                          flat: true,
                          size: 16,
                          color: ui.bg,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
