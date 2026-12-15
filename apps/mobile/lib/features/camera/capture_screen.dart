import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/app_dock.dart';
import '../../app/app_routes.dart';
import '../../app/gallery_recovery.dart';
import '../../app/providers.dart';
import '../../app/redirect.dart' show ProfileGateStatus;
import '../../l10n/generated/app_localizations.dart';
import '../../personas/persona_contract.dart' show personaSkinOf;
import '../../ui/ui.dart';
import '../checkin/captured_photo.dart';
import '../checkin/checkin_controller.dart' show checkinJourneyProvider;
import '../checkin/checkin_drafts.dart';
import '../checkin/l10n/generated/checkin_localizations.dart';
import '../checkin/photo_compressor.dart' show draftFilesProvider;
import '../journeys/data/journeys_providers.dart';
import '../profile/profile_providers.dart' show profileGateStatusProvider;
import 'camera_providers.dart';
import 'camera_session.dart';
import 'capture_journey_data.dart';
import 'capture_overlays.dart';
import 'capture_services.dart';
import 'journey_picker_sheet.dart';
import 'l10n/generated/camera_localizations.dart';
import 'widgets/camera_panels.dart';
import 'widgets/camera_top_bar.dart';
import 'widgets/journey_picker_strip.dart';
import 'widgets/viewfinder_extras.dart';

enum _Phase { idle, prePrompt, starting, ready, failure }

