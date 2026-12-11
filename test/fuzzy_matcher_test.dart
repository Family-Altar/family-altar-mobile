import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';
import 'package:family_altar/screens/search/domain/fuzzy_matcher.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:flutter_test/flutter_test.dart';

SearchDocument _doc(
  int day, {
  String quote = '',
  String title = 'Sermon',
  String scripture = '(John 3:16)',
  Volume volume = Volume.one,
}) => SearchDocument(
  volume: volume,
  month: 1,
  day: day,
  reading: Reading(
    date: 'January $day',
    scripture: scripture,
    quote: quote,
    dailyReading: '',
    title: title,
  ),
);

void main() {
  const matcher = FuzzyMatcher();

  group('FuzzyMatcher.search', () {
    test('empty query returns nothing', () {
      expect(matcher.search('   ', [_doc(1, quote: 'grace')]), isEmpty);
    });

    test('exact word match is classified exact', () {
      final results = matcher.search('Grace', [_doc(1, quote: 'By grace.')]);
      expect(results.single.kind, MatchKind.exact);
    });

    test('prefix and substring are partial', () {
      final results = matcher.search('right', [
        _doc(1, quote: 'Righteousness exalteth'),
        _doc(2, quote: 'The upright man'),
      ]);
      expect(results.map((r) => r.kind), everyElement(MatchKind.partial));
      expect(results, hasLength(2));
    });

    test('a typo still matches fuzzily', () {
      final results = matcher.search('mercey', [_doc(1, quote: 'His mercy')]);
      expect(results.single.kind, MatchKind.fuzzy);
    });

    test('a variant word ending still matches fuzzily', () {
      final results = matcher.search('mercy', [
        _doc(1, quote: 'His mercies'),
        _doc(2, quote: 'be merciful'),
      ]);
      expect(results.map((r) => r.kind), everyElement(MatchKind.fuzzy));
      expect(results, hasLength(2));
    });

    test('transposed letters count as one edit', () {
      final results = matcher.search('fiath', [_doc(1, quote: 'by faith')]);
      expect(results.single.kind, MatchKind.fuzzy);
    });

    test('short words are never matched fuzzily or as substrings', () {
      expect(matcher.search('in', [_doc(1, quote: 'begin bin')]), isEmpty);
      expect(matcher.search('the', [_doc(1, quote: 'she')]), isEmpty);
    });

    test('every query word must match', () {
      final results = matcher.search('grace peace', [
        _doc(1, quote: 'grace and peace'),
        _doc(2, quote: 'grace alone'),
      ]);
      expect(results.single.day, 1);
    });

    test('apostrophes are ignored', () {
      final results = matcher.search('Gods', [_doc(1, quote: 'God’s love')]);
      expect(results.single.kind, MatchKind.exact);
    });

    test('exact matches always rank above fuzzier ones', () {
      final results = matcher.search('mercy', [
        // Fuzzy, but in the heavily weighted title and repeated.
        _doc(1, title: 'Mercey Mercey', quote: 'mercey mercey mercey'),
        // Partial match.
        _doc(2, quote: 'mercyseat'),
        // Exact, but only once in the lightly weighted quote.
        _doc(3, quote: 'his mercy'),
      ]);
      expect(results.map((r) => r.day), [3, 2, 1]);
      expect(results.map((r) => r.kind), [
        MatchKind.exact,
        MatchKind.partial,
        MatchKind.fuzzy,
      ]);
    });

    test('a word-for-word phrase ranks above scattered exact words', () {
      final results = matcher.search('living water', [
        _doc(1, quote: 'water that is living'),
        _doc(2, quote: 'the living water'),
      ]);
      expect(results.map((r) => r.day), [2, 1]);
      expect(results.first.kind, MatchKind.phrase);
      expect(results.last.kind, MatchKind.exact);
    });

    test('within a kind, title matches outrank quote matches', () {
      final results = matcher.search('grace', [
        _doc(1, quote: 'grace'),
        _doc(2, title: 'Grace Abounding'),
      ]);
      expect(results.map((r) => r.day), [2, 1]);
    });

    test('a phrase match highlights and anchors on the phrase only', () {
      const quote = 'Bread and water. Later: rubies and diamonds.';
      final result =
          matcher.search('rubies and diamonds', [_doc(1, quote: quote)]).single;
      final ranges = result.matches[SearchField.quote]!;
      expect(ranges, hasLength(1));
      expect(
        quote.substring(ranges.single.start, ranges.single.end),
        'rubies and diamonds',
      );
      expect(result.anchors[SearchField.quote], quote.indexOf('rubies'));
    });

    test('a scattered match anchors on the longest query word', () {
      const quote = 'and so on and on, then diamonds';
      final result =
          matcher.search('and diamonds', [_doc(1, quote: quote)]).single;
      expect(result.kind, MatchKind.exact);
      expect(result.anchors[SearchField.quote], quote.indexOf('diamonds'));
    });

    test('a match only in the scripture anchors the scripture field', () {
      const scripture =
          'And he shewed me a pure river of water of life. (Revelation 22:1)';
      final result =
          matcher.search('river', [
            _doc(1, scripture: scripture, quote: 'To you little mothers'),
          ]).single;
      expect(result.anchors[SearchField.scripture], scripture.indexOf('river'));
      expect(result.anchors.containsKey(SearchField.quote), isFalse);
    });

    test('match ranges point at the matched words', () {
      final result =
          matcher.search('faith', [_doc(1, quote: 'Now faith is')]).single;
      final range = result.matches[SearchField.quote]!.single;
      expect('Now faith is'.substring(range.start, range.end), 'faith');
    });
  });

  group('FuzzyMatcher.editDistance', () {
    test('computes small distances and bails out past max', () {
      expect(FuzzyMatcher.editDistance('kitten', 'sitting', 3), 3);
      expect(FuzzyMatcher.editDistance('abcd', 'abdc', 2), 1);
      expect(FuzzyMatcher.editDistance('abc', 'xyzxyz', 1), 2);
    });
  });

  group('SearchResult.readerDate', () {
    SearchResult result(int month, int day) => SearchResult(
      volume: Volume.one,
      month: month,
      day: day,
      reading: _doc(day).reading,
      kind: MatchKind.exact,
      score: 0,
      matches: const {},
    );

    test('uses the current year for ordinary days', () {
      expect(result(3, 4).readerDate(DateTime(2026, 6)), DateTime(2026, 3, 4));
    });

    test('uses the most recent leap year for Feb 29', () {
      expect(
        result(2, 29).readerDate(DateTime(2026, 6)),
        DateTime(2024, 2, 29),
      );
      expect(result(2, 29).readerDate(DateTime(2028)), DateTime(2028, 2, 29));
    });
  });
}
