import 'package:flutter/foundation.dart' show precisionErrorTolerance;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/safety/data/safety_providers.dart';
import '../features/safety/ui/legal_screens.dart';
import '../features/update/ui/update_shell_coordinator.dart';
import '../ui/ui.dart';
import 'app_dock.dart';
import 'app_routes.dart';
import 'providers.dart';
import 'shell_branch_scope.dart';

/// Bottom shell: Journeys · Squad · [Capture] · Activity · Profile, drawn by [AppDock]. Branch
/// order = tab order, so branch 2 (Capture) is the center button and the
/// app's start tab. On the Capture tab the camera screen draws its own
/// dark dock around the hero shutter, so the shell shows none.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, this.routePath, super.key});

  final StatefulNavigationShell navigationShell;

  /// Active path inside this shell branch (`state.uri.path` from
  /// [StatefulShellRoute.builder]). Changes on intra-branch push/pop while
  /// ignoring query-only updates and root-navigator overlays.
  final String? routePath;

  static const int journeysIndex = AppDock.journeysIndex;
  static const int captureIndex = AppDock.captureIndex;
  static const int groupsIndex = AppDock.groupsIndex;
  static const int activityIndex = AppDock.activityIndex;
  static const int profileIndex = AppDock.profileIndex;

  /// Tabs a horizontal swipe moves between, in order. The camera is left
  /// out: its viewfinder already uses horizontal swipes to change journey,
  /// and it stays one tap away on the center button.
  static const List<int> swipeOrder = [
    journeysIndex,
    groupsIndex,
    activityIndex,
    profileIndex,
  ];

  /// Tab root paths. A tab swipe only starts on one of these; a pushed
  /// child route (e.g. `/groups/<id>`) owns its horizontal gestures and its
  /// back swipe.
  static const Set<String> tabRootPaths = {
    AppRoutes.journeys,
    AppRoutes.groups,
    AppRoutes.inbox,
    AppRoutes.profile,
  };

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const double _minCompactScrollSpan = 56;
  static const double _topExpandThreshold = 4;
  static const double _compactMinPixels = 40;
  static const double _scrollDeltaThreshold = 1;

  String? _promptedTermsKey;
  bool _termsSheetOpen = false;
  final ValueNotifier<bool> _dockCompact = ValueNotifier<bool>(false);
  final ValueNotifier<ShellSwipeProgress?> _swipeProgress =
      ValueNotifier<ShellSwipeProgress?>(null);
  bool _userScrolling = false;

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final idx = widget.navigationShell.currentIndex;
    if (idx != oldWidget.navigationShell.currentIndex ||
        idx == AppShell.captureIndex ||
        widget.routePath != oldWidget.routePath) {
      _userScrolling = false;
      _setCompact(false);
    }
  }

  @override
  void dispose() {
    _dockCompact.dispose();
    _swipeProgress.dispose();
    super.dispose();
  }

  void _setCompact(bool v) {
    if (_dockCompact.value != v) _dockCompact.value = v;
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is UserScrollNotification) {
      _userScrolling = n.direction != ScrollDirection.idle;
      return false;
    }
    if (n is ScrollEndNotification) {
      _userScrolling = false;
      return false;
    }
    if (n is! ScrollUpdateNotification) return false;
    final m = n.metrics;
    if (m.maxScrollExtent - m.minScrollExtent < _minCompactScrollSpan) {
      _setCompact(false);
      return false;
    }
    final p = m.pixels;
    if (p <= m.minScrollExtent + _topExpandThreshold) {
      _setCompact(false);
      return false;
    }
    // A clamped drag can land a fraction of a logical pixel past the extent.
    if (p > m.maxScrollExtent + precisionErrorTolerance) return false;
    final userDriven = n.dragDetails != null || _userScrolling;
    if (!userDriven) return false;
    final dy = n.scrollDelta ?? 0;
    if (dy > _scrollDeltaThreshold && p > _compactMinPixels) {
      _setCompact(true);
    } else if (dy < -_scrollDeltaThreshold) {
      _setCompact(false);
    }
    return false;
  }

  void _go(int index) {
    _userScrolling = false;
    _setCompact(false);
    final navigationShell = widget.navigationShell;
    if (index == navigationShell.currentIndex) {
      navigationShell.goBranch(index, initialLocation: true);
      return;
    }
    navigationShell.goBranch(index);
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    final requiredVersion = ref.watch(termsVersionProvider);
    final needsTermsUpdate = ref.watch(needsTermsUpdateProvider);
    if (userId == null) {
      _promptedTermsKey = null;
    } else if (needsTermsUpdate) {
      final key = '$userId:$requiredVersion';
      if (_promptedTermsKey != key) {
        _promptedTermsKey = key;
        _termsSheetOpen = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            _termsSheetOpen = false;
            return;
          }
          unawaited(
            showTermsUpdateSheet(context).whenComplete(() {
              if (mounted) {
                setState(() => _termsSheetOpen = false);
              } else {
                _termsSheetOpen = false;
              }
            }),
          );
        });
      }
    }

    final navigationShell = widget.navigationShell;
    final currentIndex = navigationShell.currentIndex;
    final onCamera = currentIndex == AppShell.captureIndex;
    final termsBlocking =
        _termsSheetOpen ||
        (userId != null && needsTermsUpdate && _promptedTermsKey == null);
    return Scaffold(
      backgroundColor: context.ui.bg,
      extendBody: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: UpdateShellCoordinator(
          currentIndex: currentIndex,
          termsSheetBlocking: termsBlocking,
          child: ShellSwipeScope(
            enabled:
                !onCamera &&
                !termsBlocking &&
                AppShell.tabRootPaths.contains(widget.routePath),
            onCommit: _go,
            progress: _swipeProgress,
            child: navigationShell,
          ),
        ),
      ),
      bottomNavigationBar: onCamera
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: _dockCompact,
              builder: (context, compact, _) =>
                  ValueListenableBuilder<ShellSwipeProgress?>(
                    valueListenable: _swipeProgress,
                    builder: (context, swipe, _) {
                      final live =
                          swipe != null && swipe.target != currentIndex;
                      return AppDock(
                        currentIndex: currentIndex,
                        compact: compact,
                        onSelect: _go,
                        swipeTarget: live ? swipe.target : null,
                        swipeT: live ? swipe.t : 0,
                      );
                    },
                  ),
            ),
    );
  }
}

