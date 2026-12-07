import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../ui/ui.dart';
import '../camera/camera_session.dart';
import '../camera/l10n/generated/camera_localizations.dart';
import 'checkin_clock.dart';
import 'l10n/generated/checkin_localizations.dart';
import 'photo_compressor.dart';

typedef RetakeShot = ({String path, DateTime capturedAt, bool frontCamera});

/// A temporary camera inside the editor. It owns the raw shot until the user
/// chooses it, at which point the editor takes responsibility for the file.
class CameraRetake extends ConsumerStatefulWidget {
  const CameraRetake({
    required this.originalPath,
    required this.frontCamera,
    required this.onCancel,
    required this.onError,
    required this.onAccept,
    super.key,
  });

  final String originalPath;
  final bool frontCamera;
  final VoidCallback onCancel;
  final ValueChanged<String> onError;
  final ValueChanged<RetakeShot> onAccept;

  @override
  ConsumerState<CameraRetake> createState() => _CameraRetakeState();
}

class _CameraRetakeState extends ConsumerState<CameraRetake>
    with WidgetsBindingObserver {
  late final _camera = ref.read(cameraSessionFactoryProvider)();
  late final _files = ref.read(draftFilesProvider);
  RetakeShot? _shot;
  late bool _front = widget.frontCamera;
  bool _foreground = true;
  bool _visible = false;
  bool _running = false;
  bool _ready = false;
  Timer? _captureDeadline;
  bool get _shooting => _captureDeadline != null;
  bool _finished = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _syncCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _foreground = state == AppLifecycleState.resumed;
    setState(_syncCamera);
  }

  void _syncCamera() {
    final wanted = _foreground && _visible && _shot == null && !_finished;
    if (_running == wanted) return;
    _clearCapture();
    _running = wanted;
    _ready = false;
    final generation = ++_generation;
    if (wanted) {
      unawaited(_start(generation));
    } else {
      unawaited(_camera.stop());
    }
  }

  Future<void> _start(int generation) async {
    try {
      await _camera.start(front: _front);
      if (mounted && generation == _generation) setState(() => _ready = true);
    } on Object {
      if (mounted && generation == _generation) {
        _fail(CameraL10n.of(context).camera_failedTitle);
      }
    }
  }

  void _switchLens() {
    if (!_ready || _shooting || _finished) return;
    setState(() {
      _front = !_camera.isFront;
      _ready = false;
    });
    unawaited(_start(++_generation));
  }

  void _clearCapture() {
    _captureDeadline?.cancel();
    _captureDeadline = null;
  }

  Future<void> _shoot() async {
    if (!_ready || _shooting || _finished) return;
    final generation = _generation;
    final deadline = Timer(cameraCaptureTimeout, () {
      if (mounted && generation == _generation && !_finished) {
        _fail(CameraL10n.of(context).camera_timeoutTitle);
      }
    });
    setState(() => _captureDeadline = deadline);
    final originalPath = widget.originalPath;
    final files = _files;
    final takenAt = ref.read(checkinClockProvider).nowUtc();
    unawaited(UiHaptics.shutterMedium());
    try {
      final path = await _camera.takePicture();
      if (path == originalPath) {
        if (mounted && generation == _generation && !_finished) _cancel();
        return;
      }
      if (!mounted || generation != _generation || _finished) {
        unawaited(files.discard([path]));
        return;
      }
      setState(() {
        _shot = (path: path, capturedAt: takenAt, frontCamera: _camera.isFront);
        _syncCamera();
      });
    } on Object {
      if (mounted && generation == _generation && !_finished) {
        _fail(CameraL10n.of(context).camera_captureFailed);
      }
    } finally {
      if (mounted && identical(_captureDeadline, deadline)) {
        setState(_clearCapture);
      }
    }
  }

  void _fail(String message) {
    if (_finished) return;
    _finished = true;
    widget.onError(message);
  }

  void _cancel() {
    if (_finished) return;
    _finished = true;
    widget.onCancel();
  }

  void _accept() {
    final shot = _shot;
    if (_finished || shot == null) return;
    _finished = true;
    _shot = null;
    widget.onAccept(shot);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clearCapture();
    ++_generation;
    if (_running) unawaited(_camera.stop());
    if (_shot case final shot?) unawaited(_files.discard([shot.path]));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    final camera = CameraL10n.of(context);
    final l10n = CheckinL10n.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Theme(
        data: OurneyTheme.build(Brightness.dark),
        child: UiScaffold(
          background: UiCamera.bg,
          scroll: false,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  UiIconButton(
                    key: const ValueKey('retake-cancel'),
                    glyph: const OurneyIcon(name: 'close', color: UiCamera.ink),
                    label: AppLocalizations.of(context).common_cancel,
                    onPressed: _cancel,
                  ),
                  if (_ready && _camera.canSwitch)
                    UiCameraTool(
                      key: const ValueKey('retake-switch'),
                      glyph: 'switch-camera',
                      label: camera.camera_switchLens,
                      onPressed: _shooting ? null : _switchLens,
                    ),
                ],
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(UiRadius.viewfinder),
                  child: shot != null
                      ? Image.file(
                          File(shot.path),
                          fit: BoxFit.contain,
                          cacheWidth: 1080,
                          semanticLabel: l10n.checkin_photoSemantics,
                          errorBuilder: (_, _, _) =>
                              const OurneyIcon(name: 'image'),
                        )
                      : _ready
                      ? _camera.buildPreview()
                      : Center(
                          child: UiSpinner(
                            semanticsLabel: camera.camera_starting,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: UiSpace.md),
              if (shot == null)
                UiShutter(
                  key: const ValueKey('retake-shutter'),
                  label: camera.camera_shutter,
                  onPressed: _ready && !_shooting ? _shoot : null,
                )
              else
                UiButton(
                  key: const ValueKey('retake-accept'),
                  label: l10n.checkin_usePhoto,
                  onPressed: _accept,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
