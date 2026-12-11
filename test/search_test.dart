import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';
import 'package:family_altar/screens/search/bloc/search_bloc.dart';
import 'package:family_altar/screens/search/domain/fuzzy_matcher.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/screens/search/domain/search_scope.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_harness.dart';

SearchDocument _doc({
  int day = 1,
  Volume volume = Volume.one,
  String title = '',
  String scripture = '',
  String quote = '',
  String dailyReading = '',
}) => SearchDocument(
  volume: volume,
  month: 1,
  day: day,
  reading: Reading(
    date: 'January $day',
    scripture: scripture,
    quote: quote,
    dailyReading: dailyReading,
    title: title,
  ),
);

/// Storage that fails for one date and counts fetches.
class _CountingStorage extends LocalReadingStorage {
  int fetches = 0;
  bool failAll = false;

  @override
  Future<String> fetchReading({
    required DateTime date,
    Volume volume = Volume.one,
  }) async {
    fetches++;
    if (failAll) throw Exception('disk gone');
    if (date.month == 1 && date.day == 2) throw Exception('bad file');
    return fakeReadingText(date, volume);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SearchDocument', () {
    test('tokenize normalizes case and apostrophes and keeps offsets', () {
      final words = SearchDocument.tokenize("God's  LOVE, 3:16");
      expect(words.map((w) => w.normalized), ['gods', 'love', '3', '16']);
      expect(words[1].start, 7);
      expect(words[1].end, 11);
    });

    test('indexes every field', () {
      final d = _doc(title: 'A', scripture: 'B', quote: 'C', dailyReading: 'D');
      for (final field in SearchField.values) {
        expect(d.words[field], hasLength(1));
      }
      expect(SearchField.title.weight, greaterThan(SearchField.quote.weight));
    });
  });

  group('FuzzyMatcher', () {
    const matcher = FuzzyMatcher();

    test('empty or punctuation-only queries match nothing', () {
      expect(matcher.search('  ?! ', [_doc(quote: 'anything')]), isEmpty);
    });

    test('ranks phrase > exact > partial > fuzzy', () {
      final docs = [
        _doc(quote: 'faithfulness abounds'), // partial
        _doc(day: 2, quote: 'grace and faith'), // exact, not phrase
        _doc(day: 3, quote: 'faith grace'), // phrase "faith grace"? no
        _doc(day: 4, quote: 'great faith grace here'), // phrase
        _doc(day: 5, quote: 'fiath and grcae'), // fuzzy
      ];
      final results = matcher.search('faith grace', docs);
      final byDay = {for (final r in results) r.day: r.kind};
      expect(byDay[4], MatchKind.phrase);
      expect(byDay[3], MatchKind.phrase);
      expect(byDay[2], MatchKind.exact);
      expect(byDay.containsKey(1), isFalse, reason: 'needs every word');
      expect(byDay[5], MatchKind.fuzzy);
      expect(
        results.map((r) => r.kind.index).toList(),
        orderedEquals([...results.map((r) => r.kind.index)]..sort()),
      );
    });

    test('prefix and substring are partial; short words stay exact', () {
      final docs = [
        _doc(quote: 'righteousness'),
        _doc(day: 2, quote: 'unrighteous'),
        _doc(day: 3, quote: 'in the beginning'),
      ];
      final results = matcher.search('righteous', docs);
      expect(results.map((r) => r.kind), [
        MatchKind.partial,
        MatchKind.partial,
      ]);
      expect(matcher.search('in', docs).single.day, 3);
      // "be" is too short to match "beginning" as a prefix.
      expect(matcher.search('be', docs), isEmpty);
    });

    test('field weight breaks ties and match ranges are sorted', () {
      final docs = [
        _doc(quote: 'mercy'),
        _doc(day: 2, title: 'mercy'),
        _doc(day: 3, volume: Volume.two, title: 'mercy'),
        _doc(day: 4, quote: 'mercy then mercy again'),
      ];
      final results = matcher.search('mercy', docs);
      expect(results.first.day, 2);
      expect(results[1].day, 3, reason: 'same score, later volume');
      final multi = results.firstWhere((r) => r.day == 4);
      expect(multi.matches[SearchField.quote], [
        const TextRange(start: 0, end: 5),
        const TextRange(start: 11, end: 16),
      ]);
    });

    test('longer words tolerate two edits', () {
      final results = matcher.search('salvation', [_doc(quote: 'slavatoin')]);
      expect(results.single.kind, MatchKind.fuzzy);
    });

    test('editDistance counts transpositions and bails early', () {
      expect(FuzzyMatcher.editDistance('abcd', 'abdc', 2), 1);
      expect(FuzzyMatcher.editDistance('kitten', 'sitting', 3), 3);
      expect(FuzzyMatcher.editDistance('a', 'abcdef', 2), 3);
      expect(FuzzyMatcher.editDistance('abcdef', 'uvwxyz', 1), 2);
      expect(FuzzyMatcher.queryTokens("Don't Fear"), ['dont', 'fear']);
    });
  });

  group('SearchResult', () {
    SearchResult result(int month, int day) => SearchResult(
      volume: Volume.one,
      month: month,
      day: day,
      reading: _doc().reading,
      kind: MatchKind.exact,
      score: 1,
      matches: const {},
    );

    test('readerDate uses the current year', () {
      expect(result(3, 4).readerDate(DateTime(2026, 7)), DateTime(2026, 3, 4));
    });

    test('Feb 29 falls back to the latest leap year', () {
      expect(result(2, 29).readerDate(DateTime(2026)), DateTime(2024, 2, 29));
      expect(result(2, 29).readerDate(DateTime(2100)), DateTime(2096, 2, 29));
      expect(result(2, 29).readerDate(DateTime(2000)), DateTime(2000, 2, 29));
      expect(result(1, 1).readerDate().year, DateTime.now().year);
    });

    test('equality uses identity fields', () {
      expect(result(1, 1), result(1, 1));
      expect(result(1, 1), isNot(result(1, 2)));
    });
  });

  test('SearchScope labels and volumes', () {
    expect(SearchScope.values.map((s) => s.label), [
      'All',
      'Volume I',
      'Volume II',
      'Volume III',
    ]);
    expect(SearchScope.all.volumes, Volume.values);
    expect(SearchScope.two.volumes, [Volume.two]);
    expect(SearchScope.one.volumes, [Volume.one]);
    expect(SearchScope.three.volumes, [Volume.three]);
  });

  group('SearchRepository', () {
    test("daysOf covers each volume's calendar", () {
      expect(SearchRepository.daysOf(Volume.one), hasLength(366));
      expect(SearchRepository.daysOf(Volume.two), hasLength(365));
    });

    test('indexes once, skips bad files, and finds readings', () async {
      final storage = _CountingStorage();
      final repo = SearchRepository(ReadingRepository(storage));
      expect(repo.isIndexed([Volume.one]), isFalse);

      final results = await repo.search(
        'Quote January 3',
        volumes: [Volume.one],
      );
      expect(repo.isIndexed([Volume.one]), isTrue);
      expect(results.first.month, 1);
      expect(results.first.day, 3);
      expect(
        results.where((r) => r.month == 1 && r.day == 2),
        isEmpty,
        reason: 'the unreadable Jan 2 file is skipped',
      );

      final fetchesAfterIndex = storage.fetches;
      await repo.search('grace', volumes: [Volume.one]);
      expect(storage.fetches, fetchesAfterIndex);
    });

    test('every file failing yields no results rather than an error', () async {
      final storage = _CountingStorage()..failAll = true;
      final repo = SearchRepository(ReadingRepository(storage));
      expect(await repo.search('grace', volumes: [Volume.two]), isEmpty);
      expect(repo.isIndexed([Volume.two]), isTrue);
    });
  });

  group('SearchBloc', () {
    SearchBloc newBloc(SearchRepository repo) {
      final bloc = SearchBloc(searchRepository: repo, debounce: Duration.zero);
      addTearDown(bloc.close);
      return bloc;
    }

    test('starts idle and returns to idle on an empty query', () async {
      final bloc = newBloc(
        SearchRepository(ReadingRepository(_CountingStorage())),
      );
      expect(bloc.state, const SearchIdle(scope: SearchScope.all));
      bloc.add(const SearchQueryChanged('   '));
      expect(await bloc.stream.first, isA<SearchIdle>());
    });

    test('shows loading for a cold index, then results', () async {
      final bloc = newBloc(
        SearchRepository(ReadingRepository(_CountingStorage())),
      )..add(const SearchScopeChanged(SearchScope.one));
      expect(await bloc.stream.first, isA<SearchIdle>());

      bloc.add(const SearchQueryChanged(' grace '));
      final states = await bloc.stream.take(2).toList();
      expect(
        states.first,
        const SearchLoading(query: 'grace', scope: SearchScope.one),
      );
      final loaded = states.last as SearchLoaded;
      expect(loaded.results, isNotEmpty);
      expect(loaded.props, contains(loaded.results));

      // Warm index: the next search skips the loading state.
      bloc.add(const SearchQueryChanged('faithful'));
      expect(
        await bloc.stream.first,
        isA<SearchLoaded>().having((s) => s.query, 'query', 'faithful'),
      );
    });

    test('emits empty and error states', () async {
      final storage = _CountingStorage();
      final bloc = newBloc(SearchRepository(ReadingRepository(storage)))
        ..add(const SearchScopeChanged(SearchScope.three));
      await bloc.stream.first;
      bloc.add(const SearchQueryChanged('zzzzzzzz'));
      expect(
        await bloc.stream.firstWhere((s) => s is SearchEmpty),
        const SearchEmpty(query: 'zzzzzzzz', scope: SearchScope.three),
      );

      final broken = newBloc(
        SearchRepository(
          ReadingRepository(storage),
          matcher: const _ThrowingMatcher(),
        ),
      )..add(const SearchQueryChanged('grace'));
      final error = await broken.stream.firstWhere((s) => s is SearchError);
      expect((error as SearchError).message, contains('Search failed'));
      expect(error.props, contains(error.message));
    });

    test('a newer keystroke cancels the debounced one', () async {
      final bloc = SearchBloc(
        searchRepository: SearchRepository(
          ReadingRepository(_CountingStorage()),
        ),
        debounce: const Duration(milliseconds: 50),
      );
      addTearDown(bloc.close);
      bloc
        ..add(const SearchQueryChanged('gra'))
        ..add(const SearchQueryChanged('grace'));
      final done = await bloc.stream.firstWhere((s) => s is SearchLoaded);
      expect(done.query, 'grace');
      expect(const SearchQueryChanged('a').props, ['a']);
      expect(const SearchScopeChanged(SearchScope.all).props, [
        SearchScope.all,
      ]);
    });
  });
}

class _ThrowingMatcher extends FuzzyMatcher {
  const _ThrowingMatcher();

  @override
  List<SearchResult> search(String query, Iterable<SearchDocument> docs) =>
      throw StateError('index corrupt');
}
