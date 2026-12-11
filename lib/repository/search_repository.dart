import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/screens/search/domain/fuzzy_matcher.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';

/// Searches the full text of every daily reading.
///
/// Each volume is parsed (via [ReadingRepository]) and tokenized the first
/// time it is searched, then kept in memory for the rest of the session.
class SearchRepository {
  SearchRepository(
    this._readingRepository, {
    FuzzyMatcher matcher = const FuzzyMatcher(),
  }) : _matcher = matcher;

  final ReadingRepository _readingRepository;
  final FuzzyMatcher _matcher;
  final Map<Volume, Future<List<SearchDocument>>> _index = {};
  final Set<Volume> _indexed = {};

  /// Whether every volume in [volumes] is already loaded, i.e. a search
  /// over them will not need to read any files.
  bool isIndexed(Iterable<Volume> volumes) => _indexed.containsAll(volumes);

  Future<List<SearchResult>> search(
    String query, {
    required Iterable<Volume> volumes,
  }) async {
    final documents = await Future.wait(volumes.map(_documentsFor));
    return _matcher.search(query, documents.expand((d) => d));
  }

  Future<List<SearchDocument>> _documentsFor(Volume volume) {
    return _index.putIfAbsent(volume, () async {
      try {
        final documents = await _loadVolume(volume);
        _indexed.add(volume);
        return documents;
      } on Object {
        // Let a later search retry instead of caching the failure.
        await _index.remove(volume);
        rethrow;
      }
    });
  }

  Future<List<SearchDocument>> _loadVolume(Volume volume) async {
    final documents = await Future.wait(
      daysOf(volume).map((date) async {
        try {
          final reading = await _readingRepository.fetchReading(
            date: date,
            volume: volume,
          );
          return SearchDocument(
            volume: volume,
            month: date.month,
            day: date.day,
            reading: reading,
          );
        } on Object {
          // A single unparseable or missing file shouldn't disable search
          // for the whole volume.
          return null;
        }
      }),
    );
    return documents.nonNulls.toList();
  }

  /// Every calendar day a volume has a reading for. Volume I includes
  /// Feb 29, so it is enumerated over a leap year.
  static Iterable<DateTime> daysOf(Volume volume) sync* {
    final year = volume == Volume.one ? 2024 : 2023;
    for (
      var date = DateTime(year);
      date.year == year;
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      yield date;
    }
  }
}
