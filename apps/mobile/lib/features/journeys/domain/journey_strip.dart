import 'package:ourney_core/ourney_core.dart';

enum StripDayState { photo, empty }

class StripDay {
  const StripDay._(this.date, this.checkIn)
    : state = checkIn == null ? StripDayState.empty : StripDayState.photo;

  final LocalDate date;
  final StripDayState state;
  final CheckIn? checkIn;
}

/// Past days before [today], oldest first, starting no earlier than the
/// journey. [today] and [checkInsByDate] use journey-local dates.
List<StripDay> recentStripDays({
  required Journey journey,
  required Map<LocalDate, CheckIn> checkInsByDate,
  required LocalDate today,
  required int pastDays,
}) {
  final windowStart = today.addDays(-pastDays.clamp(3, 6));
  final firstDay = windowStart.isBefore(journey.startDate)
      ? journey.startDate
      : windowStart;

  return [
    for (var date = firstDay; date.isBefore(today); date = date.addDays(1))
      StripDay._(date, checkInsByDate[date]),
  ];
}
