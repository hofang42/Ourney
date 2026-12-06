import 'package:flutter/material.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../ui/ui.dart';
import '../domain/journey_list_query.dart';
import '../domain/journey_progress.dart';
import '../domain/journey_time.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_row.dart';

/// The hub's running journeys as slivers in the hub scroll view.
///
/// Compact rows grouped by today's status: journeys that still need today's
/// check-in first, then the ones done today, each sorted by [JourneySort].
/// From [journeyFindToolsThreshold] journeys a search field, type chips (only
/// types that are present) and a sort menu appear above the rows.
class ActiveJourneysList extends StatefulWidget {
  const ActiveJourneysList({
    required this.journeys,
    required this.now,
    required this.progress,
    required this.trailing,
    this.rowWrapper,
    super.key,
  });

  final List<Journey> journeys;
  final DateTime now;

  /// Progress of the journeys whose check-ins have loaded, by journey id.
  final Map<String, JourneyProgress> progress;

  /// Shown after the rows (the "new journey" card).
  final Widget trailing;

  /// Wraps each row (entrance stagger); [index] counts rows in display order.
  final Widget Function(Journey journey, int index, Widget row)? rowWrapper;

  @override
  State<ActiveJourneysList> createState() => _ActiveJourneysListState();
}

class _ActiveJourneysListState extends State<ActiveJourneysList> {
  final _search = TextEditingController();
  JourneyListQuery _query = const JourneyListQuery();
  bool _sortOpen = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  JourneyListEntry _entry(JourneysL10n l10n, Journey j) {
    final p = widget.progress[j.id];
    final typeId = journeyTypeId(j);
    LocalDate? last;
    for (final d in p?.checkInsByDate.keys ?? const <LocalDate>[]) {
      if (last == null || d.isAfter(last)) last = d;
    }
    final total = p?.totalDays;
    return JourneyListEntry(
      journey: j,
      typeId: typeId,
      typeLabel: journeyTypeLabel(l10n, typeId),
      lastActivity: last ?? j.startDate,
      todayDone: p?.checkedInToday,
      upcoming: journeyLocalDate(j.timezone, widget.now).isBefore(j.startDate),
      daysLeft: p == null || total == null
          ? null
          : (total - p.dayNumber).clamp(0, total),
    );
  }

  void _setQuery(JourneyListQuery q) => setState(() => _query = q);

  void _clearFilters() {
    _search.clear();
    _setQuery(_query.cleared());
  }