/// `/capture`: the app's start screen (FR-C1), laid out like the Figma V2
/// camera (`routes.tsx` `CameraScreen`, SDS §8.8, design-v2 bugs.md A1) and
/// the 2026-11-20 camera redesign: a top bar with the journey chip
/// ("Name · Day N") and the tools (flash FR-C2, grid, ghost guide for the
/// quiet persona), a large 3:4 viewfinder inset by 8dp (streak chip, status
/// pill, persona guides), one controls row (library, journey strip FR-C3,
/// lens switch), then the dark camera dock with the hero shutter. One shared
/// camera for all personas: the persona only changes the accent. Pieces live
/// in `widgets/` and `capture_journey_data.dart`. Transient state ("Flash:
/// auto", capture failed) shows in a status pill inside the preview, never in
/// a toast (it covered the shutter).
/// The OS permission is requested in context after a friendly pre-prompt; a
/// denied state links to Settings.
///
/// Performance (NFR-1): the camera starts from `didChangeDependencies` of the
/// first build, in parallel with the journey stream; nothing else heavy runs
/// on the first frame. It is released whenever the screen is not visible
/// (other tab, `/checkin` on top: `TickerMode` off) or the app is hidden.
/// Switching journeys keeps the session unless a shot must be abandoned.
class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({this.initialJourneyId, this.onCancel, super.key});

  /// Query parameter of `/capture` that preselects a journey.
  static const journeyIdParam = 'journeyId';

  /// Journey to preselect (from [journeyIdParam]); wins over the remembered
  /// `camera.lastJourneyId` when it is still active.
  final String? initialJourneyId;

  /// Pops a camera opened above a day viewer.
  final VoidCallback? onCancel;

  /// Kept for test/app/{router,accessibility}_test.dart, which locate the
  /// capture tab by the A3 placeholder key.
  static const screenKey = ValueKey('placeholder-camera');

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  CameraSession? _session;
  _Phase _phase = _Phase.idle;
  CameraFailure? _failure;
  FlashSetting _flash = FlashSetting.off;
  bool _front = false;
  bool _pickingPhoto = false;
  ({String journeyId, Timer deadline})? _pendingCapture;
  bool _galleryFailed = false;
  bool _switchingLens = false;
  bool get _busy => _pendingCapture != null || _pickingPhoto || _switchingLens;
  bool _grid = false;

  /// Quiet persona: the day-1 ghost silhouette guide.
  bool _ghost = true;

  // Status pill inside the preview (replaces the toast).
  String _statusMessage = '';
  String? _statusGlyph;
  UiCameraStatusTone _statusTone = UiCameraStatusTone.neutral;
  bool _statusVisible = false;
  Timer? _statusTimer;

  bool _visible = false;
  bool _appVisible = true;

  bool _settingsOpenFailed = false;
  bool _noJourneys = false;

  /// Bumped whenever the camera is stopped so a start that finishes late
  /// releases the camera instead of showing it.
  int _generation = 0;

  String? _selectedJourneyId;
  int _journeyDirection = 1;
  String? _lastCaptureHeroKey;

  /// Shutter flash (Rank #1 Phase 1a): 30ms attack -> 140ms ease-out decay
  /// (170ms total), peaking at 0.88 opacity in warm cream [UiCamera.ink].
  static const Duration _kShutterFlashDuration = Duration(milliseconds: 170);

  late final AnimationController _flashCtrl = AnimationController(
    vsync: this,
    duration: _kShutterFlashDuration,
  );
  late final Animation<double> _flashOpacity = TweenSequence<double>([
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 0.0,
        end: 0.88,
      ).chain(CurveTween(curve: UiCurves.easeOutStrong)),
      weight: 30,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 0.88,
        end: 0.0,
      ).chain(CurveTween(curve: UiCurves.easeOutStrong)),
      weight: 140,
    ),
  ]).animate(_flashCtrl);

  /// Lens flip frosted scrim (Rank #14 item 3): 220ms total (110ms in / 110ms out)
  /// with `ImageFilter.blur(sigmaX: 10, sigmaY: 10)`.
  late final AnimationController _lensFlipCtrl = AnimationController(
    vsync: this,
    duration: UiMotion.press,
    reverseDuration: UiMotion.press,
  )..addStatusListener(_onLensFlipStatus);
  late final CurvedAnimation _lensFlipCurved = CurvedAnimation(
    parent: _lensFlipCtrl,
    curve: UiCurves.easeInOutStrong,
    reverseCurve: UiCurves.easeInOutStrong,
  );

  void _onLensFlipStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && !_switchingLens) {
      _lensFlipCtrl.reverse();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(profileGateStatusProvider, (_, status) {
      if (status == ProfileGateStatus.ready && _visible) {
        unawaited(_restoreLibraryPick());
      }
    });
    final asked =
        ref
            .read(sharedPreferencesProvider)
            .getBool(CameraPrefs.permissionAsked) ??
        false;
    if (!asked) _phase = _Phase.prePrompt;
    _selectedJourneyId =
        widget.initialJourneyId ?? ref.read(activeJourneyIdProvider);
    final initial = widget.initialJourneyId;
    if (initial != null) _rememberJourney(initial);
    ref.listenManual<AsyncValue<List<Journey>>>(captureJourneysProvider, (
      _,
      next,
    ) {
      final empty = next.hasValue && next.requireValue.isEmpty;
      if (empty != _noJourneys) {
        _noJourneys = empty;
        _sync();
      }
      if (next.hasValue) {
        _abandonOtherJourneyCapture(_selectedJourney(next.requireValue)?.id);
      }
    }, fireImmediately: true);
  }

  @override
  void didUpdateWidget(CaptureScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = widget.initialJourneyId;
    if (id != null &&
        (id != oldWidget.initialJourneyId || id != _selectedJourneyId)) {
      _setSelectedJourney(id);
      _rememberJourney(id);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible != _visible) {
      _visible = visible;
      _sync();
      if (visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _visible) unawaited(_restoreLibraryPick());
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` also fires for the OS permission dialog and the app
    // switcher; only release the camera once the app is really hidden.
    switch (state) {
      case AppLifecycleState.resumed:
        final wasHidden = !_appVisible;
        _appVisible = true;
        if (wasHidden && _showingCameraPermission) {
          unawaited(_refreshCameraPermission());
        }
        _sync();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _appVisible = false;
        _sync();
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _endCapture();
    _flashCtrl.dispose();
    _lensFlipCtrl.removeStatusListener(_onLensFlipStatus);
    _lensFlipCurved.dispose();
    _lensFlipCtrl.dispose();
    _generation++;
    unawaited(_session?.stop());
    super.dispose();
  }

  bool get _wantCamera => _visible && _appVisible && !_noJourneys;

  /// Starts or stops the camera to match visibility and state.
  void _sync() {
    if (!mounted) return;
    if (_wantCamera) {
      // A microtask, not a post-frame callback: runs right after the current
      // (first) frame's synchronous work, so the camera opens without waiting
      // a frame but never calls setState during build.
      if (_phase == _Phase.idle) scheduleMicrotask(_startIfWanted);
    } else if (_phase == _Phase.starting || _phase == _Phase.ready) {
      _stop();
    }
  }

  void _startIfWanted() {
    if (mounted && _wantCamera && _phase == _Phase.idle) unawaited(_start());
  }

  void _stop({CameraFailure? failure}) {
    _generation++;
    _endCapture();
    final s = _session;
    if (s != null) unawaited(s.stop());
    _failure = failure;
    _phase = failure == null ? _Phase.idle : _Phase.failure;
    // May run from didChangeDependencies (tab hidden): rebuild afterwards.
    scheduleMicrotask(() {
      if (mounted) setState(() {});
    });
  }

  Future<void> _start() async {
    final gen = ++_generation;
    final session = _session ??= ref.read(cameraSessionFactoryProvider)();
    // Read before the await: `ref` is unusable once the screen unmounts.
    final prefs = ref.read(sharedPreferencesProvider);
    setState(() {
      _phase = _Phase.starting;
      _settingsOpenFailed = false;
      _failure = null;
    });
    try {
      await session.start(front: _front);
      if (session.hasFlash) {
        try {
          await session.setFlash(_flash);
        } on Object {
          // Flash is best-effort; the preview still works.
        }
      }
      if (!mounted || gen != _generation) {
        // Superseded while starting. Unless a newer start owns the camera,
        // release it (the session also drops a start stopped mid-way).
        if (!mounted || !_wantCamera || _phase == _Phase.idle) {
          await session.stop();
        }
        return;
      }
      setState(() => _phase = _Phase.ready);
    } on CameraStartException catch (e) {
      debugPrint('camera: start failed: ${e.failure.name} ${e.detail ?? ''}');
      if (!mounted || gen != _generation) return;
      setState(() {
        _phase = _Phase.failure;
        _failure = e.failure;
      });
    } on Object catch (e) {
      // Not a CameraException (a platform or state error): still end in the
      // failure state with a retry instead of an endless "starting".
      debugPrint('camera: start failed unexpectedly: $e');
      if (!mounted || gen != _generation) return;
      setState(() {
        _phase = _Phase.failure;
        _failure = CameraFailure.failed;
      });
    } finally {
      // The start reached the OS permission prompt, so it was asked even if
      // the user left the screen meanwhile (prefs were read before the
      // await: `ref` is unusable once unmounted).
      unawaited(prefs.setBool(CameraPrefs.permissionAsked, true));
    }
  }

  void _acceptPrePrompt() {
    setState(() => _phase = _Phase.idle);
    _sync();
  }

  void _retry() {
    setState(() => _phase = _Phase.idle);
    _sync();
  }

  bool get _showingCameraPermission =>
      _phase == _Phase.prePrompt ||
      (_phase == _Phase.failure &&
          (_failure == CameraFailure.permissionDenied ||
              _failure == CameraFailure.permissionDeniedPermanently ||
              _failure == CameraFailure.restricted));

  Future<void> _refreshCameraPermission() async {
    final gen = ++_generation;
    final access = await ref.read(appSettingsOpenerProvider).cameraAccess();
    if (!mounted ||
        gen != _generation ||
        !_appVisible ||
        !_showingCameraPermission ||
        access == null) {
      return;
    }
    final CameraFailure failure;
    switch (access) {
      case CameraAccess.granted:
        _retry();
        return;
      case CameraAccess.notDetermined:
        if (_phase != _Phase.prePrompt) {
          setState(() {
            _phase = _Phase.prePrompt;
            _failure = null;
          });
        }
        return;
      case CameraAccess.denied:
        // Preserve Retry after a first denial. An existing iOS denial
        // discovered from Settings can only be changed there.
        if (_failure == CameraFailure.permissionDenied) return;
        failure = CameraFailure.permissionDeniedPermanently;
      case CameraAccess.restricted:
        failure = CameraFailure.restricted;
    }
    if (_failure == failure) return;
    setState(() {
      _phase = _Phase.failure;
      _failure = failure;
      _settingsOpenFailed = false;
    });
  }

  Future<void> _openSettings() async {
    final opened = await ref.read(appSettingsOpenerProvider).open();
    if (mounted && !opened) setState(() => _settingsOpenFailed = true);
  }

  /// Shows [message] in the status pill for 1.2s (1.5s under Reduce Motion)
  /// The message is also announced to screen readers.
  void _showStatus(String message, {String? glyph, bool danger = false}) {
    if (!mounted) return;
    _statusTimer?.cancel();
    final hold = UiMotion.reduced(context)
        ? const Duration(milliseconds: 1500)
        : const Duration(milliseconds: 1200);
    setState(() {
      _statusMessage = message;
      _statusGlyph = glyph;
      _statusTone = danger
          ? UiCameraStatusTone.danger
          : UiCameraStatusTone.neutral;
      _statusVisible = true;
    });
    // Announced through the service, not a live region (which can steal
    // VoiceOver focus), and on every call so an identical repeat within the
    // hold is read again.
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        Directionality.of(context),
      ),
    );
    _statusTimer = Timer(hold, () {
      if (mounted) setState(() => _statusVisible = false);
    });
  }

  static String _flashGlyph(FlashSetting f) => switch (f) {
    FlashSetting.off => 'flash-off',
    FlashSetting.auto => 'flash-auto',
    FlashSetting.on => 'lightning',
  };

  Future<void> _toggleFlash() async {
    final next = FlashSetting.values[(_flash.index + 1) % 3];
    final l10n = CameraL10n.of(context);
    setState(() => _flash = next);
    unawaited(UiHaptics.selection());
    try {
      await _session?.setFlash(next);
      _showStatus(switch (next) {
        FlashSetting.off => l10n.camera_flashOff,
        FlashSetting.auto => l10n.camera_flashAuto,
        FlashSetting.on => l10n.camera_flashOn,
      }, glyph: _flashGlyph(next));
    } on Object {
      // The lens refused the mode (no flash unit): say so, back to off.
      if (!mounted) return;
      setState(() => _flash = FlashSetting.off);
      _showStatus(l10n.camera_flashUnavailable, glyph: 'flash-off');
    }
  }

  bool _ghostFor(String? journeyId) {
    if (journeyId == null) return _ghost;
    return ref
            .read(sharedPreferencesProvider)
            .getBool(journeyGhostGuidePrefKey(journeyId)) ??
        _ghost;
  }

  void _toggleGhost(String? journeyId) {
    final l10n = CameraL10n.of(context);
    unawaited(UiHaptics.selection());
    final next = !_ghostFor(journeyId);
    setState(() => _ghost = next);
    if (journeyId != null) {
      unawaited(
        ref
            .read(sharedPreferencesProvider)
            .setBool(journeyGhostGuidePrefKey(journeyId), next),
      );
    }
    _showStatus(
      next ? l10n.camera_ghostOn : l10n.camera_ghostOff,
      glyph: next ? 'eye' : 'eye-off',
    );
  }

  Future<void> _switchLens() async {
    final s = _session;
    if (s == null || !s.canSwitch || _busy) return;
    unawaited(UiHaptics.selection());
    final reduced = UiMotion.reduced(context);
    final gen = ++_generation;
    setState(() {
      _switchingLens = true;
      _phase = _Phase.starting;
    });
    if (!reduced) {
      _lensFlipCtrl.forward(from: 0.0);
    }
    try {
      await s.switchLens();
      _front = s.isFront;
      if (s.hasFlash) await s.setFlash(_flash);
      if (mounted && gen == _generation) {
        setState(() => _phase = _Phase.ready);
      }
    } on CameraStartException catch (e) {
      if (mounted && gen == _generation) {
        setState(() {
          _phase = _Phase.failure;
          _failure = e.failure;
        });
      }
    } on Object catch (e) {
      debugPrint('camera: switch lens failed unexpectedly: $e');
      if (mounted && gen == _generation) {
        setState(() {
          _phase = _Phase.failure;
          _failure = CameraFailure.failed;
        });
      }
    } finally {
      if (mounted) {
        if (_lensFlipCtrl.status == AnimationStatus.completed) {
          _lensFlipCtrl.reverse();
        }
        setState(() => _switchingLens = false);
      }
    }
  }

  void _setSelectedJourney(String id) {
    _selectedJourneyId = id;
    _abandonOtherJourneyCapture(id);
  }

  void _abandonOtherJourneyCapture(String? id) {
    final shot = _pendingCapture;
    if (shot == null || shot.journeyId == id) return;
    _stop();
    _sync();
  }

  void _selectJourney(String id, {List<Journey>? list, int? direction}) {
    var nextDir = direction;
    if (nextDir == null && list != null && _selectedJourneyId != null) {
      final oldIdx = list.indexWhere((j) => j.id == _selectedJourneyId);
      final newIdx = list.indexWhere((j) => j.id == id);
      if (oldIdx != -1 && newIdx != -1 && oldIdx != newIdx) {
        nextDir = newIdx > oldIdx ? 1 : -1;
      }
    }
    setState(() {
      if (nextDir != null) _journeyDirection = nextDir;
      _setSelectedJourney(id);
    });
    _rememberJourney(id);
    if (widget.initialJourneyId != null && id != widget.initialJourneyId) {
      final router = GoRouter.maybeOf(context);
      if (widget.onCancel == null) {
        router?.go(AppRoutes.capture);
      } else {
        router?.replace<void>(AppRoutes.captureReply(id));
      }
    }
  }

  /// Swipe on the viewfinder: moves to the next/previous journey in the chip
  /// order.
  void _nextJourney(
    List<Journey> list,
    Journey? selected, {
    int direction = 1,
  }) {
    if (list.length < 2) return;
    final i = list.indexWhere((j) => j.id == selected?.id);
    unawaited(UiHaptics.selection());
    final step = direction >= 0 ? 1 : -1;
    _selectJourney(
      list[(i + step + list.length) % list.length].id,
      direction: step,
    );
  }

  /// Makes [id] the active journey, which also themes the app with its
  /// persona (F2). Deferred: a provider must not change during a widget
  /// lifecycle callback.
  void _rememberJourney(String id) {
    scheduleMicrotask(() {
      if (!mounted) return;
      unawaited(ref.read(activeJourneyIdProvider.notifier).select(id));
    });
  }

  double? _latestMetric(String journeyId) {
    final checkIns = ref.read(myCheckInsProvider(journeyId)).value;
    final fromCheckIn = checkIns
        ?.where((c) => c.metricValue != null)
        .fold<CheckIn?>(
          null,
          (prev, c) => prev == null || !c.capturedAt.isBefore(prev.capturedAt)
              ? c
              : prev,
        )
        ?.metricValue;
    if (fromCheckIn != null) return fromCheckIn;
    return ref
        .read(sharedPreferencesProvider)
        .getDouble(journeyStartingWeightPrefKey(journeyId));
  }

  void _endCapture() {
    _pendingCapture?.deadline.cancel();
    _pendingCapture = null;
  }

  Future<void> _capture(Journey journey) async {
    final s = _session;
    if (_busy || s == null || _phase != _Phase.ready) return;
    final gen = _generation;
    final route = ModalRoute.of(context);
    final router = GoRouter.maybeOf(context);
    final origin = router?.state.uri;
    final drafts = ref.read(checkinDraftsProvider);
    final files = ref.read(draftFilesProvider);
    bool ownsCapture() =>
        mounted &&
        gen == _generation &&
        _wantCamera &&
        route?.isCurrent != false &&
        router?.state.uri == origin &&
        identical(drafts, ref.read(checkinDraftsProvider));

    // A native future cannot be cancelled. Stop its controller on timeout,
    // but keep observing the result so a late photo can be discarded.
    final deadline = Timer(cameraCaptureTimeout, () {
      final report = ownsCapture();
      _stop(failure: report ? CameraFailure.captureTimedOut : null);
      if (!report) _sync();
    });
    final reduced = UiMotion.reduced(context);
    setState(
      () => _pendingCapture = (journeyId: journey.id, deadline: deadline),
    );
    unawaited(UiHaptics.shutterMedium());
    if (!reduced) {
      _flashCtrl.forward(from: 0.0);
    } else {
      _flashCtrl.value = 0.0;
    }
    final capturedAt = clock.now().toUtc();
    final frontCamera = s.isFront;
    final String capturedPath;
    try {
      // Some devices drop the flash mode after a lens or lifecycle restart:
      // apply the chosen one again right before the shot.
      if (s.hasFlash) {
        try {
          await s.setFlash(_flash);
        } on Object {
          // Best effort; the photo is still taken.
        }
        if (!ownsCapture()) return;
      }
      final raw = await s.takePicture();
      if (!ownsCapture()) {
        unawaited(files.discard([raw]));
        return;
      }
      capturedPath = await drafts.retainPhoto(raw);
      if (!ownsCapture()) {
        unawaited(files.discard([capturedPath]));
        return;
      }
    } on Object catch (error) {
      if (!mounted || !ownsCapture()) return;
      if (error is! CameraStartException && error is! FileSystemException) {
        rethrow;
      }
      _showStatus(
        CameraL10n.of(context).camera_captureFailed,
        glyph: 'error',
        danger: true,
      );
      return;
    } finally {
      // Never held across the navigation below: /checkin may leave through
      // pop-then-push or `go`, and the shutter must work when we are back.
      // The flash overlay fades out on its own controller.
      if (mounted && gen == _generation) setState(_endCapture);
    }
    _lastCaptureHeroKey = capturedPath;
    unawaited(
      _openCheckin(
        CapturedPhoto(
          journeyId: journey.id,
          path: capturedPath,
          frontCamera: frontCamera,
          capturedAt: capturedAt,
          initialMetricValue: _latestMetric(journey.id),
        ),
      ),
    );
  }

  Future<void> _pickFromLibrary(Journey journey) async {
    if (_busy) return;
    setState(() {
      _pickingPhoto = true;
      _galleryFailed = false;
    });
    final String? path;
    final recovery = ref.read(galleryRecoveryProvider);
    final session = recovery.session;
    final picker = ref.read(galleryPickerProvider);
    try {
      path = await recovery.pick(
        GalleryPurpose.checkin,
        () async => mounted && _visible ? picker.pickPhoto() : null,
        journeyId: journey.id,
      );
    } on Object {
      if (mounted) {
        setState(() {
          _pickingPhoto = false;
          _galleryFailed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    if (path == null || recovery.session != session) {
      setState(() => _pickingPhoto = false);
      return;
    }
    try {
      await _continueLibraryPick(session, journey.id, path);
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<void> _restoreLibraryPick() async {
    final recovery = ref.read(galleryRecoveryProvider);
    await recovery.ready;
    if (!mounted ||
        !_visible ||
        _busy ||
        ref.read(profileGateStatusProvider) != ProfileGateStatus.ready) {
      return;
    }
    final recovered = recovery.take(forImport: false);
    if (recovered == null) return;
    setState(() => _pickingPhoto = true);
    try {
      await _continueLibraryPick(
        recovered.session,
        recovered.journeyId,
        recovered.files.firstOrNull?.path,
      );
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<void> _continueLibraryPick(
    GallerySession session,
    String? journeyId,
    String? path,
  ) async {
    final recovery = ref.read(galleryRecoveryProvider);
    var eligible = false;
    if (journeyId != null && path != null) {
      try {
        final active = await ref.read(captureJourneysProvider.future);
        eligible = active.any((j) => j.id == journeyId);
      } on Object {
        // Without current membership and an active journey, ask for a new pick.
      }
    }
    if (!mounted || !_visible || recovery.session != session) return;
    if (eligible && journeyId != null && path != null) {
      setState(() => _lastCaptureHeroKey = path);
      await _openCheckin(
        CapturedPhoto(
          journeyId: journeyId,
          path: path,
          capturedAt: clock.now().toUtc(),
          fromLibrary: true,
          libraryOwner: session.owner,
          initialMetricValue: _latestMetric(journeyId),
        ),
      );
      return;
    }
    final l10n = CameraL10n.of(context);
    final choose = await showUiConfirmSheet(
      context: context,
      title: l10n.camera_recoveryTitle,
      message: l10n.camera_recoveryMessage,
      confirmLabel: l10n.camera_journeyPicker,
      cancelLabel: AppLocalizations.of(context).common_close,
    );
    if (choose && mounted && recovery.session == session) {
      context.go(AppRoutes.journeys);
    }
  }

  Future<void> _openCheckin(CapturedPhoto photo) {
    unawaited(
      ref.read(activeJourneyIdProvider.notifier).select(photo.journeyId),
    );
    return context.push<void>(AppRoutes.checkin, extra: photo);
  }

  void _goTab(int index) {
    unawaited(UiHaptics.selection());
    // In the shell keep each tab's own stack (a journey opened from the
    // Journeys tab is still there); standalone, go to the tab root.
    final shell = StatefulNavigationShell.maybeOf(context);
    if (shell != null) {
      shell.goBranch(index);
    } else {
      context.go(switch (index) {
        AppDock.journeysIndex => AppRoutes.journeys,
        AppDock.activityIndex => AppRoutes.inbox,
        AppDock.profileIndex => AppRoutes.profile,
        _ => AppRoutes.groups,
      });
    }
  }

  /// "All journeys" sheet (search, pinned / not shot / shot sections).
  /// Opened from the name chip and from the "All (N)" disc.
  Future<void> _openPicker(List<Journey> active, Journey? selected) async {
    var all = active;
    var shot = const <String>{};
    try {
      all = await ref.read(capturePickerJourneysProvider.future);
      shot = await ref.read(captureShotTodayProvider.future);
    } on Object {
      // Sections are a nicety: fall back to the active list.
    }
    if (!mounted) return;
    final id = await showJourneyPickerSheet(
      context,
      journeys: all,
      selectedId: selected?.id,
      shotTodayIds: shot,
      pinnedIds: ref.read(pinnedJourneyIdsProvider).value ?? const <String>{},
    );
    // Ended journeys cannot take a check-in: not selectable.
    if (id != null && active.any((j) => j.id == id)) _selectJourney(id);
  }

  Journey? _selectedJourney(List<Journey> list) {
    final requested = widget.initialJourneyId;
    // A stale link can outlive its journey. Keep capture disabled until
    // that journey is available or the user chooses another one.
    return requested != null && requested == _selectedJourneyId
        ? list.where((journey) => journey.id == requested).firstOrNull
        : pickInitialJourney(list, _selectedJourneyId);
  }

  @override
  Widget build(BuildContext context) {
    final journeys = ref.watch(captureJourneysProvider);
    // The Hub (or another tab) may pick a journey: follow it without
    // touching the camera.
    ref.listen<String?>(activeJourneyIdProvider, (_, next) {
      if (next != null && next != _selectedJourneyId) {
        setState(() => _setSelectedJourney(next));
      }
    });
    final list = journeys.value ?? const <Journey>[];
    final selected = _selectedJourney(list);
    if (selected != null) {
      // Keep the selected journey provider warm so pushing /checkin mounts
      // CheckinScreen with AsyncData on frame 0 (no 1-frame spinner flash and
      // immediate shared-element UiHero flight).
      ref.watch(checkinJourneyProvider(selected.id));
    }
    final style = selected == null
        ? null
        : uiStyleForSkin(personaSkinOf(selected));

    // Camera chrome is always dark: the kit widgets read the dark palette.
    return Theme(
      data: OurneyTheme.build(
        Brightness.dark,
        selected == null ? null : personaSkinOf(selected),
      ),
      child: Scaffold(
        key: CaptureScreen.screenKey,
        backgroundColor: UiCamera.bg,
        appBar: widget.onCancel == null
            ? null
            : AppBar(
                backgroundColor: UiCamera.bg,
                toolbarHeight: UiSize.tap,
                leading: UiIconButton(
                  label: AppLocalizations.of(context).common_cancel,
                  glyph: const OurneyIcon(name: 'close', color: UiCamera.ink),
                  onPressed: widget.onCancel,
                ),
              ),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: UiSpace.maxContent(MediaQuery.sizeOf(context).width),
              ),
              child: journeys.hasValue && list.isEmpty
                  ? _buildEmpty(context)
                  : _buildCamera(context, journeys, list, selected, style),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final l10n = CameraL10n.of(context);
    return Column(
      children: [
        Expanded(
          child: UiFillScroll(
            child: UiEmptyState(
              key: const ValueKey('capture-no-journeys'),
              glyph: const OurneyIcon(name: 'flag', size: 30),
              title: l10n.camera_noJourneyTitle,
              body: l10n.camera_noJourneyMessage,
              actionLabel: l10n.camera_noJourneyAction,
              onAction: () => context.go(AppRoutes.journeyNew),
            ),
          ),
        ),
        _dock(context, null, null),
      ],
    );
  }

  Widget _dock(BuildContext context, Journey? journey, UiJourneyStyle? style) {
    final l10n = CameraL10n.of(context);
    final drafts = ref.watch(checkinDraftsProvider);
    return AppDock(
      currentIndex: AppDock.captureIndex,
      onSelect: _goTab,
      shutter: KeyedSubtree(
        key: const ValueKey('dock-hero-shutter'),
        child: ListenableBuilder(
          listenable: drafts,
          builder: (context, _) {
            final draft = journey == null ? null : drafts.photoFor(journey.id);
            final ready =
                journey != null && (_phase == _Phase.ready || draft != null);
            return UiShutter(
              key: const ValueKey('capture-shutter'),
              label: journey == null
                  ? l10n.camera_shutter
                  : draft == null
                  ? l10n.camera_shutterFor(journey.title)
                  : CheckinL10n.of(context).checkin_resumeDraft(journey.title),
              accent: style?.accent,
              onAccent: style?.onAccent,
              onPressed: !ready || _busy
                  ? null
                  : draft == null
                  ? () => _capture(journey)
                  : () => _openCheckin(draft),
              dimmed: !ready,
            );
          },
        ),
      ),
    );
  }

  /// Flash, framing grid and (quiet persona) the ghost guide. The lens switch
  /// lives in the controls row, opposite the library.
  List<Widget> _tools(
    BuildContext context,
    Journey? journey,
    UiJourneyStyle? style,
  ) {
    if (_phase != _Phase.ready) return const <Widget>[];
    final l10n = CameraL10n.of(context);
    final session = _session;
    final hasFlash = session?.hasFlash ?? false;
    // The state is carried by the glyph shape (slashed bolt, bolt with an A,
    // filled accent disc), not by colour alone.
    final (flashEmphasis, flashLabel) = switch (_flash) {
      FlashSetting.off => (UiCameraToolEmphasis.none, l10n.camera_flashOff),
      FlashSetting.auto => (
        UiCameraToolEmphasis.outline,
        l10n.camera_flashAuto,
      ),
      FlashSetting.on => (UiCameraToolEmphasis.filled, l10n.camera_flashOn),
    };
    final quiet =
        journey != null &&
        personaSkinOf(journey) == PersonaSkinId.quietTransformer &&
        journey.templateId != TemplateId.weightLoss;
    final ghostOn = _ghostFor(journey?.id);
    return [
      if (quiet)
        Tooltip(
          message: ghostOn ? l10n.camera_ghostOn : l10n.camera_ghostOff,
          child: UiCameraTool(
            key: const ValueKey('capture-ghost'),
            glyph: ghostOn ? 'eye' : 'eye-off',
            label: ghostOn ? l10n.camera_ghostOn : l10n.camera_ghostOff,
            emphasis: ghostOn
                ? UiCameraToolEmphasis.filled
                : UiCameraToolEmphasis.none,
            accent: style?.accent,
            onAccent: style?.onAccent,
            onPressed: () => _toggleGhost(journey.id),
          ),
        ),
      if (hasFlash)
        KeyedSubtree(
          key: const ValueKey('capture-flash'),
          child: Tooltip(
            message: flashLabel,
            child: UiCameraTool(
              glyph: _flashGlyph(_flash),
              label: flashLabel,
              emphasis: flashEmphasis,
              accent: style?.accent,
              onAccent: style?.onAccent,
              onPressed: _toggleFlash,
            ),
          ),
        ),
      Tooltip(
        message: l10n.camera_grid,
        child: UiCameraTool(
          key: const ValueKey('capture-grid'),
          glyph: 'grid',
          label: l10n.camera_grid,
          emphasis: _grid
              ? UiCameraToolEmphasis.filled
              : UiCameraToolEmphasis.none,
          accent: style?.accent,
          onAccent: style?.onAccent,
          onPressed: () {
            unawaited(UiHaptics.selection());
            setState(() => _grid = !_grid);
          },
        ),
      ),
    ];
  }

  /// Camera layout: top bar (journey chip + tools), the viewfinder, one
  /// controls row (library, journey strip, lens switch), then the camera dock
  /// with the hero shutter.
  Widget _buildCamera(
    BuildContext context,
    AsyncValue<List<Journey>> journeys,
    List<Journey> list,
    Journey? selected,
    UiJourneyStyle? style,
  ) {
    final l10n = CameraL10n.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final gutter = UiSpace.gutter(width);
    final data = selected == null ? null : CaptureJourneyData(ref, selected);
    final pinned =
        ref.watch(pinnedJourneyIdsProvider).value ?? const <String>{};
    final shot = {
      ...?ref.watch(captureShotTodayProvider).value,
      if (data != null && data.today.isNotEmpty) selected!.id,
    };
    final session = _session;
    final canSwitch =
        (_phase == _Phase.ready || _phase == _Phase.starting) &&
        (session?.canSwitch ?? false) &&
        !_busy;
    return Column(
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: gutter, end: UiSpace.xs),
          child: CameraTopBar(
            journeys: journeys,
            selected: selected,
            chipLabel: selected == null || data == null
                ? null
                : l10n.camera_chipDay(selected.title, data.progress.dayNumber),
            accent: style?.accent,
            direction: _journeyDirection,
            onOpenPicker: () => _openPicker(list, selected),
            onRetry: () => ref.invalidate(captureJourneysProvider),
            tools: _tools(context, selected, style),
          ),
        ),
        const SizedBox(height: UiSpace.sm),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: UiSpace.sm),
            child: _buildViewfinder(context, list, selected, data),
          ),
        ),
        const SizedBox(height: UiSpace.sm),
        if (_galleryFailed && selected != null)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n.camera_galleryFailed,
                      style: UiText.body(color: UiCamera.ink),
                    ),
                  ),
                ),
                UiButton.ghost(
                  key: const ValueKey('capture-gallery-retry'),
                  label: AppLocalizations.of(context).common_retry,
                  onPressed: _busy ? null : () => _pickFromLibrary(selected),
                  expand: false,
                ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: SizedBox(
            height: list.length < 2
                ? 56
                : math.max(56, journeyStripHeight(context, journeys: list)),
            child: Row(
              children: [
                SizedBox(
                  height: 56,
                  child: Tooltip(
                    message: l10n.camera_gallery,
                    child: UiLibraryThumb(
                      key: const ValueKey('capture-gallery'),
                      label: l10n.camera_gallery,
                      onPressed: selected == null || _busy
                          ? null
                          : () => _pickFromLibrary(selected),
                    ),
                  ),
                ),
                const SizedBox(width: UiSpace.xs),
                Expanded(
                  child: list.length < 2
                      ? const SizedBox(height: UiSize.tap)
                      : JourneyPickerStrip(
                          journeys: journeyStripOrder(list, pinnedIds: pinned),
                          selectedId: selected?.id,
                          now: clock.now().toUtc(),
                          accent: style?.accent,
                          pinnedIds: pinned,
                          shotTodayIds: shot,
                          onSelect: (id) {
                            if (id == selected?.id) return;
                            unawaited(UiHaptics.selection());
                            _selectJourney(id, list: list);
                          },
                          onOpenAll: () => _openPicker(list, selected),
                        ),
                ),
                const SizedBox(width: UiSpace.xs),
                Tooltip(
                  message: l10n.camera_switchLens,
                  child: UiCameraTool(
                    key: const ValueKey('capture-switch'),
                    glyph: 'switch-camera',
                    label: l10n.camera_switchLens,
                    onPressed: canSwitch ? _switchLens : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        _dock(context, selected, style),
      ],
    );
  }

  Widget _buildViewfinder(
    BuildContext context,
    List<Journey> list,
    Journey? journey,
    CaptureJourneyData? data,
  ) {
    final l10n = CameraL10n.of(context);
    final session = _session;
    final ready = _phase == _Phase.ready;
    final Widget content = switch (_phase) {
      _Phase.ready when session != null => KeyedSubtree(
        key: const ValueKey('capture-preview'),
        child: session.buildPreview(),
      ),
      _Phase.starting when _switchingLens && session != null =>
        const ColoredBox(color: UiCamera.bg),
      _Phase.prePrompt => CameraPrePrompt(onAccept: _acceptPrePrompt),
      _Phase.failure => CameraFailurePanel(
        failure: _failure ?? CameraFailure.failed,
        settingsSupported: ref.read(appSettingsOpenerProvider).supported,
        settingsOpenFailed: _settingsOpenFailed,
        onOpenSettings: _openSettings,
        onRetry: _retry,
      ),
      _ => Center(
        child: Semantics(
          label: l10n.camera_starting,
          child: const SizedBox.square(
            dimension: 28,
            child: UiSpinner(strokeWidth: 3),
          ),
        ),
      ),
    };
    final viewfinder = ClipRRect(
      borderRadius: BorderRadius.circular(UiRadius.viewfinder),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: UiCamera.bg, child: content),
          if (_grid && ready) const CameraGrid(),
          if (journey != null && data != null && ready)
            Positioned.fill(
              child: CaptureSkinOverlay(
                key: ValueKey('capture-overlay-${journey.id}'),
                skin: personaSkinOf(journey),
                allowGhost: journey.templateId != TemplateId.weightLoss,
                showGhost: _ghostFor(journey.id),
                partnerPhotoFile: data.partnerPhoto,
              ),
            ),
          if (data != null && journey != null && data.progress.showStreak)
            PositionedDirectional(
              end: 14,
              top: 52,
              child: Semantics(
                label: l10n.camera_streakChip(data.progress.summary.current),
                excludeSemantics: true,
                child: UiGlassChip(
                  key: const ValueKey('capture-streak'),
                  label: '${data.progress.summary.current}',
                  leadingGlyph: 'flame',
                ),
              ),
            ),
          if (ready)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Center(
                child: UiCameraStatusPill(
                  key: const ValueKey('capture-status'),
                  message: _statusMessage,
                  glyph: _statusGlyph,
                  tone: _statusTone,
                  visible: _statusVisible,
                ),
              ),
            ),
          IgnorePointer(
            child: FadeTransition(
              key: const ValueKey('capture-lens-flip-scrim'),
              opacity: _lensFlipCurved,
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: ColoredBox(color: UiCamera.bg.withValues(alpha: 0.72)),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final heroTag = UiHeroTags.capturePhoto(
      _lastCaptureHeroKey ?? journey?.id ?? 'capture',
    );
    final drafts = ref.watch(checkinDraftsProvider);

    return Center(
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() > 250) {
              _nextJourney(list, journey, direction: v < 0 ? 1 : -1);
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              UiHero(
                tag: heroTag,
                borderRadiusBegin: BorderRadius.circular(UiRadius.viewfinder),
                borderRadiusEnd: BorderRadius.circular(UiRadius.card),
                child: viewfinder,
              ),
              if (journey != null)
                ListenableBuilder(
                  listenable: drafts,
                  builder: (context, _) {
                    final draft = drafts.photoFor(journey.id);
                    if (draft == null) return const SizedBox.shrink();
                    final checkinL10n = CheckinL10n.of(context);
                    return Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Center(
                        child: _DraftCue(
                          label: drafts.sessionOnly(journey.id)
                              ? checkinL10n.checkin_draftSaveFailed
                              : checkinL10n.checkin_draftCue,
                          resumeSemantics: checkinL10n.checkin_resumeDraft(
                            journey.title,
                          ),
                          discardLabel: checkinL10n.checkin_discardDraft,
                          onResume: _busy ? null : () => _openCheckin(draft),
                          onDiscard: _busy
                              ? null
                              : () => _confirmDiscard(drafts, draft),
                        ),
                      ),
                    );
                  },
                ),
              IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(UiRadius.viewfinder),
                  child: FadeTransition(
                    key: const ValueKey('capture-shutter-flash'),
                    opacity: _flashOpacity,
                    child: const ColoredBox(color: UiCamera.ink),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDiscard(
    CheckinDrafts drafts,
    CapturedPhoto photo,
  ) async {
    final l10n = CheckinL10n.of(context);
    final confirmed = await showUiConfirmSheet(
      context: context,
      title: l10n.checkin_discardDraft,
      message: l10n.checkin_discardContents,
      confirmLabel: l10n.checkin_discardDraft,
      cancelLabel: l10n.checkin_keepDraft,
      destructive: true,
      confirmKey: const ValueKey('capture-draft-confirm'),
    );
    if (!mounted ||
        !confirmed ||
        !identical(drafts, ref.read(checkinDraftsProvider)) ||
        drafts.photoFor(photo.journeyId) != photo) {
      return;
    }
    try {
      drafts.discard(photo.journeyId);
    } on FileSystemException {
      showUiToast(context, AppLocalizations.of(context).common_errorGeneric);
    }
  }
}

class _DraftCue extends StatelessWidget {
  const _DraftCue({
    required this.label,
    required this.resumeSemantics,
    required this.discardLabel,
    required this.onResume,
    required this.onDiscard,
  });

  final String label;
  final String resumeSemantics;
  final String discardLabel;
  final VoidCallback? onResume;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final dir = Directionality.of(context);
    return Container(
      key: const ValueKey('capture-draft-banner'),
      decoration: BoxDecoration(
        color: const Color(0xD9111114),
        borderRadius: BorderRadius.circular(UiRadius.capsule),
        border: Border.all(color: UiCamera.outline, width: UiBorder.standard),
        boxShadow: const [
          BoxShadow(
            color: UiCamera.shadow,
            offset: Offset(UiShadow.tiny, UiShadow.tiny),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: UiPressable(
              key: const ValueKey('capture-draft-cue'),
              onPressed: onResume,
              semanticLabel: resumeSemantics,
              excludeChildSemantics: true,
              borderRadius: const BorderRadiusDirectional.horizontal(
                start: Radius.circular(UiRadius.capsule),
              ).resolve(dir),
              minSize: const Size(UiSize.tap, UiSize.tap),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 8, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const OurneyIcon(
                      name: 'image',
                      size: 18,
                      flat: true,
                      color: UiCamera.ink,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 13,
                          weight: FontWeight.w700,
                          height: 1.3,
                          color: UiCamera.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(width: 1, height: 24, color: UiCamera.dockBorder),
          Tooltip(
            message: discardLabel,
            child: UiPressable(
              key: const ValueKey('capture-draft-discard'),
              onPressed: onDiscard,
              semanticLabel: discardLabel,
              excludeChildSemantics: true,
              centerChild: true,
              borderRadius: const BorderRadiusDirectional.horizontal(
                end: Radius.circular(UiRadius.capsule),
              ).resolve(dir),
              minSize: const Size(UiSize.tap, UiSize.tap),
              child: const SizedBox.square(
                dimension: UiSize.tap,
                child: Center(
                  child: OurneyIcon(
                    name: 'close',
                    size: 18,
                    flat: true,
                    color: UiCamera.ink,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
