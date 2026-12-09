import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/group_daily_checkins_provider.dart' show compareCheckIns;
import '../../../l10n/generated/app_localizations.dart';
import '../../../shared/search_text.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../data/named_milestones.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

class NamedMilestonesScreen extends ConsumerWidget {
  const NamedMilestonesScreen({
    required this.journeyId,
    this.milestoneId,
    this.editPhotos = false,
    this.sourcePhotoId,
    super.key,
  });
  final String journeyId;
  final String? milestoneId;
  final bool editPhotos;
  final String? sourcePhotoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journey = ref.watch(journeyByIdProvider(journeyId)).asData?.value;
    final history = ref.watch(visibleJourneyPhotosProvider(journeyId));
    final member = ref.watch(myMembershipProvider(journeyId)).asData?.value;
    final photos = history.asData?.value;
    final scope = member == null || photos == null
        ? null
        : (memberId: member.userId, journeyId: journeyId);
    final milestones = scope == null
        ? null
        : ref.watch(namedMilestonesProvider(scope));
    final body = Builder(
      builder: (context) {
        final l = JourneysL10n.of(context);
        final app = AppLocalizations.of(context);
        Widget status(Widget child) => UiScaffold(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, journeyId, l.journeys_namedMilestones),
              child,
            ],
          ),
        );
        Widget loading() =>
            status(UiSpinner(semanticsLabel: app.common_loading));
        Widget error(VoidCallback retry) => status(
          Column(
            children: [
              Text(app.common_errorGeneric),
              UiButton.secondary(label: app.common_retry, onPressed: retry),
            ],
          ),
        );
        if (history.isLoading) return loading();
        if (history.hasError) {
          return error(() => retryVisibleJourneyPhotos(ref, journeyId));
        }
        if (photos == null || scope == null || milestones == null) {
          return status(Text(l.journeys_captionNoAccess));
        }
        if (sourcePhotoId != null && !photos.containsKey(sourcePhotoId)) {
          return status(Text(l.journeys_photoUnavailable));
        }
        if (milestones.isLoading) return loading();
        if (milestones.hasError) {
          return error(() => ref.invalidate(namedMilestonesProvider(scope)));
        }
        final list = milestones.requireValue;
        final selected = list.where((m) => m.id == milestoneId).firstOrNull;
        if (milestoneId != null && selected == null) {
          return status(Text(l.journeys_milestoneUnavailable));
        }
        return _MilestoneContent(
          key: ValueKey((scope, milestoneId, editPhotos, sourcePhotoId)),
          scope: scope,
          all: list,
          selected: selected,
          photos: photos,
          editPhotos: editPhotos,
          sourcePhotoId: sourcePhotoId,
        );
      },
    );
    return journey == null
        ? body
        : UiSkinScope(
            skinId: uiSkinIdFor(skinOfJourney(journey)),
            variant: journey.color ?? 0,
            child: body,
          );
  }
}

Widget _header(BuildContext context, String journey, String title) =>
    UiBackHeader(
      title: title,
      backLabel: JourneysL10n.of(context).journeys_back,
      onBack: () => context.canPop()
          ? context.pop()
          : context.go(JourneysPaths.home(journey)),
    );

class _MilestoneContent extends ConsumerStatefulWidget {
  const _MilestoneContent({
    required super.key,
    required this.scope,
    required this.all,
    required this.selected,
    required this.photos,
    required this.editPhotos,
    required this.sourcePhotoId,
  });
  final MilestoneScope scope;
  final List<NamedMilestone> all;
  final NamedMilestone? selected;
  final Map<String, CheckIn> photos;
  final bool editPhotos;
  final String? sourcePhotoId;

  @override
  ConsumerState<_MilestoneContent> createState() => _MilestoneContentState();
}

