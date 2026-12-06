import 'package:ourney_core/ourney_core.dart';

/// Order of the running journeys inside each today group.
enum JourneySort {
  /// Latest check-in first, then the newest start.
  recent,

  /// Fewest days left first; open-ended journeys last.
  endingSoon,

  /// Title A-Z, diacritics folded.
  name,
}

/// Number of running journeys from which the hub shows search, type chips
/// and sort. Below it the list fits on a screen and the tools are noise.
const int journeyFindToolsThreshold = 5;

/// What the hub list needs to know about one running journey.
class JourneyListEntry {
  const JourneyListEntry({
    required this.journey,
    required this.typeId,
    required this.typeLabel,
    required this.lastActivity,
    this.todayDone,
    this.upcoming = false,
    this.daysLeft,
  });

  final Journey journey;

  /// V2 type id (`weight`, `study`, `trip`, `couple`, `workout`, `custom`).
  final String typeId;

  /// Localized type name, searched next to the title.
  final String typeLabel;

  /// Latest check-in day, or the start day before the first photo.
  final LocalDate lastActivity;

  /// Null while today's check-ins are still loading.
  final bool? todayDone;
  final bool upcoming;

  /// Days after today until the last day; null for open-ended journeys.
  final int? daysLeft;
}

/// Search text, type filter and sort of the hub list.
class JourneyListQuery {
  const JourneyListQuery({
    this.text = '',
    this.typeId,
    this.sort = JourneySort.recent,
  });

  final String text;

  /// Only journeys of this type id; null shows every type.
  final String? typeId;
  final JourneySort sort;

  /// Whether search or the type filter hides anything.
  bool get isFiltering => text.trim().isNotEmpty || typeId != null;

  JourneyListQuery copyWith({
    String? text,
    String? Function()? typeId,
    JourneySort? sort,
  }) => JourneyListQuery(
    text: text ?? this.text,
    typeId: typeId == null ? this.typeId : typeId(),
    sort: sort ?? this.sort,
  );

  /// Same sort, no search and no type filter.
  JourneyListQuery cleared() => JourneyListQuery(sort: sort);
}

/// The running journeys split by today's status, each part sorted.
class JourneyListSections {
  const JourneyListSections({
    required this.pending,
    required this.done,
    this.occasional = const [],
    this.upcoming = const [],
  });

  /// No photo today yet (or not known yet). Shown first.
  final List<JourneyListEntry> pending;

  /// Today's photo is in.
  final List<JourneyListEntry> done;

  final List<JourneyListEntry> occasional;
  final List<JourneyListEntry> upcoming;

  bool get isEmpty => length == 0;
  int get length =>
      pending.length + done.length + occasional.length + upcoming.length;
}

/// Whether [entry] matches the search [text]: every word of it appears in
/// the title or the type name, ignoring case and Vietnamese diacritics.
bool journeyMatchesText(JourneyListEntry entry, String text) {
  final words = foldVietnameseDiacritics(text)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = foldVietnameseDiacritics(
    '${entry.journey.title} ${entry.typeLabel}',
  );
  return words.every(haystack.contains);
}

int _compare(JourneyListEntry a, JourneyListEntry b, JourneySort sort) {
  int recent() {
    final byActivity = b.lastActivity.compareTo(a.lastActivity);
    if (byActivity != 0) return byActivity;
    return b.journey.startDate.compareTo(a.journey.startDate);
  }

  int name() =>
      foldVietnameseDiacritics(a.journey.title)
          .compareTo(foldVietnameseDiacritics(b.journey.title));

  final primary = switch (sort) {
    JourneySort.recent => recent(),
    JourneySort.name => name(),
    JourneySort.endingSoon => switch ((a.daysLeft, b.daysLeft)) {
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
      (final x?, final y?) => x.compareTo(y),
    },
  };
  if (primary != 0) return primary;
  final secondary = sort == JourneySort.recent ? name() : recent();
  if (secondary != 0) return secondary;
  return a.journey.id.compareTo(b.journey.id);
}

/// Filters [entries] by [query], then splits them into journeys that still
/// need today's check-in and those done today, each sorted by [query.sort].
JourneyListSections applyJourneyListQuery(
  Iterable<JourneyListEntry> entries,
  JourneyListQuery query,
) {
  final pending = <JourneyListEntry>[];
  final done = <JourneyListEntry>[];
  final occasional = <JourneyListEntry>[];
  final upcoming = <JourneyListEntry>[];
  for (final e in entries) {
    if (query.typeId != null && e.typeId != query.typeId) continue;
    if (!journeyMatchesText(e, query.text)) continue;
    if (e.upcoming) {
      upcoming.add(e);
    } else if (e.journey.whenProgress) {
      occasional.add(e);
    } else {
      (e.todayDone == true ? done : pending).add(e);
    }
  }
  int cmp(JourneyListEntry a, JourneyListEntry b) => _compare(a, b, query.sort);
  pending.sort(cmp);
  done.sort(cmp);
  occasional.sort(cmp);
  upcoming.sort(cmp);
  return JourneyListSections(
    pending: pending,
    done: done,
    occasional: occasional,
    upcoming: upcoming,
  );
}

/// Ids of journeys whose title another journey in [journeys] shares
/// (case, spacing and diacritics ignored). Their rows show the start date.
Set<String> journeysWithSharedTitle(Iterable<Journey> journeys) {
  final byTitle = <String, List<String>>{};
  for (final j in journeys) {
    final key = foldVietnameseDiacritics(j.title)
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    (byTitle[key] ??= []).add(j.id);
  }
  return {
    for (final ids in byTitle.values)
      if (ids.length > 1) ...ids,
  };
}

/// Type ids present in [entries], in first-seen order of [order].
List<String> journeyTypesPresent(
  Iterable<JourneyListEntry> entries,
  List<String> order,
) {
  final present = {for (final e in entries) e.typeId};
  return [
    for (final id in order)
      if (present.contains(id)) id,
  ];
}
