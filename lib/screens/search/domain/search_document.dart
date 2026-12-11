import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';

/// The parts of a [Reading] that are searched. The order sets the display
/// order and [weight] the relevance boost of a match in that field.
enum SearchField {
  title(3),
  scripture(3),
  dailyReading(2),
  quote(1);

  const SearchField(this.weight);

  final int weight;

  String fieldText(Reading reading) => switch (this) {
    SearchField.title => reading.title,
    SearchField.scripture => reading.scripture,
    SearchField.dailyReading => reading.dailyReading,
    SearchField.quote => reading.quote,
  };
}

/// One word of a field: its normalized form plus where it sits in the
/// original field text, so matches can be highlighted.
class IndexedWord {
  const IndexedWord({
    required this.normalized,
    required this.start,
    required this.end,
  });

  final String normalized;
  final int start;
  final int end;
}

/// A [Reading] pre-tokenized for searching.
class SearchDocument {
  SearchDocument({
    required this.volume,
    required this.month,
    required this.day,
    required this.reading,
  }) : words = {
         for (final field in SearchField.values)
           field: tokenize(field.fieldText(reading)),
       };

  final Volume volume;
  final int month;
  final int day;
  final Reading reading;
  final Map<SearchField, List<IndexedWord>> words;

  static final RegExp _wordRegex = RegExp(r"[\p{L}\p{N}'’]+", unicode: true);

  /// Lowercases and drops apostrophes so "God's" and "Gods" compare equal.
  static String normalize(String word) =>
      word.toLowerCase().replaceAll(RegExp("['’]"), '');

  static List<IndexedWord> tokenize(String text) => [
    for (final match in _wordRegex.allMatches(text))
      if (normalize(match.group(0)!) case final normalized
          when normalized.isNotEmpty)
        IndexedWord(normalized: normalized, start: match.start, end: match.end),
  ];
}