class _MilestoneContentState extends ConsumerState<_MilestoneContent> {
  final _search = TextEditingController();
  final _name = TextEditingController();
  final _changes = <String, bool>{};
  bool _editingName = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MilestoneContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    _changes.removeWhere((id, _) => !widget.photos.containsKey(id));
  }

  // Re-read access at the time of a write, including the signed-in member.
  Map<String, CheckIn>? _currentPhotos() {
    final id = widget.scope.journeyId;
    if (ref.read(myMembershipProvider(id)).asData?.value?.userId !=
        widget.scope.memberId) {
      return null;
    }
    return ref.read(visibleJourneyPhotosProvider(id)).asData?.value;
  }

  Future<void> _save(
    Future<void> Function(MilestoneStore store, Map<String, CheckIn> photos)
    write,
  ) async {
    final photos = _currentPhotos();
    if (_saving || photos == null) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await write(ref.read(milestoneStoreProvider), photos);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openName() => setState(() {
    _name.text = widget.selected?.name ?? '';
    _editingName = true;
    _failed = false;
  });

  Future<void> _saveName() => _save((store, photos) async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final selected = widget.selected;
    if (selected != null) {
      await store.rename(widget.scope, selected.id, name);
      if (mounted) setState(() => _editingName = false);
      return;
    }
    final source = widget.sourcePhotoId;
    if (source != null && !photos.containsKey(source)) return;
    final id = await store.create(widget.scope, name, photoId: source);
    if (!mounted || _currentPhotos() == null) return;
    setState(() {
      _search.clear();
      _editingName = false;
    });
    if (source != null) {
      if (_currentPhotos()?.containsKey(source) != true) return;
      showUiToast(context, JourneysL10n.of(context).journeys_milestoneAdded);
      if (context.canPop()) {
        context.pop();
        return;
      }
    }
    unawaited(
      context.push<void>(JourneysPaths.milestones(widget.scope.journeyId, id)),
    );
  });

  Future<void> _openGroup(NamedMilestone group) async {
    final source = widget.sourcePhotoId;
    if (source == null) {
      await context.push(
        JourneysPaths.milestones(widget.scope.journeyId, group.id),
      );
      return;
    }
    await _save((store, visible) async {
      if (!visible.containsKey(source)) return;
      await store.adjustPhotos(
        widget.scope,
        group.id,
        add: {source},
        remove: {},
      );
      if (mounted && _currentPhotos()?.containsKey(source) == true) {
        showUiToast(context, JourneysL10n.of(context).journeys_milestoneAdded);
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(
            JourneysPaths.milestones(widget.scope.journeyId, group.id),
          );
        }
      }
    });
  }

  Future<void> _savePhotos() => _save((store, visible) async {
    final group = widget.selected!;
    final changes = _changes.entries.where((e) => visible.containsKey(e.key));
    await store.adjustPhotos(
      widget.scope,
      group.id,
      add: {
        for (final e in changes)
          if (e.value) e.key,
      },
      remove: {
        for (final e in changes)
          if (!e.value) e.key,
      },
    );
    if (mounted && _currentPhotos() != null) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(JourneysPaths.milestones(widget.scope.journeyId, group.id));
      }
    }
  });

  List<Widget> _nameFields() {
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    return [
      UiTextField(
        controller: _name,
        enabled: !_saving,
        label: l.journeys_milestoneName,
        hint: l.journeys_milestoneExample,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _saveName(),
      ),
      UiButton(
        label: app.common_save,
        onPressed: _saving || _name.text.trim().isEmpty ? null : _saveName,
      ),
      UiButton.secondary(
        label: app.common_cancel,
        onPressed: _saving ? null : () => setState(() => _editingName = false),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.selected;
    final l = JourneysL10n.of(context);
    return UiScaffold.slivers(
      bottom: widget.editPhotos
          ? Padding(
              padding: EdgeInsets.symmetric(
                horizontal: UiSpace.gutter(MediaQuery.sizeOf(context).width),
                vertical: UiSpace.sm,
              ),
              child: UiButton(
                label: AppLocalizations.of(context).common_save,
                onPressed: _saving ? null : _savePhotos,
              ),
            )
          : null,
      slivers: [
        SliverToBoxAdapter(
          child: _header(
            context,
            widget.scope.journeyId,
            widget.editPhotos
                ? l.journeys_milestoneChoosePhotos
                : group?.name ??
                      (widget.sourcePhotoId == null
                          ? l.journeys_namedMilestones
                          : l.journeys_milestoneAddTo),
          ),
        ),
        if (_failed)
          SliverToBoxAdapter(
            child: Semantics(
              liveRegion: true,
              child: Text(AppLocalizations.of(context).common_errorGeneric),
            ),
          ),
        if (group == null) ..._groups() else ..._photos(group),
      ],
    );
  }

  List<Widget> _groups() {
    final l = JourneysL10n.of(context);
    final words = searchWords(_search.text);
    final groups = widget.all
        .where((g) => words.every(foldSearchText(g.name).contains))
        .toList();
    return [
      SliverList.list(
        children: [
          Text(l.journeys_milestonePrivate),
          if (_editingName)
            ..._nameFields()
          else
            UiButton.secondary(
              label: l.journeys_milestoneCreate,
              onPressed: _saving ? null : _openName,
            ),
          if (widget.all.isNotEmpty)
            UiTextField(
              controller: _search,
              label: l.journeys_milestoneSearch,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
            ),
          if (groups.isEmpty)
            Text(
              words.isEmpty
                  ? l.journeys_milestoneNone
                  : l.journeys_milestoneNoMatch,
            ),
        ],
      ),
      SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final g = groups[i];
          final count = l.journeys_timelinePhotoCount(
            g.photoIds.where(widget.photos.containsKey).length,
          );
          final alreadyAdded = g.photoIds.contains(widget.sourcePhotoId);
          final row = UiRow(
            key: ValueKey('milestone-${g.id}'),
            title: g.name,
            subtitle: Text(
              alreadyAdded ? '$count · ${l.journeys_milestoneHasPhoto}' : count,
            ),
            onPressed: _saving || alreadyAdded ? null : () => _openGroup(g),
          );
          return alreadyAdded ? MergeSemantics(child: row) : row;
        },
      ),
    ];
  }

  List<Widget> _photos(NamedMilestone group) {
    final l = JourneysL10n.of(context);
    final dates = MaterialLocalizations.of(context);
    final picking = widget.editPhotos;
    final ordered = widget.photos.values.toList()
      ..sort((a, b) {
        final day = a.localDate.compareTo(b.localDate);
        return day == 0 ? compareCheckIns(a, b) : day;
      });
    final dayCounts = <LocalDate, int>{};
    final ordinals = <String, int>{};
    for (final p in ordered) {
      ordinals[p.id] = dayCounts.update(
        p.localDate,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    final rows = picking
        ? ordered.reversed.toList()
        : ordered.where((p) => group.photoIds.contains(p.id)).toList();
    return [
      SliverList.list(
        children: [
          if (picking) ...[
            Text(l.journeys_milestonePickHint),
          ] else if (_editingName)
            ..._nameFields()
          else ...[
            UiButton.secondary(
              label: l.journeys_milestoneChoosePhotos,
              onPressed: () => context.push(
                '${JourneysPaths.milestones(widget.scope.journeyId, group.id)}/photos',
              ),
            ),
            UiTextAction(
              label: l.journeys_milestoneRename,
              onPressed: _openName,
            ),
          ],
          if (rows.isEmpty)
            Text(
              picking ? l.journeys_photoLogEmpty : l.journeys_milestoneEmpty,
            ),
        ],
      ),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final p = rows[i];
          final count = dayCounts[p.localDate]!;
          final date = dates.formatFullDate(displayDate(p.localDate));
          final details = [
            if (count > 1) l.journeys_compareOrdinal(ordinals[p.id]!, count),
            if (p.caption?.trim() case final caption? when caption.isNotEmpty)
              caption,
          ].join(' · ');
          final included = _changes[p.id] ?? group.photoIds.contains(p.id);
          final row = UiRow(
            key: ValueKey('milestone-photo-${p.id}'),
            title: date,
            subtitle: details.isEmpty ? null : Text(details),
            leading: SizedBox.square(
              dimension: 52,
              child: JourneyPhoto(
                checkIn: p,
                cacheWidth: (52 * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
              ),
            ),
            selected: picking ? included : null,
            showChevron: !picking,
            meta: picking && included
                ? const OurneyIcon(name: 'check', size: 18, flat: true)
                : null,
            onPressed: _saving
                ? null
                : () {
                    if (picking) {
                      setState(() {
                        if (_changes.containsKey(p.id)) {
                          _changes.remove(p.id);
                        } else {
                          _changes[p.id] = !included;
                        }
                      });
                    } else {
                      context.push(
                        JourneysPaths.day(
                          widget.scope.journeyId,
                          p.localDate,
                          photoId: p.id,
                          milestoneId: group.id,
                        ),
                      );
                    }
                  },
          );
          if (!picking) return row;
          return Row(
            children: [
              Expanded(child: row),
              UiIconButton(
                key: ValueKey('milestone-preview-${p.id}'),
                icon: Icons.zoom_in,
                label: [
                  l.journeys_weekViewPhoto,
                  date,
                  if (details.isNotEmpty) details,
                ].join(' · '),
                onPressed: _saving
                    ? null
                    : () => context.push(
                        JourneysPaths.day(
                          widget.scope.journeyId,
                          p.localDate,
                          photoId: p.id,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    ];
  }
}
