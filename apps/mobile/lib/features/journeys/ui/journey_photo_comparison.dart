import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/group_daily_checkins_provider.dart' show compareCheckIns;
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

int _chronological(CheckIn a, CheckIn b) {
  final day = a.localDate.compareTo(b.localDate);
  return day == 0 ? compareCheckIns(a, b) : day;
}

class JourneyPhotoComparison extends ConsumerStatefulWidget {
  const JourneyPhotoComparison({
    required this.journeyId,
    required this.initialPhotoId,
    super.key,
  });

  final String journeyId;
  final String initialPhotoId;

  @override
  ConsumerState<JourneyPhotoComparison> createState() => _ComparisonState();
}

class _ComparisonState extends ConsumerState<JourneyPhotoComparison> {
  late String? _fixed = widget.initialPhotoId;
  String? _second;
  String? _replacing;
  DateTime? _month;
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(change);
  }

  @override
  Widget build(BuildContext context) {
    final journey = ref
        .watch(journeyByIdProvider(widget.journeyId))
        .asData
        ?.value;
    final provider = visibleJourneyPhotosProvider(widget.journeyId);
    ref.listen(provider, (_, next) {
      if (next.isLoading || next.hasError) return;
      final visible = next.asData?.value;
      if ((_fixed != null && visible?[_fixed] == null) ||
          (_second != null && visible?[_second] == null)) {
        final remaining = visible?[_fixed]?.id ?? visible?[_second]?.id;
        setState(() {
          _replacing = null;
          _fixed = remaining;
          _second = null;
          _month = null;
        });
      }
    });
    final history = ref.watch(provider);
    final body = Builder(builder: (context) => _buildBody(context, history));
    return PopScope<void>(
      canPop: _replacing == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _replacing != null) _cancelReplacement();
      },
      child: journey == null
          ? body
          : UiSkinScope(
              skinId: uiSkinIdFor(skinOfJourney(journey)),
              variant: journey.color ?? 0,
              child: body,
            ),
    );
  }

  void _cancelReplacement() => _change(() {
    _replacing = null;
    _month = null;
  });

  Widget _buildBody(
    BuildContext context,
    AsyncValue<Map<String, CheckIn>?> history,
  ) {
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final photos = history.asData?.value;
    final header = UiBackHeader(
      onBack: _replacing != null
          ? _cancelReplacement
          : () => Navigator.of(context).pop(),
      backLabel: l.journeys_back,
      title: l.journeys_comparePhotos,
    );
    final Widget content;
    if (history.isLoading) {
      content = UiSpinner(semanticsLabel: app.common_loading);
    } else if (history.hasError) {
      content = Column(
        children: [
          Text(app.common_errorGeneric),
          UiButton.secondary(
            label: app.common_retry,
            onPressed: () => retryVisibleJourneyPhotos(ref, widget.journeyId),
          ),
        ],
      );
    } else if (photos == null || photos.length < 2) {
      content = Text(
        photos == null ? l.journeys_captionNoAccess : l.journeys_compareNeedTwo,
      );
    } else {
      final fixed = photos[_fixed];
      final second = photos[_second];
      // Each daily ordinal includes the starting photo even when the picker
      // omits it. Equal capture times use the viewer's stable ID tie-break.
      final ordered = photos.values.toList()..sort(_chronological);
      final days = <LocalDate, List<CheckIn>>{};
      for (final photo in ordered) {
        (days[photo.localDate] ??= []).add(photo);
      }
      String detail(CheckIn photo) {
        final day = days[photo.localDate]!;
        return [
          if (day.length > 1)
            l.journeys_compareOrdinal(day.indexOf(photo) + 1, day.length),
          if (photo.caption?.trim() case final caption? when caption.isNotEmpty)
            caption,
        ].join(' · ');
      }

      if (fixed != null && second != null) {
        if (_replacing != null) {
          final kept = _replacing == fixed.id ? second : fixed;
          return _picker(context, header, kept, ordered, detail);
        }
        content = _pair(fixed, second, detail);
      } else {
        return _picker(context, header, fixed, ordered, detail);
      }
    }
    return UiScaffold.slivers(
      controller: _scroll,
      slivers: [
        SliverList.list(
          children: [
            header,
            const SizedBox(height: UiSpace.md),
            content,
          ],
        ),
      ],
    );
  }

  Widget _pair(CheckIn fixed, CheckIn second, String Function(CheckIn) detail) {
    final pair = [fixed, second]..sort(_chronological);
    return LayoutBuilder(
      builder: (context, constraints) {
        final panels = [
          for (final photo in pair)
            _PhotoPanel(
              photo: photo,
              detail: detail(photo),
              onReplace: () => _change(() {
                _replacing = photo.id;
                _month = null;
              }),
            ),
        ];
        return constraints.maxWidth >= 440 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: panels.first),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: panels.last),
                ],
              )
            : Column(children: [panels.first, const Divider(), panels.last]);
      },
    );
  }

  Widget _picker(
    BuildContext context,
    Widget header,
    CheckIn? fixed,
    List<CheckIn> ordered,
    String Function(CheckIn) detail,
  ) {
    final l = JourneysL10n.of(context);
    final months = <DateTime, List<CheckIn>>{};
    for (final photo in ordered.reversed) {
      if (photo.id == fixed?.id) continue;
      final date = photo.localDate;
      (months[DateTime(date.year, date.month)] ??= []).add(photo);
    }
    final monthKeys = months.keys.toList();
    final month = months.length == 1 ? months.keys.first : _month;
    final candidates = months[month];
    final dates = MaterialLocalizations.of(context);
    return UiScaffold.slivers(
      controller: _scroll,
      slivers: [
        SliverList.list(
          children: [
            header,
            if (fixed != null)
              UiRow(
                title: dates.formatFullDate(displayDate(fixed.localDate)),
                subtitle: Text(detail(fixed)),
                leading: SizedBox.square(
                  dimension: 56,
                  child: _image(context, fixed, thumbnail: true, width: 56),
                ),
              ),
            UiListHeading(
              title: fixed == null
                  ? l.journeys_comparePickFirst
                  : l.journeys_comparePickSecond,
            ),
            if (candidates != null && months.length > 1)
              UiButton.secondary(
                label:
                    '${dates.formatMonthYear(month!)} · ${l.journeys_compareMonth}',
                onPressed: () => _change(() => _month = null),
              ),
          ],
        ),
        if (candidates == null)
          SliverList.builder(
            itemCount: months.length,
            itemBuilder: (context, i) {
              final key = monthKeys[i];
              return UiRow(
                title: dates.formatMonthYear(key),
                subtitle: Text(
                  l.journeys_timelinePhotoCount(months[key]!.length),
                ),
                onPressed: () => _change(() => _month = key),
              );
            },
          )
        else
          SliverList.builder(
            itemCount: candidates.length,
            itemBuilder: (context, i) {
              final photo = candidates[i];
              final description = detail(photo);
              final date = dates.formatFullDate(displayDate(photo.localDate));
              final row = UiRow(
                key: ValueKey('pick-${photo.id}'),
                title: date,
                leading: SizedBox.square(
                  dimension: 56,
                  child: _image(context, photo, thumbnail: true, width: 56),
                ),
                subtitle: description.isEmpty ? null : Text(description),
                onPressed: () => _change(() {
                  if (fixed == null || _replacing == _fixed) {
                    _fixed = photo.id;
                  } else {
                    _second = photo.id;
                  }
                  _replacing = null;
                  _month = null;
                }),
              );
              return Row(
                children: [
                  Expanded(child: row),
                  UiIconButton(
                    key: ValueKey('preview-${photo.id}'),
                    glyph: const OurneyIcon(name: 'eye', size: 21, flat: true),
                    label: [
                      l.journeys_weekViewPhoto,
                      date,
                      if (description.isNotEmpty) description,
                    ].join(' · '),
                    onPressed: () => context.push(
                      JourneysPaths.day(
                        widget.journeyId,
                        photo.localDate,
                        photoId: photo.id,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

Widget _image(
  BuildContext context,
  CheckIn photo, {
  required bool thumbnail,
  required double width,
}) {
  final unavailable = JourneysL10n.of(context).journeys_photoUnavailable;
  return JourneyPhoto(
    key: ValueKey(photo.id),
    checkIn: photo,
    thumbnail: thumbnail,
    dayOriginal: !thumbnail,
    fit: BoxFit.contain,
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
    fallback: Center(
      child: thumbnail
          ? Semantics(
              label: unavailable,
              child: const OurneyIcon(name: 'image-off', size: 20, flat: true),
            )
          : Text(unavailable, textAlign: TextAlign.center),
    ),
  );
}

class _PhotoPanel extends StatelessWidget {
  const _PhotoPanel({
    required this.photo,
    required this.detail,
    required this.onReplace,
  });
  final CheckIn photo;
  final String detail;
  final VoidCallback onReplace;

  @override
  Widget build(BuildContext context) {
    final l = JourneysL10n.of(context);
    final date = MaterialLocalizations.of(context)
        .formatFullDate(displayDate(photo.localDate));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(date, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (detail.isNotEmpty) Text(detail),
        const SizedBox(height: UiSpace.sm),
        LayoutBuilder(
          builder: (context, constraints) => AspectRatio(
            aspectRatio: 1,
            child: _image(
              context,
              photo,
              thumbnail: false,
              width: constraints.maxWidth,
            ),
          ),
        ),
        UiButton.secondary(
          key: ValueKey('replace-${photo.id}'),
          label: l.journeys_compareReplace,
          onPressed: onReplace,
        ),
      ],
    );
  }
}
