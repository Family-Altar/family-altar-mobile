import 'package:equatable/equatable.dart';
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:flutter/painting.dart';

/// How closely a result matched the query. Lower index ranks higher: every
/// exact result is listed before any partial one, and so on.
enum MatchKind {
  /// The whole multi-word query appears word-for-word, in order.
  phrase,

  /// Every query word appears as a whole word.
  exact,

  /// Every query word appears at least as the start or part of a word.
  partial,

  /// At least one query word only matched with a spelling difference.
  fuzzy,
}

class SearchResult extends Equatable {
  const SearchResult({
    required this.volume,
    required this.month,
    required this.day,
    required this.reading,
    required this.kind,
    required this.score,
    required this.matches,
    this.anchors = const {},
  });

  final Volume volume;
  final int month;
  final int day;
  final Reading reading;
  final MatchKind kind;

  /// Relevance within a [kind]; higher is better.
  final int score;

  /// Ranges in each field's text to highlight.
  final Map<SearchField, List<TextRange>> matches;

  /// Per field, the offset a preview snippet should be built around: the
  /// phrase, or the most distinctive (longest) query word. Fields where that
  /// word didn't match have no entry.
  final Map<SearchField, int> anchors;

  /// The date to open in the reader. Feb 29 (Volume I only) uses the most
  /// recent leap year, since the current year may not have one.
  DateTime readerDate([DateTime? now]) {
    final year = (now ?? DateTime.now()).year;
    if (month == 2 && day == 29) {
      var leapYear = year;
      while (!_isLeapYear(leapYear)) {
        leapYear--;
      }
      return DateTime(leapYear, 2, 29);
    }
    return DateTime(year, month, day);
  }

  static bool _isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

  @override
  List<Object?> get props => [volume, month, day, kind, score];
}