/// Where a shell tab swipe is: the tab it is heading to and how far, `0..1`.
@immutable
class ShellSwipeProgress {
  const ShellSwipeProgress(this.target, this.t);

  /// Branch index the swipe is revealing.
  final int target;

  /// Fraction of the screen width travelled towards [target].
  final double t;

  @override
  bool operator ==(Object other) =>
      other is ShellSwipeProgress && other.target == target && other.t == t;

  @override
  int get hashCode => Object.hash(target, t);
}

/// Hands [AppShell]'s tab-swipe policy down to [UiShellBranchContainer],
/// which go_router builds below the shell.
class ShellSwipeScope extends InheritedWidget {
  const ShellSwipeScope({
    required this.enabled,
    required this.onCommit,
    required this.progress,
    required super.child,
    super.key,
  });

  /// Whether a swipe may start now: on a tab root, not on the camera, and
  /// with no blocking sheet.
  final bool enabled;

  /// Switches to the swiped-to branch.
  final ValueChanged<int> onCommit;

  /// Live swipe progress for the dock's selection capsule.
  final ValueNotifier<ShellSwipeProgress?> progress;

  static ShellSwipeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellSwipeScope>();

  @override
  bool updateShouldNotify(ShellSwipeScope oldWidget) =>
      enabled != oldWidget.enabled ||
      onCommit != oldWidget.onCommit ||
      progress != oldWidget.progress;
}

/// Marks a subtree where a horizontal drag must never switch tabs: a custom
/// horizontal gesture such as a map, a photo riffle or a scrubber. Horizontal
/// scroll views (lists, chip rows, page views) are left out automatically.
class ShellSwipeExclusion extends SingleChildRenderObjectWidget {
  const ShellSwipeExclusion({super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShellSwipeExclusion();
}

class _RenderShellSwipeExclusion extends RenderProxyBox {}

/// Horizontal drag that only joins the gesture arena when [allowStart]
/// accepts the pointer-down, so excluded touches never compete at all.
class _ShellSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _ShellSwipeRecognizer({super.debugOwner});

  bool Function(PointerDownEvent event)? allowStart;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event is PointerDownEvent && !(allowStart?.call(event) ?? false)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }
}

