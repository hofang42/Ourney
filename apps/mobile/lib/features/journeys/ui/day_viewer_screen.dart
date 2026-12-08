import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../data/group_daily_checkins_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../../checkin/pending_photo_action.dart';
import '../../groups/data/groups_providers.dart';
import '../../groups/ui/reaction_bar.dart';
import '../../safety/data/safety_providers.dart';
import '../data/journeys_providers.dart';
import '../data/named_milestones.dart';
import '../domain/day_neighbors.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'album_cover_action.dart';
import 'day_photo_fullscreen.dart';
import 'day_viewer_parts.dart';
import 'edit_checkin_caption_sheet.dart';
import 'journey_actions.dart';
import 'journey_errors.dart';
import 'journey_photo.dart';
import 'journey_photo_comparison.dart';
import 'journey_style.dart';
import 'photo_pin_screen.dart';

/// A day's photos, metadata and nearest openable check-ins.
/// Couple journeys show each person's visible contribution on its own page.
class DayViewerScreen extends ConsumerStatefulWidget {
  const DayViewerScreen({
    required this.journeyId,
    required this.date,
    this.editCaption = false,
    this.initialPhotoId,
    this.milestoneId,
    super.key,
  });

  final String journeyId;
  final LocalDate? date;
  final bool editCaption;
  final String? initialPhotoId;
  final String? milestoneId;

  static LocalDate? parseDate(String? raw) {
    if (raw == null) return null;
    try {
      return LocalDate.parse(raw);
    } on FormatException {
      return null;
    }
  }

  @override
  ConsumerState<DayViewerScreen> createState() => _DayViewerScreenState();
}

