import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/app_database.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../data/photo_pin.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

class PhotoPinScreen extends ConsumerWidget {
  const PhotoPinScreen({
    super.key,
    required this.journeyId,
    required this.photoId,
  });
  final String journeyId;
  final String photoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final history = ref.watch(visibleJourneyPhotosProvider(journeyId));
    final photo = history.asData?.value?[photoId];
    final member = ref.watch(myMembershipProvider(journeyId)).asData?.value;
    final journey = ref.watch(journeyByIdProvider(journeyId)).asData?.value;
    final scope =
        photo != null && member != null && photo.userId == member.userId
        ? (journeyId: journeyId, photoId: photoId, memberId: member.userId)
        : null;
    final pin = scope == null ? null : ref.watch(photoPinProvider(scope));
    final original = scope == null
        ? null
        : JourneyPhoto.watchOriginal(photo!, ref);
    final size = original == null
        ? null
        : ref.watch(journeyImageSizeProvider(original));

    Widget body;
    if (history.hasError || pin?.hasError == true) {
      body = UiButton.secondary(
        label: app.common_retry,
        onPressed: () {
          retryVisibleJourneyPhotos(ref, journeyId);
          if (scope != null) ref.invalidate(photoPinProvider(scope));
        },
      );
    } else if (history.isLoading ||
        pin?.isLoading == true ||
        size?.isLoading == true) {
      body = UiSpinner(semanticsLabel: app.common_loading);
    } else if (scope == null ||
        original == null ||
        size?.asData?.value == null ||
        pin == null) {
      body = Text(l.journeys_photoUnavailable);
    } else {
      body = _Editor(
        key: ValueKey((scope, original)),
        scope: scope,
        original: original,
        imageSize: size!.requireValue!,
        pin: pin.requireValue,
      );
    }
    final content = UiScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiBackHeader(
            title: l.journeys_photoPin,
            backLabel: l.journeys_back,
            onBack: () => Navigator.of(context).pop(),
          ),
          body,
        ],
      ),
    );
    return journey == null
        ? content
        : UiSkinScope(
            skinId: uiSkinIdFor(skinOfJourney(journey)),
            variant: journey.color ?? 0,
            child: content,
          );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    required super.key,
    required this.scope,
    required this.original,
    required this.imageSize,
    required this.pin,
  });
  final PhotoPinScope scope;
  final ImageProvider original;
  final Size imageSize;
  final PhotoPinRow? pin;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _label = TextEditingController();
  Offset _point = const Offset(.5, .5);
  late bool _editing = widget.pin == null;
  bool _visible = true;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _begin() {
    final pin = widget.pin;
    setState(() {
      _label.text = pin?.label ?? '';
      _point = Offset(pin?.x ?? .5, pin?.y ?? .5);
      _editing = true;
      _visible = true;
      _failed = false;
    });
  }

  Future<void> _write({bool remove = false}) async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref
          .read(photoPinStoreProvider)
          .write(
            widget.scope,
            remove
                ? null
                : PhotoPinRow(
                    photoId: widget.scope.photoId,
                    label: _label.text,
                    x: _point.dx,
                    y: _point.dy,
                  ),
          );
      if (mounted) {
        setState(() {
          _editing = false;
          _visible = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmRemove(PhotoPinRow pin) async {
    final l = JourneysL10n.of(context);
    final confirmed = await showUiConfirmSheet(
      context: context,
      title: l.journeys_pinRemoveTitle,
      message: l.journeys_pinRemoveMessage(pin.label),
      confirmLabel: l.journeys_pinRemove,
      cancelLabel: AppLocalizations.of(context).common_cancel,
      destructive: true,
      confirmKey: const ValueKey('confirm-remove-photo-pin'),
    );
    if (confirmed && mounted && widget.pin == pin) {
      await _write(remove: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final pin = widget.pin;
    final point = _editing
        ? _point
        : pin == null || !_visible
        ? null
        : Offset(pin.x, pin.y);
    final position = point == null
        ? null
        : l.journeys_pinPosition(
            (point.dx * 100).round(),
            (point.dy * 100).round(),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * .42,
          child: ClipRect(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(
                child: AspectRatio(
                  aspectRatio: widget.imageSize.aspectRatio,
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final width = bounds.maxWidth;
                      final height = bounds.maxHeight;
                      return GestureDetector(
                        key: const ValueKey('pin-image'),
                        excludeFromSemantics: true,
                        onTapUp: !_editing || _saving
                            ? null
                            : (event) => setState(
                                () => _point = Offset(
                                  (event.localPosition.dx / width).clamp(0, 1),
                                  (event.localPosition.dy / height).clamp(0, 1),
                                ),
                              ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image(
                              image: widget.original,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                            if (point != null)
                              Positioned(
                                left: point.dx * width - 8,
                                top: point.dy * height - 8,
                                child: IgnorePointer(
                                  child: Container(
                                    key: const ValueKey('photo-pin-marker'),
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: context.ui.accent,
                                      border: Border.all(
                                        color: UiCamera.onPhoto,
                                        width: 2,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: UiCamera.bg,
                                          blurRadius: 2,
                                          spreadRadius: 1,
                                        ),
                                      ],
                                    ),
                                  ),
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
        if (_editing) ...[
          Text(l.journeys_pinHint),
          UiTextField(
            label: l.journeys_pinLabel,
            controller: _label,
            enabled: !_saving,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            onChanged: (_) => setState(() {}),
          ),
          for (final horizontal in [true, false])
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(horizontal ? l.journeys_pinX : l.journeys_pinY),
                  Slider(
                    value: horizontal ? _point.dx : _point.dy,
                    divisions: 100,
                    activeColor: context.ui.accent,
                    semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                    onChanged: _saving
                        ? null
                        : (v) => setState(
                            () => _point = horizontal
                                ? Offset(v, _point.dy)
                                : Offset(_point.dx, v),
                          ),
                  ),
                ],
              ),
            ),
          UiButton(
            label: app.common_save,
            onPressed: _saving || _label.text.trim().isEmpty
                ? null
                : () => _write(),
          ),
          UiButton.ghost(
            label: app.common_cancel,
            onPressed: _saving
                ? null
                : () => setState(() {
                    _editing = false;
                    _failed = false;
                  }),
          ),
        ] else ...[
          if (pin != null && _visible) ...[Text(pin.label), Text(position!)],
          if (pin != null)
            UiButton.secondary(
              label: _visible ? l.journeys_pinHide : l.journeys_pinShow,
              onPressed: _saving
                  ? null
                  : () => setState(() => _visible = !_visible),
            ),
          UiButton.secondary(
            label: pin == null
                ? l.journeys_photoPin
                : l.journeys_createReviewEdit,
            onPressed: _saving ? null : _begin,
          ),
          if (pin != null)
            UiButton.ghost(
              label: l.journeys_pinRemove,
              onPressed: _saving ? null : () => _confirmRemove(pin),
            ),
        ],
        if (_failed) Text(app.common_errorGeneric),
      ],
    );
  }
}
