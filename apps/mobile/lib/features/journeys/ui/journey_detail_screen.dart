import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderBox;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/overlays/missed_day_overlay.dart';
import '../../../app/providers.dart';
import '../../../data/data_providers.dart' show deadJourneyUploadsProvider;
import '../../../data/group_daily_checkins_provider.dart' show isCoupleGroup;
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../../groups/groups_paths.dart';
import '../../groups/ui/invite_sheet.dart';
import '../../profile/settings_providers.dart' show hideWeightOnShareProvider;
import '../../profile/share_privacy_sync.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../share_card/domain/share_card_content.dart' show isWeightMetric;
import '../data/first_week_recap.dart';
import '../data/journeys_providers.dart';
import '../data/long_timeline_state.dart';
import '../domain/journey_progress.dart';
import '../domain/journey_time.dart';
import '../domain/timeline_window.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'couple_rename_sheet.dart';
import 'day_ticker.dart';
import 'dead_uploads_banner.dart';
import 'first_week_recap.dart';
import 'home/journey_home_header.dart';
import 'home/journey_home_intro.dart';
import 'home/journey_home_sections.dart';
import 'journey_actions.dart';
import 'journey_errors.dart';
import 'journey_row.dart';
import 'journey_style.dart';
import 'widgets/journey_timeline.dart';
import 'widgets/photo_days_sliver.dart';
import 'widgets/timeline_archive.dart';

enum _Action {
  firstWeek,
  milestones,
  edit,
  wrapped,
  pin,
  invite,
  renameCouple,
  end,
  archive,
  delete,
}

/// `/journey/:id`, V1.0 `Detail`: back / title / share / more header, the
/// hero (date range, name, day N / M, progress and four stats), the journey
/// calendar and a check-in button. Stats are regularity only, no ranking or
/// metric comparison (FR-D5).
class JourneyDetailScreen extends ConsumerStatefulWidget {
  const JourneyDetailScreen({required this.journeyId, super.key});

  final String journeyId;