class _DayViewerScreenState extends ConsumerState<DayViewerScreen>
    with SingleTickerProviderStateMixin {
  // Created once the day's photos are known: it opens on the latest one.
  PageController? _pages;
  final _scroll = ScrollController();
  int _page = 0;
  final _photoByDate = <LocalDate, String>{};
  late LocalDate? _date = widget.date;
  bool _openedCaption = false;
  bool _openedInitialPhoto = false;

  /// Interactive vertical drag-to-dismiss state. Updates [_dragOffset] directly
  /// without full-screen [setState] and rebounds via [UiSprings.snappy].
  final ValueNotifier<Offset> _dragOffset = ValueNotifier<Offset>(Offset.zero);
  AnimationController? _reboundCtrl;
  Offset _dragStartLocal = Offset.zero;
  Offset _rawDrag = Offset.zero;
  Offset _reboundFrom = Offset.zero;

  Animation<double>? _routeAnim;
  CurvedAnimation? _chromeFade;

  AnimationController _ensureReboundController() {
    var ctrl = _reboundCtrl;
    if (ctrl != null) return ctrl;
    ctrl = AnimationController.unbounded(vsync: this)
      ..addListener(_onReboundTick);
    _reboundCtrl = ctrl;
    return ctrl;
  }

  void _onReboundTick() {
    final ctrl = _reboundCtrl;
    if (!mounted || ctrl == null) return;
    if (!ctrl.isAnimating) {
      _dragOffset.value = Offset.zero;
      return;
    }
    _dragOffset.value =
        Offset.lerp(_reboundFrom, Offset.zero, ctrl.value) ?? Offset.zero;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeAnim = ModalRoute.of(context)?.animation;
    if (!identical(routeAnim, _routeAnim)) {
      _chromeFade?.dispose();
      _routeAnim = routeAnim;
      _chromeFade = routeAnim == null
          ? null
          : CurvedAnimation(
              parent: routeAnim,
              curve: const Interval(0.45, 1.0, curve: UiCurves.easeOutStrong),
            );
    }
  }

  @override
  void dispose() {
    _reboundCtrl?.removeListener(_onReboundTick);
    _reboundCtrl?.dispose();
    _dragOffset.dispose();
    _chromeFade?.dispose();
    _pages?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.journey(widget.journeyId));
    }
  }

  void _onVerticalDragStart(DragStartDetails details) {
    _reboundCtrl?.stop();
    final current = _dragOffset.value;
    _dragStartLocal =
        details.localPosition - Offset(current.dx / 0.35, current.dy);
    _rawDrag = current;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    final raw = details.localPosition - _dragStartLocal;
    _rawDrag = Offset(raw.dx * 0.35, raw.dy);
    if (!UiMotion.reduced(context)) {
      _dragOffset.value = _rawDrag;
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final reduced = UiMotion.reduced(context);
    final current = reduced ? _rawDrag : _dragOffset.value;
    _rawDrag = Offset.zero;
    final dy = current.dy.abs();
    final vy = details.velocity.pixelsPerSecond.dy;
    final sameDirectionFling =
        (current.dy == 0.0 || (vy * current.dy) > 0.0) && vy.abs() > 750.0;
    if (dy > 110.0 || sameDirectionFling) {
      _dragOffset.value = Offset.zero;
      _close();
      return;
    }
    if (reduced || current == Offset.zero) {
      _dragOffset.value = Offset.zero;
      return;
    }
    _reboundFrom = current;
    final unitVel = dy < 1.0 ? 0.0 : (-vy / current.dy).clamp(-25.0, 25.0);
    final sim = SpringSimulation(UiSprings.snappy, 0.0, 1.0, unitVel);
    final ctrl = _ensureReboundController();
    unawaited(
      ctrl.animateWith(sim).then((_) {
        if (mounted) _dragOffset.value = Offset.zero;
      }),
    );
  }

  void _onVerticalDragCancel() {
    _rawDrag = Offset.zero;
    if (_dragOffset.value == Offset.zero) return;
    _dragOffset.value = Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final journey = ref.watch(journeyByIdProvider(widget.journeyId)).value;
    final child = Consumer(
      builder: (context, ref, _) => _buildDetail(context, ref),
    );
    return journey == null
        ? child
        : UiSkinScope(
            skinId: uiSkinIdFor(skinOfJourney(journey)),
            variant: journey.color ?? 0,
            child: child,
          );
  }

  void _selectNeighbor(CheckIn photo) {
    final date = photo.localDate;
    if (widget.milestoneId != null) _photoByDate[date] = photo.id;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _date = date;
      _replacePages(null);
      _page = 0;
    });
    unawaited(UiHaptics.selection());
  }

  void _replacePages(PageController? next) {
    final old = _pages;
    _pages = next;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  Widget _buildDetail(BuildContext context, WidgetRef ref) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    final reduced = UiMotion.reduced(context);
    final journeyAsync = ref.watch(journeyByIdProvider(widget.journeyId));
    final journey = journeyAsync.value;
    final journeyId = widget.journeyId;
    final target = widget.initialPhotoId;
    final milestoneId = widget.milestoneId;
    final history = target == null && milestoneId == null
        ? null
        : ref.watch(visibleJourneyPhotosProvider(journeyId));
    final visible = history?.asData?.value;
    if (history != null && visible == null) {
      _replacePages(null);
      return _ExactPhotoStatus(
        journeyId: journeyId,
        state: history,
        onBack: _close,
      );
    }
    final membershipState = ref.watch(myMembershipProvider(journeyId));
    final membership = membershipState.value;
    NamedMilestone? milestone;
    if (milestoneId != null) {
      final member = membershipState.asData?.value;
      final scope = member == null
          ? null
          : (memberId: member.userId, journeyId: journeyId);
      final groups = scope == null
          ? null
          : ref.watch(namedMilestonesProvider(scope));
      milestone = groups?.asData?.value
          .where((g) => g.id == milestoneId)
          .firstOrNull;
      if (milestone == null) {
        _replacePages(null);
        return _ExactPhotoStatus(
          journeyId: journeyId,
          state: groups ?? membershipState,
          onBack: _close,
          onRetry: () {
            if (scope == null) {
              ref.invalidate(myMembershipProvider(journeyId));
            } else {
              ref.invalidate(namedMilestonesProvider(scope));
            }
          },
        );
      }
    }
    bool canShow(CheckIn photo) =>
        (history == null || visible?.containsKey(photo.id) == true) &&
        (milestone == null || milestone.photoIds.contains(photo.id));
    final checkIns = ref.watch(myCheckInsProvider(widget.journeyId));
    final date = _date;
    final me = ref.watch(currentUserIdProvider);
    final couple = journey == null
        ? GroupDailySnapshot.empty
        : ref.watch(groupDailySnapshotProvider(journey));
    final paired = journey != null && isCoupleGroup(journey);
    final ownPhotos = [
      for (final c in checkIns.value ?? const <CheckIn>[])
        if (c.localDate == date && canShow(c)) c,
    ]..sort(compareCheckIns);
    final allSlots = !paired || date == null
        ? const <CouplePhotoSlot>[]
        : couple.memberIds.isEmpty
        ? [
            CouplePhotoSlot(
              userId: me,
              isMine: true,
              checkIn: ownPhotos.lastOrNull,
            ),
            const CouplePhotoSlot(),
          ]
        : couple.slotsOn(date, ownPhoto: ownPhotos.lastOrNull);
    final slots = [
      for (final slot in allSlots)
        if (slot.checkIn == null || canShow(slot.checkIn!))
          slot
        else
          CouplePhotoSlot(
            userId: slot.userId,
            displayName: slot.displayName,
            isMine: slot.isMine,
            photoUnavailable: true,
          ),
    ];
    final selected = {for (final slot in slots) ?slot.checkIn?.id};
    final scopedPhotos = milestone == null
        ? null
        : (visible!.values.where(canShow).toList()..sort((a, b) {
            final day = a.localDate.compareTo(b.localDate);
            return day == 0 ? compareCheckIns(a, b) : day;
          }));
    final dayCheckIns = scopedPhotos != null
        ? scopedPhotos.where((p) => p.localDate == date).toList()
        : paired && date != null
        ? [
            for (final slot in slots) ?slot.checkIn,
            ...([
              for (final c in ownPhotos)
                if (!selected.contains(c.id)) c,
              for (final c in couple.photosOn(date))
                if (c.userId == couple.partnerId &&
                    canShow(c) &&
                    !selected.contains(c.id))
                  c,
            ]..sort(compareCheckIns)),
          ]
        : ownPhotos;
    if (target != null) {
      final requested = _openedInitialPhoto ? _photoByDate[date] : target;
      if (requested != null &&
          !dayCheckIns.any((photo) => photo.id == requested)) {
        _replacePages(null);
        return _ExactPhotoStatus(
          journeyId: journeyId,
          state: history!,
          onBack: _close,
        );
      }
      if (!_openedInitialPhoto && date != null) {
        _photoByDate[date] = target;
        _openedInitialPhoto = true;
      }
    }
    final waiting = journey == null && journeyAsync.isLoading;
    final count = journey == null ? 0 : dayCheckIns.length;
    if (count > 0 && date != null) {
      final remembered = _photoByDate[date];
      final position = dayCheckIns.indexWhere(
        (photo) => photo.id == remembered,
      );
      final fallback = _pages == null ? (paired ? 0 : count - 1) : _page;
      final next = position >= 0 ? position : fallback.clamp(0, count - 1);
      if (_pages == null || next != _page) {
        _replacePages(PageController(initialPage: next, keepPage: false));
      }
      _page = next;
      _photoByDate[date] = dayCheckIns[next].id;
    } else if (_pages != null) {
      _replacePages(null);
    }
    final index = count == 0 ? 0 : _page;
    final checkIn = count == 0 ? null : dayCheckIns[index];
    if (checkIn != null) {
      final source = dayOriginalProvider(JourneyPhoto.daySource(checkIn));
      ref.listen(myCheckInsProvider(journeyId), (previous, next) {
        final original = ref.read(source);
        if (previous?.isLoading == true &&
            next.hasValue &&
            !original.isLoading &&
            original.value == null) {
          ref.invalidate(source);
        }
      });
    }
    final imageSize = checkIn == null
        ? null
        : ref
              .watch(dayOriginalProvider(JourneyPhoto.daySource(checkIn)))
              .asData
              ?.value
              ?.size;
    final ownMetadata = checkIn != null && (!paired || checkIn.userId == me);
    final openable = <LocalDate, CheckIn>{};
    void addOpenable(CheckIn c) {
      if (!canShow(c)) return;
      final old = openable[c.localDate];
      if (old == null || compareCheckIns(c, old) > 0) openable[c.localDate] = c;
    }

    for (final c in checkIns.value ?? const <CheckIn>[]) {
      addOpenable(c);
    }
    if (paired) {
      for (final photos in couple.photosByDate.values) {
        for (final c in photos) {
          if (c.userId == couple.partnerId) addOpenable(c);
        }
      }
    }
    final neighbors = date == null
        ? (prev: null, next: null)
        : dayNeighbors(openable.keys, date);
    final scopedIndex =
        scopedPhotos?.indexWhere((p) => p.id == checkIn?.id) ?? -1;
    final previous = scopedPhotos == null
        ? openable[neighbors.prev]
        : scopedIndex > 0
        ? scopedPhotos[scopedIndex - 1]
        : null;
    final next = scopedPhotos == null
        ? openable[neighbors.next]
        : scopedIndex >= 0 && scopedIndex + 1 < scopedPhotos.length
        ? scopedPhotos[scopedIndex + 1]
        : null;
    final perms = journey == null
        ? null
        : JourneyPermissions(
            journey: journey,
            membership: membership,
            currentUserId: me,
          );
    final today = journey == null
        ? null
        : ref
              .watch(journeyTimelineIndexProvider(widget.journeyId))
              ?.progress
              .today;
    // The roster can already count my post while its local photo is missing.
    final canReply =
        paired &&
        me != null &&
        membership?.userId == me &&
        (perms?.canCheckIn ?? false) &&
        date != null &&
        date == today &&
        checkIns.asData != null &&
        !checkIns.isLoading &&
        couple.myUserId == me &&
        checkIn != null &&
        checkIn.userId == couple.partnerId &&
        !checkIn.moderated &&
        !ref.watch(appConfigProvider).localOnly &&
        couple.mySlotEmptyToday;
    final canEditCaption =
        checkIn != null &&
        journey != null &&
        today != null &&
        canEditCheckInCaption(
          c: checkIn,
          j: journey,
          me:
              me ??
              (ref.watch(appConfigProvider).localOnly
                  ? membership?.userId
                  : null) ??
              '',
          today: today,
          membership: membership,
        );
    void editCaption() {
      unawaited(
        showEditCheckInCaptionSheet(
          context,
          checkIn: checkIn!,
          journey: journey!,
          today: today!,
        ),
      );
    }

    if (widget.editCaption && !_openedCaption && canEditCaption) {
      _openedCaption = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editCaption();
      });
    }
    Widget? reactions;
    if (checkIn != null &&
        journey != null &&
        journey.kind != JourneyKind.solo &&
        !ref.watch(appConfigProvider).localOnly &&
        checkIn.uploaded &&
        (membership?.isActive ?? false)) {
      final state = ref.watch(groupReactionsProvider(checkIn.id));
      final blocked =
          ref.watch(groupBlockedIdsProvider).value ?? const <String>{};
      final visible =
          state.value?.where((r) => !blocked.contains(r.userId)).isNotEmpty ??
          false;
      if (state.hasError &&
          !state.isLoading &&
          checkIn.userId != me &&
          !blocked.contains(checkIn.userId) &&
          perms!.isActive) {
        reactions = Column(
          children: [
            Text(l10n.journeys_reactionsLoadError),
            UiButton.secondary(
              key: const ValueKey('day-reactions-retry'),
              label: AppLocalizations.of(context).common_retry,
              onPressed: () =>
                  ref.invalidate(groupReactionsProvider(checkIn.id)),
            ),
          ],
        );
      } else if (!state.isLoading &&
          !state.hasError &&
          (checkIn.userId != me || visible)) {
        reactions = Padding(
          padding: const EdgeInsets.only(top: UiSpace.md),
          child: ReactionBar(
            key: ValueKey(checkIn.id),
            checkInId: checkIn.id,
            enabled: checkIn.userId != me && perms!.isActive,
          ),
        );
      }
    }
    Widget? photoFrame;
    if (checkIn != null) {
      void expand(CheckIn photo) {
        if (imageSize == null || photo.id != checkIn.id) return;
        unawaited(
          Navigator.of(context, rootNavigator: true).push<void>(
            PageRouteBuilder<void>(
              transitionDuration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              reverseTransitionDuration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              pageBuilder: (_, _, _) => Consumer(
                builder: (context, ref, _) {
                  if (milestoneId != null) {
                    final member = ref
                        .watch(myMembershipProvider(journeyId))
                        .asData
                        ?.value;
                    final scope = member == null
                        ? null
                        : (journeyId: journeyId, memberId: member.userId);
                    final groups = scope == null
                        ? null
                        : ref.watch(namedMilestonesProvider(scope));
                    final linked = groups?.asData?.value.any(
                      (group) =>
                          group.id == milestoneId &&
                          group.photoIds.contains(photo.id),
                    );
                    if (linked != true) {
                      return _ExactPhotoStatus(
                        journeyId: journeyId,
                        state: groups ?? const AsyncData(null),
                        onBack: () => Navigator.of(context).pop(),
                        onRetry: scope == null
                            ? null
                            : () => ref.invalidate(
                                namedMilestonesProvider(scope),
                              ),
                      );
                    }
                  }
                  final state = target != null || milestoneId != null
                      ? ref
                            .watch(visibleJourneyPhotosProvider(journeyId))
                            .whenData((photos) => photos?[photo.id])
                      : _ordinaryFullscreenPhoto(ref, journeyId, photo);
                  final current = state.asData?.value;
                  return current == null
                      ? _ExactPhotoStatus(
                          journeyId: journeyId,
                          state: state,
                          onBack: () => Navigator.of(context).pop(),
                        )
                      : DayPhotoFullscreen(checkIn: current);
                },
              ),
              transitionsBuilder: (context, animation, _, child) =>
                  FadeTransition(
                    opacity: animation,
                    child: UiBackSwipe.wrap(context, child),
                  ),
            ),
          ),
        );
      }

      final ratio = checkIn.fromLibrary && imageSize != null
          ? (imageSize.width / imageSize.height).clamp(3 / 4, 4 / 3)
          : 3 / 4;
      final safeHeight =
          MediaQuery.sizeOf(context).height -
          MediaQuery.paddingOf(context).vertical;
      final frame = LayoutBuilder(
        builder: (context, constraints) {
          final height = math.min(
            constraints.maxWidth / ratio,
            safeHeight * .62,
          );
          return Center(
            child: Container(
              width: height * ratio,
              height: height,
              decoration: BoxDecoration(
                color: ui.fill,
                borderRadius: BorderRadius.circular(UiRadius.card),
                border: Border.all(color: ui.outline, width: 2),
                boxShadow: ui.hardShadow(UiShadow.large),
              ),
              padding: const EdgeInsets.all(2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(UiRadius.card - 2),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    KeyedSubtree(
                      key: ObjectKey(_pages),
                      child: PageView.builder(
                        key: const ValueKey('journey-day-pages'),
                        controller: _pages,
                        itemCount: count,
                        onPageChanged: (i) {
                          if (i != _page) {
                            unawaited(UiHaptics.selection());
                            setState(() {
                              _page = i;
                              if (date != null) {
                                _photoByDate[date] = dayCheckIns[i].id;
                              }
                            });
                          }
                        },
                        itemBuilder: (_, i) {
                          final c = dayCheckIns[i];
                          return GestureDetector(
                            onTap: imageSize != null && c.id == checkIn.id
                                ? () => expand(c)
                                : null,
                            child: Semantics(
                              image: true,
                              label: c.caption ?? '',
                              child: JourneyPhoto(
                                key: i == index
                                    ? const ValueKey('journey-day-photo')
                                    : null,
                                checkIn: c,
                                thumbnail: false,
                                dayOriginal: true,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (count > 1)
                      PositionedDirectional(
                        end: UiSpace.sm,
                        top: UiSpace.sm,
                        child: Semantics(
                          label: l10n.journeys_dayPhotoCountSemantics(
                            index + 1,
                            count,
                          ),
                          excludeSemantics: true,
                          child: Container(
                            key: const ValueKey('journey-day-counter'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: UiSpace.sm,
                              vertical: UiSpace.xs,
                            ),
                            decoration: BoxDecoration(
                              color: UiCamera.bg.withValues(alpha: .55),
                              borderRadius: BorderRadius.circular(
                                UiRadius.capsule,
                              ),
                            ),
                            child: Text(
                              l10n.journeys_dayPhotoCount(index + 1, count),
                              style: UiText.body(
                                size: 12,
                                height: 1.3,
                                weight: FontWeight.w700,
                                color: UiCamera.onPhoto,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!checkIn.moderated &&
                        membership?.isActive == true &&
                        membership?.userId == checkIn.userId &&
                        (me == checkIn.userId ||
                            (me == null &&
                                ref.watch(appConfigProvider).localOnly)))
                      PositionedDirectional(
                        start: UiSpace.sm,
                        bottom: UiSpace.sm,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: UiCamera.bg.withValues(alpha: .55),
                            borderRadius: BorderRadius.circular(
                              UiRadius.capsule,
                            ),
                          ),
                          child: Tooltip(
                            message: l10n.journeys_photoPin,
                            excludeFromSemantics: true,
                            child: UiIconButton(
                              key: const ValueKey('day-photo-pin'),
                              glyph: const OurneyIcon(
                                name: 'pin',
                                color: UiCamera.onPhoto,
                                flat: true,
                              ),
                              label: l10n.journeys_photoPin,
                              onPressed: imageSize != null
                                  ? () => Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                        builder: (_) => PhotoPinScreen(
                                          journeyId: journeyId,
                                          photoId: checkIn.id,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    PositionedDirectional(
                      end: UiSpace.sm,
                      bottom: UiSpace.sm,
                      child: Container(
                        decoration: BoxDecoration(
                          color: UiCamera.bg.withValues(alpha: .55),
                          borderRadius: BorderRadius.circular(UiRadius.capsule),
                        ),
                        child: UiIconButton(
                          glyph: const OurneyIcon(
                            name: 'image',
                            color: UiCamera.onPhoto,
                            flat: true,
                          ),
                          label: l10n.journeys_dayViewFull,
                          onPressed: imageSize != null
                              ? () => expand(checkIn)
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      final sized = reduced
          ? frame
          : AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: frame,
            );
      final hero = UiHero(
        tag: UiHeroTags.dayPhoto(checkIn.id),
        borderRadiusBegin: BorderRadius.circular(UiRadius.otp),
        borderRadiusEnd: BorderRadius.circular(UiRadius.card),
        child: sized,
      );
      photoFrame = GestureDetector(
        key: const ValueKey('journey-day-drag-surface'),
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: _onVerticalDragStart,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: _onVerticalDragEnd,
        onVerticalDragCancel: _onVerticalDragCancel,
        child: ValueListenableBuilder<Offset>(
          valueListenable: _dragOffset,
          child: hero,
          builder: (context, offset, child) {
            if (reduced || offset == Offset.zero) return child!;
            final progress = (offset.dy.abs() / 260).clamp(0.0, 1.0);
            return Transform.translate(
              key: const ValueKey('journey-day-drag-transform'),
              offset: offset,
              child: Transform.scale(
                key: const ValueKey('journey-day-drag-scale'),
                scale: lerpDouble(1, .84, progress)!,
                child: child,
              ),
            );
          },
        ),
      );
    }
    Widget metadata = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ownMetadata) ...[
          if (journey?.kind == JourneyKind.group &&
              me == checkIn.userId &&
              !checkIn.uploaded)
            PendingPhotoAction(photo: checkIn, journey: journey!),
          DayFacts(checkIn: checkIn, journey: journey),
          DayCaptionSlot(
            caption: checkIn.caption,
            onEdit: canEditCaption ? editCaption : null,
          ),
        ],
        ?reactions,
      ],
    );
    if (!reduced && _chromeFade != null) {
      metadata = FadeTransition(
        key: const ValueKey('journey-day-chrome-fade'),
        opacity: _chromeFade!,
        child: metadata,
      );
    }
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayViewerHeader(
          milestoneName: milestone?.name,
          journey: journey,
          date: date,
          checkIn: checkIn,
          now: ref.watch(journeysNowProvider),
          trailing:
              checkIn != null &&
                  membership?.isActive == true &&
                  !checkIn.moderated
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: l10n.journeys_comparePhotos,
                      excludeFromSemantics: true,
                      child: UiIconButton(
                        key: const ValueKey('day-compare'),
                        glyph: const OurneyIcon(
                          name: 'compare-photos',
                          size: 21,
                          flat: true,
                        ),
                        label: l10n.journeys_comparePhotos,
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => JourneyPhotoComparison(
                              journeyId: journeyId,
                              initialPhotoId: checkIn.id,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: l10n.journeys_milestoneAddTo,
                      excludeFromSemantics: true,
                      child: UiIconButton(
                        key: const ValueKey('day-add-milestone'),
                        glyph: const OurneyIcon(
                          name: 'flag',
                          size: 21,
                          flat: true,
                        ),
                        label: l10n.journeys_milestoneAddTo,
                        onPressed: () => context.push(
                          JourneysPaths.addToMilestone(journeyId, checkIn.id),
                        ),
                      ),
                    ),
                    if (membership!.role == MemberRole.owner &&
                        membership.userId == checkIn.userId &&
                        (me == membership.userId ||
                            (me == null &&
                                ref.watch(appConfigProvider).localOnly)))
                      AlbumCoverAction(photo: checkIn),
                  ],
                )
              : null,
          onBack: _close,
        ),
        if (paired && slots.isNotEmpty)
          DayPeopleSwitch(
            slots: slots,
            selectedUserId: checkIn?.userId,
            onReply: canReply
                ? () => context.push<void>(
                    AppRoutes.captureReply(widget.journeyId),
                  )
                : null,
            onSelect: (id) {
              final i = dayCheckIns.indexWhere((c) => c.id == id);
              if (i < 0) return;
              if (reduced) {
                _pages?.jumpToPage(i);
              } else {
                _pages?.animateToPage(
                  i,
                  duration: const Duration(milliseconds: 180),
                  curve: UiCurves.easeOutStrong,
                );
              }
            },
          ),
        if (photoFrame != null)
          photoFrame
        else
          DayEmptyState(
            loading: checkIns.isLoading || waiting,
            error: checkIns.hasError || journeyAsync.hasError
                ? journeyErrorMessage(
                    context,
                    (checkIns.error ?? journeyAsync.error)!,
                  )
                : journey == null && !waiting
                ? l10n.journeys_errorNotFound
                : null,
            onRetry: () {
              ref.invalidate(journeyByIdProvider(widget.journeyId));
              ref.invalidate(myCheckInsProvider(widget.journeyId));
            },
            onOpenJourney: () =>
                context.go(AppRoutes.journey(widget.journeyId)),
            onCheckIn:
                date != null && date == today && (perms?.canCheckIn ?? false)
                ? () => checkInNow(context, ref, widget.journeyId)
                : null,
          ),
        metadata,
      ],
    );
    return ValueListenableBuilder<Offset>(
      valueListenable: _dragOffset,
      child: body,
      builder: (context, offset, child) {
        final progress = reduced
            ? 0.0
            : (offset.dy.abs() / 260).clamp(0.0, 1.0);
        return UiScaffold.slivers(
          key: const ValueKey('journey-day-viewer'),
          controller: _scroll,
          background: ui.bg.withValues(alpha: lerpDouble(1, 0, progress)!),
          padTop: 0,
          safeBottom: true,
          padBottom: 0,
          slivers: [
            SliverToBoxAdapter(child: child),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: AlignmentDirectional.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: UiSpace.md,
                    bottom: UiSpace.md,
                  ),
                  child: SizedBox(
                    height: previous == null && next == null ? 0 : 56,
                    child: DayNeighborNav(
                      previous: previous,
                      next: next,
                      onSelect: _selectNeighbor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ExactPhotoStatus extends ConsumerWidget {
  const _ExactPhotoStatus({
    required this.journeyId,
    required this.state,
    required this.onBack,
    this.onRetry,
  });

  final String journeyId;
  final AsyncValue<Object?> state;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = AppLocalizations.of(context);
    return UiScaffold(
      child: Column(
        children: [
          UiBackHeader(
            onBack: onBack,
            backLabel: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          if (state.isLoading)
            UiSpinner(semanticsLabel: app.common_loading)
          else if (state.hasError) ...[
            Text(app.common_errorGeneric),
            UiButton.secondary(
              label: app.common_retry,
              onPressed:
                  onRetry ?? () => retryVisibleJourneyPhotos(ref, journeyId),
            ),
          ] else
            Text(
              JourneysL10n.of(context).journeys_photoUnavailable,
              key: const ValueKey('day-target-unavailable'),
            ),
        ],
      ),
    );
  }
}

// Follow the ordinary viewer's local sources: exact-photo history requires
// a network authorization request for partner photos.
AsyncValue<CheckIn?> _ordinaryFullscreenPhoto(
  WidgetRef ref,
  String journeyId,
  CheckIn photo,
) {
  final journey = ref.watch(journeyByIdProvider(journeyId));
  final membership = ref.watch(myMembershipProvider(journeyId));
  final j = journey.asData?.value;
  final member = membership.asData?.value;
  final me =
      ref.watch(currentUserIdProvider) ??
      (ref.watch(appConfigProvider).localOnly ? member?.userId : null);
  final hidden = ref.watch(hiddenCheckInIdsProvider);
  if (j == null ||
      j.id != journeyId ||
      member == null ||
      !member.isActive ||
      member.journeyId != journeyId ||
      member.userId != me ||
      hidden.contains(photo.id)) {
    return const AsyncData(null);
  }
  final CheckIn? current;
  if (photo.userId == me) {
    current = ref
        .watch(myCheckInsProvider(journeyId))
        .asData
        ?.value
        .where(
          (p) =>
              p.id == photo.id &&
              p.userId == me &&
              p.journeyId == journeyId &&
              !p.moderated,
        )
        .firstOrNull;
  } else if (isCoupleGroup(j)) {
    final pair = ref.watch(groupDailySnapshotProvider(j));
    current = pair
        .photosOn(photo.localDate)
        .where((p) => p.id == photo.id && p.userId == pair.partnerId)
        .firstOrNull;
  } else {
    current = null;
  }
  return AsyncData(current);
}
