import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart' show Journey;

import '../../app/app_routes.dart';
import '../../app/gallery_recovery.dart';
import '../../app/navigator_keys.dart';
import '../../app/providers.dart';
import '../../app/redirect.dart';
import '../../app/router.dart' show routerProvider;
import '../../ui/ui.dart';
import '../camera/camera_providers.dart';
import '../camera/journey_picker_sheet.dart';
import '../camera/l10n/generated/camera_localizations.dart';
import '../profile/profile_providers.dart' show profileGateStatusProvider;
import '../update/data/update_providers.dart';
import 'captured_photo.dart';
import 'checkin_drafts.dart';
import 'photo_compressor.dart';

/// Enabled only by the opt-in debug entry in main.dart.
class DevImageShareHost extends ConsumerStatefulWidget {
  const DevImageShareHost({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<DevImageShareHost> createState() => _DevImageShareHostState();
}

class _DevImageShareHostState extends ConsumerState<DevImageShareHost>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('ourney/dev_image_share');
  bool _running = false;
  bool _again = false;
  Route<String>? _picker;
  Completer<void>? _initialRoute;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') _schedule();
    });
    ref.listenManual(currentUserIdProvider, (previous, next) {
      if (previous != next) {
        _dismissPicker();
        _wakeInitialRoute();
      }
    });
    _schedule();
  }

  void _dismissPicker() {
    final picker = _picker;
    if (picker != null && picker.isActive) {
      picker.navigator?.removeRoute(picker);
    }
  }

  void _wakeInitialRoute() {
    final waiting = _initialRoute;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  Future<void> _waitForInitialRoute(GoRouter router) async {
    final delegate = router.routerDelegate;
    if (delegate.currentConfiguration.isEmpty) {
      final ready = _initialRoute = Completer<void>();
      void changed() {
        if (delegate.currentConfiguration.isNotEmpty) _wakeInitialRoute();
      }

      delegate.addListener(changed);
      try {
        changed();
        await ready.future;
      } finally {
        delegate.removeListener(changed);
        _initialRoute = null;
      }
    }
    if (mounted && rootNavigatorKey.currentState == null) {
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> _waitForProfile() async {
    if (ref.read(profileGateStatusProvider) != ProfileGateStatus.unknown) {
      return;
    }
    final ready = Completer<void>();
    final watch = ref.listenManual(profileGateStatusProvider, (_, next) {
      if (next != ProfileGateStatus.unknown && !ready.isCompleted) {
        ready.complete();
      }
    });
    try {
      await ready.future.timeout(const Duration(seconds: 11));
      if (mounted) await WidgetsBinding.instance.endOfFrame;
    } finally {
      watch.close();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  void _schedule() {
    if (_running) {
      _again = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_consume());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _wakeInitialRoute();
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  bool _canOpen(GoRouter router, GallerySession session) {
    if (!mounted ||
        session.owner == null ||
        ref.read(galleryRecoveryProvider).session != session ||
        !ref.read(onboardingCompleteProvider) ||
        ref.read(profileGateStatusProvider) != ProfileGateStatus.ready ||
        ref.read(appUpdateWorkPausedProvider) ||
        router.routerDelegate.currentConfiguration.isEmpty) {
      return false;
    }
    final navigator = rootNavigatorKey.currentState;
    if (navigator == null) return false;
    // Returning true for the very first route inspects the top without popping.
    // A dialog or a sheet may be covering a perfectly eligible journey page.
    var pageOnTop = false;
    navigator.popUntil((route) {
      pageOnTop = route is PageRoute;
      return true;
    });
    if (!pageOnTop) return false;
    final uri = router.state.uri;
    if (uri.pathSegments.length == 2 && uri.pathSegments.first == 'journey') {
      return true;
    }
    return const {
      AppRoutes.capture,
      AppRoutes.journeys,
      AppRoutes.inbox,
      AppRoutes.groups,
      AppRoutes.profile,
    }.contains(uri.path);
  }

  Future<void> _consume() async {
    if (_running) return;
    _running = true;
    int? id;
    String? unclaimed;
    DraftFiles? cleanup;
    ProviderSubscription<AsyncValue<List<Journey>>>? journeysWatch;
    try {
      final session = ref.read(galleryRecoveryProvider).session;
      final offer = await _channel.invokeMapMethod<String, Object?>('peek');
      if (offer == null || !mounted) return;
      id = offer['id'] as int;
      final received = DateTime.fromMillisecondsSinceEpoch(
        offer['received'] as int,
        isUtc: true,
      );
      final router = ref.read(routerProvider);
      if (session.owner == null || ref.read(appUpdateWorkPausedProvider)) {
        return;
      }
      await _waitForInitialRoute(router);
      if (!mounted || ref.read(galleryRecoveryProvider).session != session) {
        return;
      }
      await _waitForProfile();
      if (!_canOpen(router, session)) return;
      final drafts = ref.read(checkinDraftsProvider);
      cleanup = ref.read(draftFilesProvider);
      journeysWatch = ref.listenManual(captureJourneysProvider, (_, _) {});
      final journeys = await ref.read(captureJourneysProvider.future);
      if (!_canOpen(router, session)) return;
      final host = rootNavigatorKey.currentState?.overlay?.context;
      if (host == null || !host.mounted) return;
      final choices = journeys
          .where((j) => drafts.photoFor(j.id) == null)
          .toList();
      if (choices.isEmpty) {
        final vi = Localizations.localeOf(host).languageCode == 'vi';
        showUiToast(
          host,
          vi
              ? 'Cần một hành trình đang hoạt động chưa có bản nháp để nhận ảnh.'
              : 'Choose an active journey without an existing draft to receive this image.',
        );
        return;
      }
      final selected = await _choose(host, choices);
      if (selected == null || !_canOpen(router, session)) return;
      if (drafts.photoFor(selected) != null) return;
      unclaimed = await _channel.invokeMethod<String>('read', id);
      if (!_canOpen(router, session)) return;
      if (unclaimed == null) {
        _unavailable();
        return;
      }
      // The editor checkpoints on pause only when its session owns the photo.
      // Copy before opening it, then recheck account, journey and draft below.
      unclaimed = await drafts.retainPhoto(unclaimed);
      if (!_canOpen(router, session)) return;
      final active = await ref.read(captureJourneysProvider.future);
      if (!_canOpen(router, session) ||
          drafts.photoFor(selected) != null ||
          !active.any((j) => j.id == selected)) {
        return;
      }
      final photo = CapturedPhoto(
        journeyId: selected,
        path: unclaimed,
        capturedAt: received,
        fromLibrary: true,
        libraryOwner: session.owner,
      );
      unawaited(ref.read(activeJourneyIdProvider.notifier).select(selected));
      final closed = router.push<void>(AppRoutes.checkin, extra: photo);
      unclaimed = null; // The ordinary library editor takes file ownership.
      await closed;
    } on MissingPluginException {
      // Other platforms and builds without the experimental Android receiver.
    } on Object {
      if (mounted) _unavailable();
    } finally {
      journeysWatch?.close();
      if (unclaimed != null) await cleanup?.discard([unclaimed]);
      if (id != null) {
        try {
          await _channel.invokeMethod<void>('release', id);
        } on PlatformException {
          // The activity may already have ended.
        } on MissingPluginException {
          // No Android engine remains.
        }
      }
      _running = false;
      if (_again && mounted) {
        _again = false;
        _schedule();
      }
    }
  }

  Future<String?> _choose(BuildContext host, List<Journey> choices) async {
    try {
      return await showUiSheet<String>(
        context: host,
        builder: (context) {
          _picker = ModalRoute.of<String>(context);
          return JourneyPickerSheet(
            journeys: choices,
            selectedId: null,
            shotTodayIds: const {},
            pinnedIds: const {},
          );
        },
      );
    } finally {
      _picker = null;
    }
  }

  void _unavailable() {
    final host = rootNavigatorKey.currentState?.overlay?.context;
    if (host != null && host.mounted) {
      showUiToast(host, CameraL10n.of(host).camera_galleryFailed);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