  String _sortLabel(JourneysL10n l10n, JourneySort s) => switch (s) {
    JourneySort.recent => l10n.journeys_listSortRecent,
    JourneySort.endingSoon => l10n.journeys_listSortEnding,
    JourneySort.name => l10n.journeys_listSortName,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final ui = context.ui;
    final entries = [for (final j in widget.journeys) _entry(l10n, j)];
    final sections = applyJourneyListQuery(entries, _query);
    final sharedTitle = journeysWithSharedTitle(widget.journeys);
    final showTools =
        widget.journeys.length >= journeyFindToolsThreshold ||
        _query.isFiltering ||
        _query.sort != JourneySort.recent;
    final types = journeyTypesPresent(entries, UiTypeBadge.ids);
    // A filter whose type disappeared (journey ended) stays clearable.
    if (_query.typeId case final t? when !types.contains(t)) types.add(t);
    final grouped =
        [
          sections.pending,
          sections.done,
          sections.occasional,
          sections.upcoming,
        ].where((group) => group.isNotEmpty).length >
        1;

    SliverList rows(List<JourneyListEntry> group, {required int offset}) {
      final indices = {
        for (var i = 0; i < group.length; i++) ValueKey(group[i].journey.id): i,
      };
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final journey = group[index].journey;
            final row = JourneyRow(
              key: ValueKey('hub-row-${journey.id}'),
              journey: journey,
              showStartDate: sharedTitle.contains(journey.id),
            );
            return KeyedSubtree(
              key: ValueKey(journey.id),
              child:
                  widget.rowWrapper?.call(journey, offset + index, row) ?? row,
            );
          },
          childCount: group.length,
          findChildIndexCallback: (key) => indices[key],
          semanticIndexOffset: offset,
        ),
      );
    }

    Widget heading(String key, String text, {double top = UiSpace.xs}) =>
        SliverToBoxAdapter(
          child: Padding(
            key: ValueKey(key),
            padding: EdgeInsets.only(top: top, bottom: UiSpace.sm),
            child: Semantics(
              header: true,
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.body(
                  size: 13,
                  weight: FontWeight.w700,
                  height: 1.4,
                  color: ui.inkMuted,
                ),
              ),
            ),
          ),
        );

    return SliverMainAxisGroup(
      slivers: [
        if (showTools)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiTextField(
                  fieldKey: const ValueKey('journeys-list-search'),
                  label: l10n.journeys_listSearch,
                  hint: l10n.journeys_listSearch,
                  showLabel: false,
                  controller: _search,
                  pill: true,
                  textInputAction: TextInputAction.search,
                  leading: OurneyIcon(
                    name: 'search',
                    size: 20,
                    flat: true,
                    color: ui.inkMuted,
                  ),
                  trailing: _query.text.isEmpty
                      ? null
                      : UiIconButton(
                          key: const ValueKey('journeys-list-search-clear'),
                          glyph: const OurneyIcon(
                            name: 'close',
                            size: 18,
                            flat: true,
                          ),
                          label: l10n.journeys_listSearchClear,
                          onPressed: () {
                            _search.clear();
                            _setQuery(_query.copyWith(text: ''));
                          },
                        ),
                  onChanged: (t) => _setQuery(_query.copyWith(text: t)),
                ),
                const SizedBox(height: UiSpace.sm),
                _FilterBar(
                  sortLabel: _sortLabel(l10n, _query.sort),
                  sortOpen: _sortOpen,
                  onSortToggle: () => setState(() => _sortOpen = !_sortOpen),
                  onSortClose: () => setState(() => _sortOpen = false),
                  sortMenu: UiMenuSurface(
                    width: 220,
                    children: [
                      for (final (s, glyph) in const [
                        (JourneySort.recent, 'clock'),
                        (JourneySort.endingSoon, 'flag'),
                        (JourneySort.name, 'edit'),
                      ])
                        UiMenuItem(
                          key: ValueKey('journeys-sort-${s.name}'),
                          glyph: s == _query.sort ? 'check' : glyph,
                          label: _sortLabel(l10n, s),
                          onPressed: () {
                            _sortOpen = false;
                            _setQuery(_query.copyWith(sort: s));
                          },
                        ),
                    ],
                  ),
                  chips: [
                    if (types.length > 1 || _query.typeId != null) ...[
                      UiChip(
                        key: const ValueKey('journeys-type-all'),
                        label: l10n.journeys_listFilterAll,
                        selected: _query.typeId == null,
                        // The resting state stays quiet; only a real filter fills.
                        fillWhenSelected: false,
                        onPressed: () =>
                            _setQuery(_query.copyWith(typeId: () => null)),
                      ),
                      for (final t in types)
                        UiChip(
                          key: ValueKey('journeys-type-$t'),
                          label: journeyTypeLabel(l10n, t),
                          glyph: UiTypeBadge(type: t, size: 22),
                          selected: _query.typeId == t,
                          onPressed: () => _setQuery(
                            _query.copyWith(
                              typeId: () => _query.typeId == t ? null : t,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
                if (_query.isFiltering)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: UiSpace.sm),
                      child: Text(
                        l10n.journeys_listCount(sections.length),
                        key: const ValueKey('journeys-list-count'),
                        style: UiText.body(
                          size: 12,
                          weight: FontWeight.w600,
                          height: 1.4,
                          color: ui.inkMuted,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: UiSpace.md),
              ],
            ),
          ),
        if (sections.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              key: const ValueKey('journeys-list-no-match'),
              padding: const EdgeInsets.symmetric(vertical: UiSpace.xl),
              child: Column(
                children: [
                  Text(
                    l10n.journeys_listNoMatch,
                    textAlign: TextAlign.center,
                    style: UiText.body(
                      size: 15,
                      height: 1.4,
                      color: ui.inkMuted,
                    ),
                  ),
                  const SizedBox(height: UiSpace.sm),
                  UiTextAction(
                    key: const ValueKey('journeys-list-clear'),
                    label: l10n.journeys_listClearFilters,
                    onPressed: _clearFilters,
                  ),
                ],
              ),
            ),
          )
        else ...[
          if (grouped && sections.pending.isNotEmpty)
            heading(
              'journeys-group-pending',
              l10n.journeys_listPending(sections.pending.length),
            ),
          if (sections.pending.isNotEmpty) rows(sections.pending, offset: 0),
          if (grouped && sections.done.isNotEmpty)
            heading(
              'journeys-group-done',
              l10n.journeys_listDone(sections.done.length),
              top: UiSpace.xs * 2,
            ),
          if (sections.done.isNotEmpty)
            rows(sections.done, offset: sections.pending.length),
          if (grouped && sections.occasional.isNotEmpty)
            heading('journeys-group-occasional', l10n.journeys_whenProgress),
          if (sections.occasional.isNotEmpty)
            rows(
              sections.occasional,
              offset: sections.pending.length + sections.done.length,
            ),
          if (grouped && sections.upcoming.isNotEmpty)
            heading('journeys-group-upcoming', l10n.journeys_upcoming),
          if (sections.upcoming.isNotEmpty)
            rows(
              sections.upcoming,
              offset: sections.length - sections.upcoming.length,
            ),
        ],
        SliverToBoxAdapter(child: widget.trailing),
      ],
    );
  }
}

/// Sort button, then the type chips, on one horizontally scrolling line.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.sortLabel,
    required this.sortOpen,
    required this.onSortToggle,
    required this.onSortClose,
    required this.sortMenu,
    required this.chips,
  });

  final String sortLabel;
  final bool sortOpen;
  final VoidCallback onSortToggle;
  final VoidCallback onSortClose;
  final Widget sortMenu;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final ui = context.ui;
    final sort = UiMenuAnchor(
      open: sortOpen,
      onClose: onSortClose,
      menu: sortMenu,
      anchor: UiChip(
        key: const ValueKey('journeys-sort'),
        label: sortLabel,
        semanticHint: l10n.journeys_listSort,
        trailing: OurneyIcon(
          name: 'chevron-down',
          size: 16,
          flat: true,
          color: ui.ink,
        ),
        onPressed: onSortToggle,
      ),
    );
    return SingleChildScrollView(
      key: const ValueKey('journeys-filter-bar'),
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.hardEdge,
      child: Padding(
        padding: const EdgeInsets.only(bottom: UiShadow.small),
        child: Row(
          children: [
            sort,
            if (chips.isNotEmpty)
              Container(
                width: UiBorder.thin,
                height: 28,
                margin: const EdgeInsets.symmetric(horizontal: UiSpace.sm),
                color: ui.border,
              ),
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: UiSpace.sm),
              chips[i],
            ],
            // Room for the last chip's hard shadow.
            const SizedBox(width: UiShadow.small),
          ],
        ),
      ),
    );
  }
}
