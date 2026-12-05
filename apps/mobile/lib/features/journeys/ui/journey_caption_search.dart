import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/group_daily_checkins_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

// Fold both composed letters and combining marks from Vietnamese keyboards.
String _fold(String text) => foldVietnameseDiacritics(text)
    .replaceAll(
      RegExp(r'[\u0300\u0301\u0302\u0303\u0306\u0309\u031b\u0323]'),
      '',
    )
    .trim();

typedef _Caption = ({CheckIn photo, String folded});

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
  final captions = <_Caption>[
    for (final photo in photos.values)
      if (!photo.localDate.isBefore(progress.journey.startDate) &&
          !photo.localDate.isAfter(progress.lastDay) &&
          (photo.caption?.trim().isNotEmpty ?? false))
        (photo: photo, folded: _fold(photo.caption!)),
  ];
  return captions..sort((a, b) {
    final date = b.photo.localDate.compareTo(a.photo.localDate);
    return date != 0 ? date : compareCheckIns(b.photo, a.photo);
  });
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
    final query = _fold(_query.text);
    final results = [
      if (query.isNotEmpty)
        for (final entry in captions)
          if (entry.folded.contains(query)) entry.photo,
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
          if (mounted &&
              _scroll.hasClients &&
              _fold(_query.text) == position.query) {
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
    } else if (query.isEmpty) {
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
            final photo = results[i];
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
