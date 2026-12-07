import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/group_daily_checkins_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_search_text.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

typedef _Caption = ({CheckIn photo, String folded, int dayIndex, int dayCount});

/// Index only the current viewer's openable, captioned photos. Rebuild on
/// history or permission changes, independently of typing in the field.
final _captions = Provider.autoDispose.family<List<_Caption>, String>((
  ref,
  id,
) {
  final photos = ref.watch(visibleJourneyPhotosProvider(id)).asData?.value;
  if (photos == null) return const [];
  final progress = ref.watch(journeyTimelineIndexProvider(id))?.progress;
  if (progress == null) return const [];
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
  final captions = <_Caption>[];
  for (final date in dates) {
    final day = byDay[date]!..sort(compareCheckIns);
    // Number all openable photos before filtering captions or reversing the list.
    for (var i = day.length - 1; i >= 0; i--) {
      final photo = day[i];
      final caption = photo.caption?.trim();
      if (caption == null || caption.isEmpty) continue;
      captions.add((
        photo: photo,
        folded: foldJourneySearchText(caption),
        dayIndex: i + 1,
        dayCount: day.length,
      ));
    }
  }
  return captions;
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
    final captions = ref.watch(_captions(id));
    final query = _query.text;
    final words = journeySearchWords(query);
    final results = [
      if (words.isNotEmpty)
        for (final entry in captions)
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
    final dateFormat = MaterialLocalizations.of(context);
    final hasError = history.hasError;
    final String? status;
    if (hasError) {
      status = app.common_errorGeneric;
    } else if (history.asData?.value == null) {
      status = l10n.journeys_captionNoAccess;
    } else if (captions.isEmpty) {
      status = l10n.journeys_captionNone;
    } else if (words.isEmpty) {
      status = null;
    } else {
      status = results.isEmpty
          ? l10n.journeys_captionNoMatch
          : l10n.journeys_timelinePhotoCount(results.length);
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
                      onPressed: () => setState(_query.clear),
                    ),
              onChanged: (_) => setState(() {}),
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
          itemCount: results.length,
          itemBuilder: (context, i) {
            final entry = results[i];
            final photo = entry.photo;
            const side = 56.0;
            return UiRow(
              key: ValueKey('caption-result-${photo.id}'),
              title: dateFormat.formatFullDate(displayDate(photo.localDate)),
              leading: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(UiRadius.otp),
                  child: SizedBox.square(
                    dimension: side,
                    child: JourneyPhoto(
                      checkIn: photo,
                      cacheWidth:
                          (side * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                    ),
                  ),
                ),
              ),
              subtitle: Text(
                photo.caption!,
                semanticsLabel: entry.dayCount > 1
                    ? '${l10n.journeys_compareOrdinal(entry.dayIndex, entry.dayCount)} · ${photo.caption!}'
                    : null,
                style: UiText.body(
                  size: 14,
                  height: 1.4,
                  color: context.ui.ink,
                ),
              ),
              onPressed: () {
                FocusScope.of(context).unfocus();
                context.push(
                  JourneysPaths.day(id, photo.localDate, photoId: photo.id),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