  @override
  ConsumerState<JourneyDetailScreen> createState() =>
      _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends ConsumerState<JourneyDetailScreen>
    with WidgetsBindingObserver {
  bool _menuOpen = false;
  bool _weightNumbersShown = false;
  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router;
      router?.routerDelegate.addListener(_onRouteChanged);
    }
  }

  void _onRouteChanged() {
    // Root-navigator overlays can cover this screen while its shell route
    // remains current. Observe the top route so weight stays private on return.
    if (mounted &&
        _weightNumbersShown &&
        _router?.state.uri.path != JourneysPaths.home(journeyId)) {
      setState(() => _weightNumbersShown = false);
    }
  }

  @override
  void didUpdateWidget(covariant JourneyDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.journeyId != widget.journeyId) {
      _weightNumbersShown = false;
    }
  }

  // Long journeys (more than 31 days passed): the choices live in
  // `longTimelineProvider`; the scroll state is per screen.
  final _topKey = GlobalKey();
  final _scroll = ScrollController();

  /// Bumped by every jump: a stale jump never moves the list or announces.
  int _jumpToken = 0;
  final _headerKeys = <int, GlobalKey>{};

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router?.routerDelegate.removeListener(_onRouteChanged);
    _scroll.dispose();
    super.dispose();
  }

  String get journeyId => widget.journeyId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused) &&
        _weightNumbersShown) {
      setState(() => _weightNumbersShown = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final journeyAsync = ref.watch(journeyByIdProvider(journeyId));

    if (journeyAsync.hasError && isNotWired(journeyAsync.error!)) {
      return UiScaffold(
        key: const ValueKey('placeholder-journey'),
        child: UiEmptyState(
          glyph: const OurneyIcon(name: 'journeys', size: 40),
          title: l10n.journeys_title,
        ),
      );
    }
    final journey =
        journeyAsync.value ??
        (journeyAsync.isLoading
            ? ref
                  .watch(journeysListProvider)
                  .value
                  ?.where((j) => j.id == journeyId)
                  .firstOrNull
            : null);
    if (journey == null) {
      return UiScaffold(
        key: const ValueKey('journey-detail-empty'),
        padTop: 0,
        child: Column(
          children: [
            UiBackHeader(onBack: _back, backLabel: l10n.journeys_back),
            if (journeyAsync.isLoading)
              Padding(
                padding: const EdgeInsets.only(top: 120),
                child: Center(
                  child: UiSpinner(semanticsLabel: app.common_loading),
                ),
              )
            else
              UiEmptyState(
                key: ValueKey(
                  journeyAsync.hasError
                      ? 'journey-detail-error'
                      : 'journey-detail-not-found',
                ),
                glyph: OurneyIcon(
                  name: journeyAsync.hasError ? 'error' : 'search',
                  size: 40,
                ),
                title: journeyAsync.hasError
                    ? journeyErrorMessage(context, journeyAsync.error!)
                    : l10n.journeys_errorNotFound,
                actionLabel: journeyAsync.hasError
                    ? app.common_retry
                    : l10n.journeys_title,
                onAction: journeyAsync.hasError
                    ? () => ref.invalidate(journeyByIdProvider(journeyId))
                    : () => context.go(AppRoutes.journeys),
              ),
          ],
        ),
      );
    }

    final membership = ref.watch(myMembershipProvider(journeyId)).value;
    final checkIns = ref.watch(myCheckInsProvider(journeyId));
    final index = ref.watch(journeyTimelineIndexProvider(journeyId));
    final perms = JourneyPermissions(
      journey: journey,
      membership: membership,
      currentUserId: ref.watch(currentUserIdProvider),
    );
    final progress = index?.progress;
    final long = index?.isLong ?? false;
    final skin = uiSkinIdFor(skinOfJourney(journey));
    final couple = isCoupleGroup(journey);
    final offline =
        progress != null &&
        (ref.watch(journeyHomeOfflineProvider).value ?? false);
    var squadUploadPending = false;
    if (skin == 'squad' &&
        journey.kind == JourneyKind.group &&
        perms.currentUserId != null) {
      final failed = ref.watch(deadJourneyUploadsProvider(journey.id));
      final failedIds =
          failed.value?.map((item) => item.checkInId).toSet() ??
          const <String>{};
      squadUploadPending =
          checkIns.value?.any(
            (photo) => !photo.uploaded && !failedIds.contains(photo.id),
          ) ??
          false;
    }

    final recap = ref.watch(firstWeekRecapProvider(journeyId));
    final actions = [
      if (recap != null) _Action.firstWeek,
      if (membership?.isActive ?? false) _Action.milestones,
      if (perms.isOwner && perms.isActive) _Action.edit,
      if (!perms.isActive) _Action.wrapped,
      if (membership?.isActive ?? false) _Action.pin,
      if (perms.isActive &&
          journey.kind == JourneyKind.group &&
          (membership?.isActive ?? false) &&
          !ref.watch(appConfigProvider).localOnly)
        _Action.invite,
      if (perms.canEnd &&
          (journey.coupleSelfName != null ||
              skinOfJourney(journey) == PersonaSkinId.coupleRituals ||
              couple))
        _Action.renameCouple,
      if (perms.canEnd) _Action.end,
      if (perms.canArchive) _Action.archive,
      if (perms.canDelete) _Action.delete,
    ];

    final gutter = UiSpace.gutter(MediaQuery.sizeOf(context).width);

    return UiSkinScope(
      skinId: skin,
      variant: journey.color ?? 0,
      // Read tokens from inside the scope so the skin applies.
      child: Builder(
        builder: (context) {
          final ui = context.ui;
          final pal = JourneyPalette.of(context, styleOfJourney(journey));
          final missedDay = index?.lastMissedDay;
          final showMissedChip =
              perms.isActive &&
              !journey.whenProgress &&
              missedDay != null &&
              skin == 'squad';
          final showBottomOverlay = showMissedChip || perms.canCheckIn;
          final bottomInset = MediaQuery.paddingOf(context).bottom;
          // U15: at large text the chip and the button no longer share a row
          // (the button used to break "Check-in" mid-word).
          final bigText = MediaQuery.textScalerOf(context).scale(10) > 13;
          final stackOverlay = bigText && showMissedChip && perms.canCheckIn;
          final screenWidth = MediaQuery.sizeOf(context).width;
          // Fixed-term journey longer than 31 days, 31 or fewer passed: the
          // elapsed days, two upcoming ones and the finish card, never the
          // whole term.
          final shortWindow =
              !long &&
                  index != null &&
                  (journey.durationDays ?? 0) > longJourneyDays
              ? index.shortWindow
              : null;
          final photoLog = skin == 'quiet' || skin == 'flexer';
          final topChildren = <Widget>[
            UiMenuAnchor(
              open: _menuOpen && actions.isNotEmpty,
              onClose: () => setState(() => _menuOpen = false),
              anchor: _Header(
                journey: journey,
                canMore: actions.isNotEmpty,
                onSearch: () => context.push(JourneysPaths.search(journey.id)),
                onBack: _back,
                onShare: () => _share(context, journey),
                onMore: () => setState(() => _menuOpen = !_menuOpen),
              ),
              menu: UiMenuSurface(
                children: [
                  for (final a in actions)
                    UiMenuItem(
                      key: ValueKey('journey-action-${a.name}'),
                      glyph: switch (a) {
                        _Action.firstWeek => 'lock',
                        _Action.milestones => 'flag',
                        _Action.edit => 'pencil',
                        _Action.wrapped => 'trophy',
                        _Action.pin => 'star',
                        _Action.invite => 'squad',
                        _Action.renameCouple => 'edit',
                        _Action.end => 'flag',
                        _Action.archive => 'inbox',
                        _Action.delete => 'trash',
                      },
                      destructive: a == _Action.delete,
                      label: switch (a) {
                        _Action.firstWeek => l10n.journeys_firstWeek,
                        _Action.milestones => l10n.journeys_namedMilestones,
                        _Action.edit => l10n.journeys_edit_menu,
                        _Action.wrapped => l10n.journeys_wrapped_menu,
                        _Action.pin =>
                          (membership?.pinned ?? false)
                              ? l10n.journeys_unpin
                              : l10n.journeys_pin,
                        _Action.invite => l10n.journeys_inviteAction,
                        _Action.renameCouple => l10n.journeys_renameCouple,
                        _Action.end => l10n.journeys_endJourney,
                        _Action.archive => l10n.journeys_archive,
                        _Action.delete => l10n.journeys_delete,
                      },
                      onPressed: () {
                        setState(() => _menuOpen = false);
                        unawaited(_run(context, journey, a));
                      },
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: ui.border),
            SizedBox(height: bigText ? 12 : 22),
            if (progress != null)
              JourneyHomeIntro(
                skin: skin,
                dateRange: !photoLog
                    ? null
                    : journey.durationDays == null
                    ? l10n.journeys_homeMetaOpen(
                        progress.dayNumber,
                        MaterialLocalizations.of(context)
                            .formatShortDate(displayDate(journey.startDate)),
                      )
                    : l10n.journeys_homeMeta(
                        progress.dayNumber,
                        journey.durationDays!,
                        _dateRange(context, journey, compact: true),
                      ),
                day: progress.dayNumber,
                total: journey.durationDays,
                streak: progress.summary.current,
                showStreak: progress.showStreak,
                today: progress.today,
                offline: offline,
                squadUploadPending: squadUploadPending,
                couple: couple,
                readOnly: !perms.isActive,
                ritual: journey.dna?['ritual'] as String?,
              ),
            if (progress != null) SizedBox(height: bigText ? 10 : UiSpace.lg),
            DeadUploadsBanner(journeyId: journey.id),
            if (!long && recap != null)
              FirstWeekInvitation(journey: journey, memberId: recap.memberId),
            if (!photoLog)
              UiEyebrow(_dateRange(context, journey).toUpperCase()),
            if (!photoLog) const SizedBox(height: 4),
            if (!photoLog)
              Semantics(
                header: true,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: Text(journey.title, style: UiText.h1(color: ui.ink)),
                ),
              ),
            if (!photoLog) SizedBox(height: bigText ? 12 : 22),
            if (progress != null) ...[
              if (skin == 'flexer' && journey.kind == JourneyKind.group) ...[
                JourneyWorkoutMembers(journey: journey),
                const SizedBox(height: UiSpace.md),
              ],
              if (skin != 'quiet' && skin != 'flexer') ...[
                JourneyHomeSkinHeader(
                  journey: journey,
                  skin: skinOfJourney(journey),
                  day: progress.dayNumber,
                  elapsedDays: progress.elapsedDays,
                  streak: progress.summary.current,
                  showStreak: progress.showStreak,
                  stats: index!.wrapped,
                  now: ref.watch(journeysNowProvider),
                  onTrophy: () => context.push(
                    perms.isActive
                        ? AppRoutes.share(journey.id)
                        : JourneysPaths.wrapped(journey.id),
                  ),
                ),
                const SizedBox(height: UiSpace.lg),
              ],
            ],
            if (!photoLog)
              _SectionTab(
                title: l10n.journeys_timelineTitle,
                accent: pal.accent,
              ),
            if (!photoLog) SizedBox(height: bigText ? 12 : UiSpace.xl),
          ];
          final timelineChildren = <Widget>[
            if (checkIns.hasError && progress == null)
              UiEmptyState(
                key: const ValueKey('journey-detail-checkins-error'),
                glyph: const OurneyIcon(name: 'error', size: 30),
                title: app.common_errorGeneric,
                actionLabel: app.common_retry,
                onAction: () => ref.invalidate(myCheckInsProvider(journeyId)),
              )
            else if (progress == null)
              Padding(
                padding: const EdgeInsets.all(UiSpace.xl),
                child: Center(
                  child: UiSpinner(semanticsLabel: app.common_loading),
                ),
              )
            else if (!long)
              JourneyTimeline(
                metricUnit: journey.metricUnit,
                skinId: uiSkinIdFor(skinOfJourney(journey)),
                days: shortWindow?.days ?? progress.timeline(),
                allDays: photoLog ? index!.elapsed : null,
                weightNumbersShown: _weightNumbersShown,
                onWeightNumbersChanged: (v) =>
                    setState(() => _weightNumbersShown = v),
                summary: shortWindow == null ? null : index!.summary,
                window: shortWindow,
                pal: pal,
                selfName: journey.coupleSelfName,
                partnerName: journey.couplePartnerName,
                selfOnRight: journey.dna?['side'] == 'right',
                showOfflineStamps: !ref.watch(appConfigProvider).localOnly,
                onTapDay: (d) =>
                    context.push(JourneysPaths.day(journey.id, d.date)),
              ),
          ];
          final bottomChildren = <Widget>[
            if (photoLog &&
                progress != null &&
                perms.isActive &&
                journey.endDate != null &&
                journey.endDate!.isAfter(progress.today))
              Text(
                l10n.journeys_daysLeft(
                  progress.today.daysUntil(journey.endDate!),
                ),
                style: UiText.muted(color: ui.inkMuted),
              ),
            if (progress != null) ...[
              const SizedBox(height: UiSpace.xl),
              JourneyHomeMilestones(
                day: progress.dayNumber,
                total: journey.durationDays,
                accent: pal.accent,
                onAccent: pal.onAccent,
              ),
            ],
            const SizedBox(height: UiSpace.xl),
            JourneyHomeActions(
              onWrapped: perms.isActive
                  ? null
                  : () => context.push(JourneysPaths.wrapped(journey.id)),
              onShare: () => _share(context, journey),
              onSquad: journey.kind == JourneyKind.group
                  ? () => context.go(GroupsPaths.today(journey.id))
                  : null,
            ),
            const SizedBox(height: UiSpace.lg),
            if (membership != null && perms.isActive)
              _PrivacySection(journey: journey, membership: membership),
          ];
          // The overlay text is clamped to 1.35x (below), so its height
          // is bounded and this reserve keeps it off the content.
          final double padBottom =
              (showBottomOverlay
                  ? (stackOverlay ? 180 : (bigText ? 130 : 96))
                  : UiSpace.xxl) +
              (photoLog ? bottomInset + 16 : 0);
          final home = DayTicker(
            child: ActiveJourneyScope(
              journeyId: journey.id,
              child: long
                  ? _longScaffold(
                      context: context,
                      index: index!,
                      skin: skin,
                      journey: journey,
                      pal: pal,
                      padBottom: padBottom,
                      recapMemberId: recap?.memberId,
                      top: topChildren,
                      bottom: bottomChildren,
                    )
                  : UiScaffold(
                      key: const ValueKey('journey-detail'),
                      background: pal.paper,
                      padTop: 0,
                      padBottom: padBottom,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...topChildren,
                          ...timelineChildren,
                          ...bottomChildren,
                        ],
                      ),
                    ),
            ),
          );
          return Stack(
            children: [
              home,
              if (showBottomOverlay)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 10,
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: UiSpace.maxContent(screenWidth),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.35,
                          child: LayoutBuilder(
                            builder: (context, c) {
                              final checkInButton = perms.canCheckIn
                                  ? UiButton(
                                      key: const ValueKey('journey-checkin'),
                                      label: progress?.checkedInToday ?? false
                                          ? l10n.journeys_addMore
                                          : l10n.journeys_checkInNow,
                                      glyph: OurneyIcon(
                                        name: 'camera',
                                        size: 20,
                                        flat: true,
                                        color: ui.onBrand,
                                      ),
                                      expand: false,
                                      onPressed: () =>
                                          checkInNow(context, ref, journey.id),
                                    )
                                  : null;
                              final chipMaxWidth = checkInButton != null
                                  ? (c.maxWidth - UiSpace.md) * 0.45
                                  : c.maxWidth;
                              if (stackOverlay) {
                                return Column(
                                  key: const ValueKey(
                                    'journey-overlay-stacked',
                                  ),
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: MissedDayOverlay(
                                        skinId: skin,
                                        day: missedDay,
                                      ),
                                    ),
                                    const SizedBox(height: UiSpace.sm),
                                    checkInButton!,
                                  ],
                                );
                              }
                              return ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: UiSize.button + UiShadow.tiny,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    if (showMissedChip)
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: chipMaxWidth,
                                        ),
                                        child: MissedDayOverlay(
                                          skinId: skin,
                                          day: missedDay,
                                        ),
                                      ),
                                    if (showMissedChip && checkInButton != null)
                                      const SizedBox(width: UiSpace.md),
                                    if (checkInButton != null)
                                      Expanded(
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: checkInButton,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The page of a long journey: header, pinned mode bar, then the
  /// Recent window, month archive or photo days, then the footer.
  Widget _longScaffold({
    required BuildContext context,
    required TimelineIndex index,
    required String skin,
    required Journey journey,
    required JourneyPalette pal,
    required double padBottom,
    required String? recapMemberId,
    required List<Widget> top,
    required List<Widget> bottom,
  }) {
    final l10n = JourneysL10n.of(context);
    final st = ref.watch(longTimelineProvider(journey.id));
    final notifier = ref.read(longTimelineProvider(journey.id).notifier);
    final byMonth = st.mode == LongTimelineMode.month;
    final current = index.months.isEmpty ? null : index.months.last.id;
    final open = st.open ?? {?current};
    final window = skin == 'minimal' && index.progress.couple.memberIds.isEmpty
        ? index.recentMinimal
        : index.recent;
    void openDay(TimelineDay d) =>
        context.push(JourneysPaths.day(journey.id, d.date));
    final modeSwitch = _modeSwitch(l10n, st.mode, notifier);
    return UiScaffold.slivers(
      key: const ValueKey('journey-detail'),
      controller: _scroll,
      background: pal.paper,
      padTop: 0,
      padBottom: padBottom,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            key: _topKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: top,
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _ModeBarDelegate(
            extent: _barExtent(context, modeSwitch, byMonth: byMonth),
            background: pal.paper,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                modeSwitch,
                if (byMonth) ...[
                  const SizedBox(height: 4),
                  UiJumpChips(chips: _chips(context, index, st)),
                ],
              ],
            ),
          ),
        ),
        if (recapMemberId != null)
          SliverToBoxAdapter(
            child: FirstWeekInvitation(
              journey: journey,
              memberId: recapMemberId,
            ),
          ),
        if (byMonth)
          ...buildArchiveSlivers(
            context: context,
            index: index,
            open: open,
            headerKeys: _headerKeys,
            paper: pal.paper,
            accent: pal.accent,
            onToggle: (id) => notifier.toggleMonth(id, current: current),
            onTapDay: openDay,
          )
        else if (st.mode == LongTimelineMode.photoDays)
          PhotoDaysSliver(
            days: index.photoDays,
            onTapDay: (day) => context.push(
              JourneysPaths.day(journey.id, day.date, photoId: day.cover.id),
            ),
          )
        else
          SliverToBoxAdapter(
            child: JourneyTimeline(
              metricUnit: journey.metricUnit,
              skinId: skin,
              days: window.days,
              allDays: skin == 'quiet' || skin == 'flexer'
                  ? index.elapsed
                  : null,
              weightNumbersShown: _weightNumbersShown,
              onWeightNumbersChanged: (v) =>
                  setState(() => _weightNumbersShown = v),
              summary: index.summary,
              window: window,
              rangeShort: st.range30,
              onRangeChanged: (v) => notifier.setRange30(value: v),
              pal: pal,
              selfName: journey.coupleSelfName,
              partnerName: journey.couplePartnerName,
              selfOnRight: journey.dna?['side'] == 'right',
              showOfflineStamps: !ref.watch(appConfigProvider).localOnly,
              onTapDay: openDay,
              onOpenEarlier: () =>
                  _jumpTo(context, index, window.earlierMonthId),
            ),
          ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: bottom,
          ),
        ),
      ],
    );
  }

  UiSegmented<LongTimelineMode> _modeSwitch(
    JourneysL10n l10n,
    LongTimelineMode mode,
    LongTimelineNotifier notifier,
  ) => UiSegmented<LongTimelineMode>(
    value: mode,
    onChanged: (m) {
      _jumpToken++;
      notifier.setMode(m);
      if (m != LongTimelineMode.month || mode == LongTimelineMode.photoDays) {
        _toTimelineTop();
      }
    },
    segments: [
      UiSegment(
        key: const ValueKey('timeline-mode-recent'),
        value: LongTimelineMode.recent,
        label: l10n.journeys_timelineRecent,
      ),
      UiSegment(
        key: const ValueKey('timeline-mode-month'),
        value: LongTimelineMode.month,
        label: l10n.journeys_timelineByMonth,
      ),
      UiSegment(
        key: const ValueKey('timeline-mode-photo-days'),
        value: LongTimelineMode.photoDays,
        label: l10n.journeys_timelinePhotoDays,
      ),
    ],
  );

  /// Pinned mode bar: 8dp air, the mode switch (48dp or taller when scaled
  /// labels wrap), and in By month a 52dp chip row.
  static double _barExtent(
    BuildContext context,
    UiSegmented<LongTimelineMode> modeSwitch, {
    required bool byMonth,
  }) {
    final screenW = MediaQuery.sizeOf(context).width;
    final safeW = screenW - MediaQuery.paddingOf(context).horizontal;
    final maxCol = UiSpace.maxContent(screenW);
    final colW = safeW < maxCol ? safeW : maxCol;
    final contentW = colW - UiSpace.gutter(screenW) * 2;
    return 8 +
        modeSwitch.preferredHeight(context, contentW) +
        (byMonth ? 4 + UiJumpChips.height : 0);
  }

  /// Month chips (newest first); years first when the journey spans more
  /// than 12 months, a tap on a year filters that year's months.
  List<UiJumpChip> _chips(
    BuildContext context,
    TimelineIndex index,
    LongTimelineState st,
  ) {
    final l10n = JourneysL10n.of(context);
    final months = index.months.reversed.toList();
    UiJumpChip monthChip(MonthBucket m) => UiJumpChip(
      key: ValueKey('jump-month-${m.id}'),
      label: monthShort(context, m),
      semanticHint: l10n.journeys_jumpToMonth(monthPlain(context, m)),
      onPressed: () => _jumpTo(context, index, m.id),
    );
    if (months.length <= 12) return [for (final m in months) monthChip(m)];
    final notifier = ref.read(longTimelineProvider(journeyId).notifier);
    final year = st.chipYear;
    if (year == null) {
      final years = <int>{for (final m in months) m.year};
      return [
        for (final y in years)
          UiJumpChip(
            key: ValueKey('jump-year-$y'),
            label: '$y',
            semanticHint: l10n.journeys_jumpToYear(y),
            onPressed: () {
              notifier.setChipYear(y);
              _jumpTo(context, index, months.firstWhere((m) => m.year == y).id);
            },
          ),
      ];
    }
    return [
      UiJumpChip(
        key: ValueKey('jump-year-$year'),
        label: '$year',
        selected: true,
        semanticHint: l10n.journeys_clearYear(year),
        onPressed: () => notifier.setChipYear(null),
      ),
      for (final m in months)
        if (m.year == year) monthChip(m),
    ];
  }

  /// Start the selected view just under the mode switch.
  void _toTimelineTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _topKey.currentContext?.findRenderObject();
      if (!mounted || box is! RenderBox || !_scroll.hasClients) return;
      final pos = _scroll.position;
      _scroll.jumpTo(box.size.height.clamp(0, pos.maxScrollExtent));
    });
  }

  /// Shows By month, scrolls month [id] under the pinned bar (a jump, not an
  /// animation, with reduce motion) and announces it.
  void _jumpTo(BuildContext context, TimelineIndex index, int? id) {
    if (id == null) return;
    final month = index.monthById(id);
    if (month == null) return;
    final notifier = ref.read(longTimelineProvider(journeyId).notifier);
    if (ref.read(longTimelineProvider(journeyId)).mode !=
        LongTimelineMode.month) {
      notifier.setMode(LongTimelineMode.month);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_scrollToMonth(index, month));
      });
    } else {
      unawaited(_scrollToMonth(index, month));
    }
  }

  Future<void> _scrollToMonth(TimelineIndex index, MonthBucket month) async {
    final token = ++_jumpToken;
    final ro = _headerKeys[month.id]?.currentContext?.findRenderObject();
    if (ro == null || !_scroll.hasClients) return;
    final viewport = RenderAbstractViewport.of(ro);
    // Read the position when used: it can change across the awaits below.
    double clamp(double v) {
      final pos = _scroll.position;
      return v.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    }

    // The reveal offset already clears the pinned bar; the settle step
    // below is only a safety net.
    final target = clamp(viewport.getOffsetToReveal(ro, 0).offset);
    final text = JourneysL10n.of(context)
        .journeys_jumpAnnounce(monthPlain(context, month));
    final view = View.of(context);
    final dir = Directionality.of(context);
    if (UiMotion.reduced(context)) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: UiMotion.page,
        curve: UiCurves.easeOutStrong,
      );
    }
    if (!mounted || token != _jumpToken || !_scroll.hasClients) return;
    // Settle exactly: the header's top must meet the bottom of the pinned
    // bar, whatever the sliver estimates were.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || token != _jumpToken) return;
    final box = _headerKeys[month.id]?.currentContext?.findRenderObject();
    if (box is RenderBox &&
        box.attached &&
        viewport is RenderBox &&
        _scroll.hasClients) {
      final top = box.localToGlobal(Offset.zero).dy;
      final modeSwitch = _modeSwitch(
        JourneysL10n.of(context),
        LongTimelineMode.month,
        ref.read(longTimelineProvider(journeyId).notifier),
      );
      final bar =
          (viewport as RenderBox).localToGlobal(Offset.zero).dy +
          _barExtent(context, modeSwitch, byMonth: true);
      final delta = top - bar;
      if (delta.abs() > 1) _scroll.jumpTo(clamp(_scroll.offset + delta));
    }
    if (!ro.attached) return;
    unawaited(SemanticsService.sendAnnouncement(view, text, dir));
    ro.sendSemanticsEvent(const FocusSemanticEvent());
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.journeys);
    }
  }

  /// Local-only builds go straight to the share card; with a server the
  /// sheet offers the card or sharing the journey with friends.
  Future<void> _share(BuildContext context, Journey journey) async {
    if (ref.read(appConfigProvider).localOnly) {
      await context.push(AppRoutes.share(journey.id));
      return;
    }
    final l10n = JourneysL10n.of(context);
    final choice = await showUiSheet<bool>(
      context: context,
      builder: (context) => Column(
        key: const ValueKey('journey-share-sheet'),
        children: [
          _ShareOption(
            key: const ValueKey('journey-share-card'),
            icon: 'image',
            title: l10n.journeys_shareMakeCard,
            hint: l10n.journeys_shareMakeCardHint,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          _ShareOption(
            key: const ValueKey('journey-share-friends'),
            icon: 'share',
            title: l10n.journeys_shareJourney,
            hint: l10n.journeys_shareJourneyHint,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice) {
      unawaited(context.push(AppRoutes.share(journey.id)));
    } else {
      unawaited(context.push(AppRoutes.shareJourney(journey.id)));
    }
  }

  /// "MON 28 SEP - TUE 27 OCT", or "Since MON 28 SEP" when open-ended.
  static String _dateRange(
    BuildContext context,
    Journey journey, {
    bool compact = false,
  }) {
    final l10n = JourneysL10n.of(context);
    final locale = Localizations.localeOf(context).toString();
    final f = compact ? DateFormat.Md(locale) : DateFormat('EEE d MMM', locale);
    final start = f.format(displayDate(journey.startDate));
    final end = journey.endDate;
    return end == null
        ? l10n.journeys_sinceDate(start)
        : l10n.journeys_dateRange(start, f.format(displayDate(end)));
  }

  Future<void> _run(
    BuildContext context,
    Journey journey,
    _Action action,
  ) async {
    final l10n = JourneysL10n.of(context);
    final repo = ref.read(journeyRepositoryProvider);
    final router = GoRouter.of(context);
    // Ended, archived and deleted journeys lose their reminders (FR-G1).
    final reminders = ref.read(reminderSchedulerProvider);
    switch (action) {
      case _Action.firstWeek:
        final recap = ref.read(firstWeekRecapProvider(journey.id));
        if (recap != null) {
          await showFirstWeekRecap(context, journey, recap.memberId);
        }
      case _Action.milestones:
        unawaited(router.push(JourneysPaths.milestones(journey.id)));
      case _Action.edit:
        unawaited(router.push(JourneysPaths.edit(journey.id)));
      case _Action.wrapped:
        unawaited(router.push(JourneysPaths.wrapped(journey.id)));
      case _Action.pin:
        final pinned =
            ref.read(myMembershipProvider(journey.id)).value?.pinned ?? false;
        await _guard(
          context,
          () => repo.updateMyMembership(journey.id, pinned: !pinned),
        );
      case _Action.invite:
        await showGroupInviteSheet(context, journey.id);
      case _Action.renameCouple:
        await showCoupleRenameSheet(context, journey);
      case _Action.end:
        final ok = await confirmJourneyAction(
          context,
          title: l10n.journeys_endConfirmTitle,
          message: l10n.journeys_endConfirmMessage,
          confirmLabel: l10n.journeys_endJourney,
        );
        if (!ok || !context.mounted) return;
        if (await _guard(context, () => repo.end(journey.id))) {
          unawaited(reminders.reschedule());
          // Ending a journey opens its finish story (Figma wrapped).
          if (context.mounted) router.go(JourneysPaths.wrapped(journey.id));
        }
      case _Action.archive:
        final ok = await confirmJourneyAction(
          context,
          title: l10n.journeys_archiveConfirmTitle,
          message: l10n.journeys_archiveConfirmMessage,
          confirmLabel: l10n.journeys_archive,
        );
        if (!ok || !context.mounted) return;
        if (await _guard(context, () => repo.archive(journey.id))) {
          unawaited(reminders.reschedule());
          // The root messenger keeps the toast over the route change.
          if (context.mounted) {
            showJourneySnack(
              context,
              l10n.journeys_archived,
              actionLabel: l10n.journeys_archiveUndo,
              onAction: () => unawaited(
                repo.unarchive(journey.id).then((_) => reminders.reschedule()),
              ),
            );
          }
          router.go(AppRoutes.journeys);
        }
      case _Action.delete:
        final ok = await confirmJourneyAction(
          context,
          title: l10n.journeys_deleteConfirmTitle,
          message: l10n.journeys_deleteConfirmMessage,
          confirmLabel: l10n.journeys_delete,
          destructive: true,
        );
        if (!ok || !context.mounted) return;
        if (await _guard(context, () => repo.delete(journey.id))) {
          unawaited(reminders.reschedule());
          router.go(AppRoutes.journeys);
        }
    }
  }

  /// Runs [op]; on failure shows the mapped message. True on success.
  Future<bool> _guard(BuildContext context, Future<void> Function() op) async {
    try {
      await op();
      return true;
    } on Object catch (e) {
      if (context.mounted) {
        showJourneySnack(context, journeyErrorMessage(context, e));
      }
      return false;
    }
  }
}

/// `.detail-nav`: back, centered name + privacy, share, more.
class _Header extends StatelessWidget {
  const _Header({
    required this.journey,
    required this.canMore,
    required this.onSearch,
    required this.onBack,
    required this.onShare,
    required this.onMore,
  });

  final Journey journey;
  final bool canMore;
  final VoidCallback onSearch;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final ui = context.ui;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          UiIconButton(
            glyph: const OurneyIcon(name: 'back', size: 21, flat: true),
            label: l10n.journeys_back,
            onPressed: onBack,
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  journey.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: UiText.body(
                    size: 14,
                    weight: FontWeight.w700,
                    height: 1.4,
                    color: ui.ink,
                  ),
                ),
                JourneyPrivacy(journey: journey),
              ],
            ),
          ),
          UiIconButton(
            glyph: const OurneyIcon(name: 'search', size: 21, flat: true),
            label: l10n.journeys_captionSearch,
            onPressed: onSearch,
          ),
          UiIconButton(
            key: const ValueKey('journey-share'),
            glyph: const OurneyIcon(name: 'share', size: 21, flat: true),
            label: l10n.journeys_share,
            onPressed: onShare,
          ),
          if (canMore)
            UiIconButton(
              key: const ValueKey('journey-more'),
              glyph: const OurneyIcon(name: 'more', size: 21, flat: true),
              label: l10n.journeys_moreActions,
              onPressed: onMore,
            )
          else
            const SizedBox(width: UiSpace.sm),
        ],
      ),
    );
  }
}