/// Animated branch container for [StatefulShellRoute] that immediately places
/// inactive branches inside `Offstage(offstage: true)` and
/// `TickerMode(enabled: false)` (so Tab 2 `CaptureScreen` stops/releases the
/// camera sensor on the very frame the user leaves Tab 2) while animating only
/// the newly active branch over [UiMotion.fast] (`160ms`,
/// [UiCurves.easeOutStrong]): [FadeTransition] (`0.0 -> 1.0`) + subtle
/// directional horizontal translate (`±6dp`, `0dp` when entering or leaving
/// Tab 2 Camera, `0dp` under Reduce Motion).
///
/// Under a [ShellSwipeScope] it also pages between the tabs of
/// [AppShell.swipeOrder] with a horizontal drag: the current tab follows the
/// finger and the neighbour slides in beside it (animated but untouchable
/// until the switch). Preloaded roots must gate view side effects on
/// [ShellBranchScope], since first build does not mean first view.
/// Releasing past [commitFraction] of the
/// width, or flinging faster than [flingVelocity], switches tabs; anything
/// else springs back. Each branch keeps its navigator and state. No swipe
/// starts within [edgeGuard] (or the system gesture inset) of either edge,
/// inside a horizontal scroll view or a [ShellSwipeExclusion], or while a
/// route covers the shell. Under Reduce Motion nothing follows the finger:
/// a long enough drag switches tabs on release, without a slide.
class UiShellBranchContainer extends StatefulWidget {
  const UiShellBranchContainer({
    required this.currentIndex,
    required this.children,
    super.key,
  });

  final int currentIndex;
  final List<Widget> children;

  static const double slideDistance = 6.0;

  /// Edge strip (dp) left to the back swipe and the system gestures.
  static const double edgeGuard = 24.0;

  /// Share of the width a drag must cover to switch tabs on release.
  static const double commitFraction = 0.3;

  /// Fling speed (dp/s) that switches tabs whatever the distance.
  static const double flingVelocity = 700.0;

  /// How far (share of the width) the last tab rubber-bands.
  static const double overscroll = 0.08;

  @override
  State<UiShellBranchContainer> createState() => _UiShellBranchContainerState();
}

