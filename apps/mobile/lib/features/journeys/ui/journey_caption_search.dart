import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/group_daily_checkins_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../shared/search_text.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

typedef _SearchPhoto = ({
  CheckIn photo,
  String folded,
  String? place,
  String? dish,
  int dayIndex,
  int dayCount,
});

/// Index only the current viewer's openable photos. Rebuild on
/// history or permission changes, independently of typing in the field.
final _photoIndex = Provider.autoDispose.family<List<_SearchPhoto>, String>((
  ref,
  id,
) {
  final photos = ref.watch(visibleJourneyPhotosProvider(id)).asData?.value;
  if (photos == null) return const [];
  final progress = ref.watch(journeyTimelineIndexProvider(id))?.progress;
  if (progress == null) return const [];
  // The visibility provider has already verified this membership. A visible
  // shared caption does not make another person's details searchable.
  final viewer = ref.watch(myMembershipProvider(id)).value?.userId;
  final byDay = <LocalDate, List<CheckIn>>{};
  for (final photo in photos.values) {
    final day = photo.localDate;
    if (day.isBefore(progress.journey.startDate) ||
        day.isAfter(progress.lastDay)) {
      continue;
    }
    (byDay[day] ??= []).add(photo);
  }
  final dates = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  final entries = <_SearchPhoto>[];
  for (final date in dates) {
    final day = byDay[date]!..sort(compareCheckIns);
    // Number all openable photos before filtering matches or reversing the list.
    for (var i = day.length - 1; i >= 0; i--) {
      final photo = day[i];
      final own = photo.userId == viewer;
      final place = own ? photo.extras.place?.trim() : null;
      final dish = own ? photo.extras.dish?.trim() : null;
      final folded = foldSearchText([?photo.caption, ?place, ?dish].join(' '));
      if (folded.isEmpty) continue;
      entries.add((
        photo: photo,
        place: place,
        dish: dish,
        folded: folded,
        dayIndex: i + 1,
        dayCount: day.length,
      ));
    }
  }
  return entries;
});

class JourneyCaptionSearch extends ConsumerStatefulWidget {
  const JourneyCaptionSearch({required this.journeyId, super.key});

  final String journeyId;

  @override
  ConsumerState<JourneyCaptionSearch> createState() =>
      _JourneyCaptionSearchState();
}