class _ShareOption extends StatelessWidget {
  const _ShareOption({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onPressed,
    super.key,
  });

  final String icon;
  final String title;
  final String hint;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiRow(
      title: title,
      minHeight: 70,
      leading: OurneyIcon(name: icon, size: 22, flat: true, color: ui.ink),
      subtitle: Text(
        hint,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: UiText.body(size: 11, color: ui.inkMuted),
      ),
      onPressed: onPressed,
    );
  }
}

/// `.detail-tabs` (one tab): the section title between two hairlines with
/// the accent underline.
class _SectionTab extends StatelessWidget {
  const _SectionTab({required this.title, required this.accent});

  final String title;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: 54,
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: ui.border)),
      ),
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: accent, width: 3)),
          ),
          child: Text(
            title,
            style: UiText.body(
              size: 14,
              weight: FontWeight.w600,
              height: 1.3,
              color: ui.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// FR-B7 personal settings: hide my metric, blur my photos on outside
/// shares (`updateMyMembership`).
class _PrivacySection extends ConsumerWidget {
  const _PrivacySection({required this.journey, required this.membership});

  final Journey journey;
  final Membership membership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = JourneysL10n.of(context);
    final repo = ref.read(journeyRepositoryProvider);
    final hideWeight =
        ref.watch(hideWeightOnShareProvider) && isWeightMetric(journey);

    Future<void> update({
      bool? hideMetric,
      bool? blurMedia,
      bool? hideExtras,
    }) async {
      // An explicit choice here wins over any waiting heal of that flag.
      forgetSharePrivacyHeal(
        ref,
        journey.id,
        hide: hideMetric != null,
        blur: blurMedia != null,
      );
      try {
        await repo.updateMyMembership(
          journey.id,
          hideMetric: hideMetric,
          blurMedia: blurMedia,
          hideExtras: hideExtras,
        );
      } on Object catch (e) {
        if (context.mounted) {
          showJourneySnack(context, journeyErrorMessage(context, e));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: UiSpace.xl),
        UiListHeading(title: l10n.journeys_privacyTitle),
        const SizedBox(height: UiSpace.xs),
        if (journey.metricName != null)
          UiSwitchRow(
            key: const ValueKey('journey-pref-hide-metric'),
            label: l10n.journeys_hideMetric,
            value: hideWeight || membership.hideMetric,
            onChanged: hideWeight ? null : (v) => update(hideMetric: v),
          ),
        if (journey.kind != JourneyKind.solo)
          UiSwitchRow(
            key: const ValueKey('journey-pref-hide-extras'),
            label: l10n.journeys_hideExtras,
            value: membership.hideExtras,
            onChanged: (v) => update(hideExtras: v),
          ),
        UiSwitchRow(
          key: const ValueKey('journey-pref-blur'),
          label: l10n.journeys_blurOnShare,
          value: membership.blurMedia,
          divider: false,
          onChanged: (v) => update(blurMedia: v),
        ),
      ],
    );
  }
}

/// Fixed-height pinned bar of the long timeline (mode switch + chips).
class _ModeBarDelegate extends SliverPersistentHeaderDelegate {
  const _ModeBarDelegate({
    required this.extent,
    required this.background,
    required this.child,
  });

  final double extent;
  final Color background;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    color: background,
    child: Padding(padding: const EdgeInsets.only(top: 8), child: child),
  );

  @override
  bool shouldRebuild(_ModeBarDelegate old) => true;
}