class _UiShellBranchContainerState extends State<UiShellBranchContainer>
    with TickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: UiMotion.fast,
    value: 1.0,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _ctrl,
    curve: UiCurves.easeOutStrong,
  );

  /// Swipe offset as a share of the width; negative = content moved left.
  late final AnimationController _swipe = AnimationController(
    vsync: this,
    lowerBound: -1.0,
    upperBound: 1.0,
    value: 0.0,
  )..addListener(_reportProgress);
  late final Listenable _motion = Listenable.merge([_curved, _swipe]);

  double _slideDx = 0.0;

  ShellSwipeScope? _scope;
  ModalRoute<Object?>? _route;
  bool _reduced = false;
  GoRouter? _router;
  int _generation = 0;
  int? _gestureGeneration;

  /// Branch the swipe is revealing, and the side its content moves to
  /// (`-1` = left, so the neighbour comes in from the right).
  int? _target;
  double _side = -1.0;

  /// Reduce Motion: distance dragged so far, nothing moves on screen.
  double _reducedDrag = 0.0;

  /// A switch was asked for and the router has not rebuilt us yet.
  bool _committing = false;
  bool _settlingCommit = false;
  Timer? _commitFallback;
  bool _silent = false;
  double _width = 0.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final oldScope = _scope;
    final oldRoute = _route;
    _scope = ShellSwipeScope.maybeOf(context);
    _route = ModalRoute.of(context);
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routeInformationProvider.removeListener(_navigationChanged);
      _router?.routerDelegate.removeListener(_navigationChanged);
      _router = router;
      _router?.routeInformationProvider.addListener(_navigationChanged);
      _router?.routerDelegate.addListener(_navigationChanged);
      _resetSwipe();
    }
    if (oldScope?.enabled != _scope?.enabled ||
        oldRoute != _route ||
        !_eligible) {
      _resetSwipe();
    }
    _reduced = UiMotion.reduced(context);
    if (_reduced && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 1.0;
      _slideDx = 0.0;
    }
    if (_reduced && (_target != null || _swipe.value != 0)) _resetSwipe();
  }

  @override
  void didUpdateWidget(covariant UiShellBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex == oldWidget.currentIndex) return;
    final swiped = _committing;
    _committing = false;
    _commitFallback?.cancel();
    if (_target != null || _swipe.value != 0) _resetSwipe();
    if (swiped || UiMotion.reduced(context)) {
      // The drag already moved the page into place (or motion is reduced).
      _ctrl.stop();
      _ctrl.value = 1.0;
      _slideDx = 0.0;
      return;
    }
    final enteringOrLeavingCamera =
        oldWidget.currentIndex == AppShell.captureIndex ||
        widget.currentIndex == AppShell.captureIndex;
    if (enteringOrLeavingCamera) {
      _slideDx = 0.0;
    } else {
      final isRtl = Directionality.maybeOf(context) == TextDirection.rtl;
      final dir = widget.currentIndex.compareTo(oldWidget.currentIndex);
      final sign = isRtl ? -dir.toDouble() : dir.toDouble();
      _slideDx = sign * UiShellBranchContainer.slideDistance;
    }
    _ctrl
      ..duration = UiMotion.fast
      ..forward(from: 0.0);
  }

  @override
  void dispose() {
    _router?.routeInformationProvider.removeListener(_navigationChanged);
    _router?.routerDelegate.removeListener(_navigationChanged);
    _commitFallback?.cancel();
    _swipe.dispose();
    _curved.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  /// Drops the swipe without touching the dock during a build; the dock's
  /// progress is cleared after the frame.
  void _resetSwipe() {
    _generation++;
    _settlingCommit = false;
    _gestureGeneration = null;
    _silent = true;
    _swipe
      ..stop()
      ..value = 0.0;
    _silent = false;
    _target = null;
    _reducedDrag = 0.0;
    final scope = _scope;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      scope?.progress.value = null;
    });
  }

  void _navigationChanged() {
    // Listen to every navigation, including same-branch/query changes and
    // root overlays. Invalidate synchronously, before a settle can commit.
    _resetSwipe();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  bool get _eligible =>
      (_scope?.enabled ?? false) && (_route?.isCurrent ?? true);

  bool _valid(int? generation) =>
      mounted && generation != null && generation == _generation && _eligible;

  void _reportProgress() {
    if (_silent) return;
    final target = _target;
    _scope?.progress.value = target == null || _reduced
        ? null
        : ShellSwipeProgress(target, _swipe.value.abs());
  }

  bool get _rtl => Directionality.maybeOf(context) == TextDirection.rtl;

  /// Tab revealed when the content moves left ([movedLeft]) or right.
  int? _neighbour({required bool movedLeft}) {
    const order = AppShell.swipeOrder;
    final i = order.indexOf(widget.currentIndex);
    if (i < 0) return null;
    final j = movedLeft != _rtl ? i + 1 : i - 1;
    if (j < 0 || j >= order.length) return null;
    return order[j] < widget.children.length ? order[j] : null;
  }

  bool _allowStart(PointerDownEvent event) {
    final scope = _scope;
    if (scope == null || !scope.enabled || _committing || _settlingCommit) {
      return false;
    }
    if (!(_route?.isCurrent ?? true)) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final x = box.globalToLocal(event.position).dx;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    const guard = UiShellBranchContainer.edgeGuard;
    if (x < math.max(guard, insets.left) ||
        x > box.size.width - math.max(guard, insets.right)) {
      return false;
    }
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, event.position, event.viewId);
    for (final entry in hits.path) {
      final target = entry.target;
      if (target is _RenderShellSwipeExclusion) return false;
      if (target is RenderViewportBase &&
          axisDirectionToAxis(target.axisDirection) == Axis.horizontal) {
        return false;
      }
    }
    _gestureGeneration = ++_generation;
    return true;
  }

  void _onStart(DragStartDetails _) {
    if (!_valid(_gestureGeneration)) return;
    _swipe.stop();
    _reducedDrag = 0.0;
  }

  void _onUpdate(DragUpdateDetails d) {
    if (!_valid(_gestureGeneration)) return;
    final delta = d.primaryDelta ?? 0.0;
    if (_reduced) {
      _reducedDrag += delta;
      return;
    }
    if (_width <= 0) return;
    var next = _swipe.value + delta / _width;
    final target = next == 0 ? null : _neighbour(movedLeft: next < 0);
    if (target == null) {
      // Nothing that way: give a little rubber band.
      next = (_swipe.value + delta / _width * 0.3).clamp(
        -UiShellBranchContainer.overscroll,
        UiShellBranchContainer.overscroll,
      );
    }
    if (target != _target) {
      setState(() {
        _target = target;
        if (target != null) _side = next < 0 ? -1.0 : 1.0;
      });
    }
    _swipe.value = next.clamp(-1.0, 1.0);
  }

  void _onEnd(DragEndDetails d) {
    final generation = _gestureGeneration;
    if (!_valid(generation)) return;
    final velocity = d.primaryVelocity ?? 0.0;
    bool fastToward(double offset) =>
        velocity.abs() > UiShellBranchContainer.flingVelocity &&
        velocity.sign == offset.sign;
    if (_reduced) {
      final drag = _reducedDrag;
      _reducedDrag = 0.0;
      final target = drag == 0 ? null : _neighbour(movedLeft: drag < 0);
      final far = drag.abs() > _width * UiShellBranchContainer.commitFraction;
      if (target != null && (far || fastToward(drag))) {
        _commit(target, generation);
      }
      return;
    }
    final value = _swipe.value;
    final target = _target;
    final far = value.abs() > UiShellBranchContainer.commitFraction;
    final flungBack =
        velocity.abs() > UiShellBranchContainer.flingVelocity &&
        velocity.sign == -value.sign;
    if (target != null &&
        value != 0 &&
        (far || fastToward(value)) &&
        !flungBack) {
      _settlingCommit = true;
      _settle(value.sign, () => _commit(target, generation));
    } else {
      _settle(0.0, null);
    }
  }

  void _onCancel() {
    if (_settlingCommit || !_valid(_gestureGeneration)) return;
    _reducedDrag = 0.0;
    if (!_reduced) _settle(0.0, null);
  }

  void _settle(double end, VoidCallback? onDone) {
    final generation = _generation;
    final full = UiMotion.medium.inMilliseconds;
    final ms = (full * (end - _swipe.value).abs()).round().clamp(90, full);
    _swipe
        .animateTo(
          end,
          duration: Duration(milliseconds: ms),
          curve: UiCurves.easeOutStrong,
        )
        .then((_) {
          if (!_valid(generation)) return;
          if (end == 0.0) {
            if (_target != null) setState(() => _target = null);
            _scope?.progress.value = null;
          } else {
            onDone?.call();
          }
        });
  }

  void _commit(int target, int? generation) {
    if (!_valid(generation)) return;
    _committing = true;
    _settlingCommit = false;
    unawaited(UiHaptics.selection());
    _scope?.onCommit(target);
    // If the router does not switch (e.g. a redirect), spring back.
    _commitFallback?.cancel();
    _commitFallback = Timer(UiMotion.page, () {
      if (!mounted || !_committing) return;
      _committing = false;
      if (_reduced) return;
      _settle(0.0, null);
    });
  }

  Widget _branch(int i, bool reduced, int? revealed) {
    final current = i == widget.currentIndex;
    final animated = !reduced && current;
    return Offstage(
      offstage: !current && i != revealed,
      child: ShellBranchScope(
        current: current,
        child: TickerMode(
          enabled: current || i == revealed,
          child: IgnorePointer(
            ignoring: !current,
            child: ExcludeSemantics(
              excluding: !current,
              child: FadeTransition(
                opacity: animated ? _curved : kAlwaysCompleteAnimation,
                child: AnimatedBuilder(
                  animation: reduced ? kAlwaysCompleteAnimation : _motion,
                  child: widget.children[i],
                  builder: (context, child) {
                    final v = _swipe.value;
                    var dx = 0.0;
                    if (animated) dx = (1.0 - _curved.value) * _slideDx;
                    if (!reduced) {
                      if (current) dx += v * _width;
                      if (i == revealed) dx += (v - _side) * _width;
                    }
                    return Transform.translate(
                      key: ValueKey('shell-branch-translate-$i'),
                      offset: Offset(dx, 0.0),
                      child: child,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = UiMotion.reduced(context);
    final revealed = reduced ? null : _target;
    final stack = LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _branch(i, reduced, revealed),
          ],
        );
      },
    );
    if (_scope == null) return stack;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        _ShellSwipeRecognizer:
            GestureRecognizerFactoryWithHandlers<_ShellSwipeRecognizer>(
              () => _ShellSwipeRecognizer(debugOwner: this),
              (r) => r
                ..allowStart = _allowStart
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = _onStart
                ..onUpdate = _onUpdate
                ..onEnd = _onEnd
                ..onCancel = _onCancel,
            ),
      },
      child: stack,
    );
  }
}