class _JourneyCaptionSearchState extends ConsumerState<JourneyCaptionSearch> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  ({String query, double offset})? _pendingPosition;

  final _anchorKey = GlobalKey();
  String? _anchorId;
  double? _returnInset;

  double _rowOffset(RenderObject row) =>
      RenderAbstractViewport.of(row).getOffsetToReveal(row, 0).offset;

  Future<void> _openPhoto(BuildContext rowContext, CheckIn photo) async {
    final query = _query.text;
    final entries = _photoIndex(widget.journeyId);
    final before = ref.read(entries);
    final row = rowContext.findRenderObject()!;
    final inset = _rowOffset(row) - _scroll.offset;
    FocusScope.of(context).unfocus();
    await context.push<void>(
      JourneysPaths.day(widget.journeyId, photo.localDate, photoId: photo.id),
    );
    if (!mounted ||
        _query.text != query ||
        identical(ref.read(entries), before)) {
      return;
    }
    setState(() {
      _anchorId = photo.id;
      _returnInset = inset;
    });
  }

  void _restoreRow(String query, double inset, {int attempts = 4}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _anchorKey.currentContext?.findRenderObject();
      if (row == null || !_scroll.hasClients || _query.text != query) return;
      final position = _scroll.position;
      final target = (_rowOffset(row) - inset).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      // A jump can lay out previously unmeasured rows. Recheck their
      // actual extents after layout, stopping once the row settles.
      if ((position.pixels - target).abs() < 0.5) return;
      _scroll.jumpTo(target);
      if (attempts > 1) _restoreRow(query, inset, attempts: attempts - 1);
    });
  }

  void _queryChanged() {
    setState(() {
      _anchorId = null;
      _returnInset = null;
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final journey = ref.watch(journeyByIdProvider(widget.journeyId)).value;
    final body = Builder(builder: _buildBody);
    return journey == null
        ? body
        : UiSkinScope(
            skinId: uiSkinIdFor(skinOfJourney(journey)),
            variant: journey.color ?? 0,
            child: body,
          );
  }

  Widget _buildBody(BuildContext context) {
    final id = widget.journeyId;
    final l10n = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final history = ref.watch(visibleJourneyPhotosProvider(id));
    final entries = ref.watch(_photoIndex(id));
    final query = _query.text;
    final words = searchWords(query);
    final results = [
      if (words.isNotEmpty)
        for (final entry in entries)
          if (words.every(entry.folded.contains)) entry,
    ];
    // Withholding rows during an access check shrinks the scroll extent.
    // Restore the position only if the same query still has visible results.
    if (history.isLoading || history.hasError) {
      if (_scroll.hasClients) {
        _pendingPosition ??= (query: query, offset: _scroll.offset);
      }
    } else if (_pendingPosition case final position?) {
      _pendingPosition = null;
      if (query == position.query &&
          results.isNotEmpty &&
          position.offset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients && _query.text == position.query) {
            _scroll.jumpTo(
              position.offset.clamp(0, _scroll.position.maxScrollExtent),
            );
          }
        });
      }
    }
    final anchor = _anchorId == null
        ? -1
        : results.indexWhere((entry) => entry.photo.id == _anchorId);
    if (_returnInset case final inset?
        when !history.isLoading && !history.hasError) {
      _returnInset = null;
      if (anchor >= 0) {
        _restoreRow(query, inset);
      }
    }
    final dateFormat = MaterialLocalizations.of(context);
    final hasError = history.hasError;
    final String? status;
    if (hasError) {
      status = app.common_errorGeneric;
    } else if (history.asData?.value == null) {
      status = l10n.journeys_captionNoAccess;
    } else if (entries.isEmpty) {
      status = l10n.journeys_captionNone;
    } else if (words.isEmpty) {
      status = null;
    } else {
      status = results.isEmpty
          ? l10n.journeys_captionNoMatch
          : l10n.journeys_timelinePhotoCount(results.length);
    }
    Widget resultRow(_SearchPhoto entry) {
      final photo = entry.photo;
      final details = [
        if (photo.caption?.trim() case final caption? when caption.isNotEmpty)
          caption,
        if (entry.place case final place? when place.isNotEmpty)
          l10n.journeys_searchPlace(place),
        if (entry.dish case final dish? when dish.isNotEmpty)
          l10n.journeys_searchDish(dish),
      ].join(' · ');
      const side = 56.0;
      return Builder(
        builder: (rowContext) => UiRow(
          key: ValueKey('caption-result-${photo.id}'),
          title: dateFormat.formatFullDate(displayDate(photo.localDate)),
          leading: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(UiRadius.otp),
              child: SizedBox.square(
                dimension: side,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    JourneyPhoto(
                      checkIn: photo,
                      cacheWidth:
                          (side * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                    ),
                    if (entry.dayCount > 1)
                      Align(
                        alignment: AlignmentDirectional.bottomEnd,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Badge(
                            backgroundColor: context.ui.surface,
                            textColor: context.ui.ink,
                            label: Text('${entry.dayIndex}/${entry.dayCount}'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          subtitle: Text(
            details,
            semanticsLabel: entry.dayCount > 1
                ? '${l10n.journeys_compareOrdinal(entry.dayIndex, entry.dayCount)} · $details'
                : null,
            style: UiText.body(size: 14, height: 1.4, color: context.ui.ink),
          ),
          onPressed: () => _openPhoto(rowContext, photo),
        ),
      );
    }

    return UiScaffold.slivers(
      controller: _scroll,
      padTop: 0,
      slivers: [
        SliverList.list(
          children: [
            UiBackHeader(
              backLabel: l10n.journeys_back,
              title: l10n.journeys_captionSearch,
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(JourneysPaths.home(id)),
            ),
            const SizedBox(height: UiSpace.md),
            UiTextField(
              controller: _query,
              label: l10n.journeys_captionKeywords,
              hint: l10n.journeys_captionExample,
              helper: l10n.journeys_captionScope,
              textInputAction: TextInputAction.search,
              leading: const OurneyIcon(name: 'search', size: 18, flat: true),
              trailing: _query.text.isEmpty
                  ? null
                  : UiIconButton(
                      glyph: const OurneyIcon(
                        name: 'close',
                        size: 18,
                        flat: true,
                      ),
                      label: l10n.journeys_listSearchClear,
                      onPressed: () {
                        _query.clear();
                        _queryChanged();
                      },
                    ),
              onChanged: (_) => _queryChanged(),
            ),
            const SizedBox(height: UiSpace.md),
            if (history.isLoading)
              Center(child: UiSpinner(semanticsLabel: app.common_loading))
            else if (status != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  status,
                  style: UiText.body(
                    size: 14,
                    height: 1.4,
                    color: context.ui.ink,
                  ),
                ),
              ),
            if (hasError)
              UiButton.secondary(
                label: app.common_retry,
                onPressed: () => retryVisibleJourneyPhotos(ref, id),
              ),
          ],
        ),
        SliverList.builder(
          itemCount: anchor < 0 ? results.length : anchor,
          itemBuilder: (_, i) => resultRow(results[i]),
        ),
        // Keep the return target measurable even when new matches have moved
        // it outside the lazy list's cache. Both sides remain lazily built.
        if (anchor >= 0) ...[
          SliverToBoxAdapter(
            child: IndexedSemantics(
              key: _anchorKey,
              index: anchor,
              child: resultRow(results[anchor]),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, i) => resultRow(results[anchor + 1 + i]),
              childCount: results.length - anchor - 1,
              semanticIndexOffset: anchor + 1,
            ),
          ),
        ],
      ],
    );
  }
}
