import 'package:ourney_core/ourney_core.dart';

// Fold both composed letters and combining marks from Vietnamese keyboards.
String foldJourneySearchText(String text) => foldVietnameseDiacritics(text)
    .replaceAll(
      RegExp(r'[\u0300\u0301\u0302\u0303\u0306\u0309\u031b\u0323]'),
      '',
    )
    .trim();

List<String> journeySearchWords(String query) {
  final folded = foldJourneySearchText(query);
  return folded.isEmpty ? const [] : folded.split(RegExp(r'\s+'));
}
