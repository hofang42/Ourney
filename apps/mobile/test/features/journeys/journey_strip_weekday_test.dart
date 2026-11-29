import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ourney/features/journeys/ui/journey_row.dart';
import 'package:ourney_core/ourney_core.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  test('Vietnamese weekdays use compact calendar labels', () {
    expect(
      [
        for (var day = 23; day <= 29; day++)
          stripWeekday(LocalDate(2026, 11, day), 'vi'),
      ],
      ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'],
    );
  });

  test('English weekdays use abbreviated names', () {
    expect(stripWeekday(const LocalDate(2026, 11, 23), 'en'), 'Mon');
    expect(stripWeekday(const LocalDate(2026, 11, 29), 'en'), 'Sun');
  });
}
