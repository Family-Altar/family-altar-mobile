import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/screens/search/domain/fuzzy_matcher.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/screens/search/search_screen.dart';
import 'package:family_altar/screens/search/widgets/search_result_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

class _ThrowingMatcher extends FuzzyMatcher {
  const _ThrowingMatcher();

  @override
  List<SearchResult> search(String query, Iterable<SearchDocument> docs) =>
      throw StateError('index corrupt');
}

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeAssets();
  });

  Future<ReadingBloc> pumpSearch(
    WidgetTester tester, {
    SearchRepository? repository,
  }) async {
    tester.view
      ..physicalSize = const Size(1000, 2000)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bloc = await loadedReadingBloc(tester);
    final router = await pumpApp(
      tester,
      readingBloc: bloc,
      searchRepository: repository,
      routes: {'/search': (_) => const SearchScreenProvider()},
    );
    router.push('/search').ignore();
    await settle(tester);
    return bloc;
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pump(const Duration(milliseconds: 400));
    await pumpUntil(
      tester,
      () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
      maxPumps: 400,
    );
    await settle(tester);
  }

  testWidgets('starts with a hint and all scopes', (tester) async {
    await pumpSearch(tester);
    expect(
      find.textContaining('Search across the daily readings'),
      findsOneWidget,
    );
    for (final label in ['All', 'Volume I', 'Volume II', 'Volume III']) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
  });

  testWidgets('a unique query finds one result and opens it', (tester) async {
    final bloc = await pumpSearch(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume I'));
    await settle(tester);
    await search(tester, 'february 29');

    expect(find.text('1 result'), findsOneWidget);
    expect(find.byType(SearchResultTile), findsOneWidget);
    await tester.tap(find.byType(SearchResultTile));
    await settle(tester);
    expect(find.textContaining('stub:/reader extra:'), findsOneWidget);
    expect(find.textContaining('-02-29'), findsOneWidget);
    expect(bloc.currentVolume, Volume.one);
  });

  testWidgets('opening a result from another volume switches to it', (
    tester,
  ) async {
    final bloc = await pumpSearch(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume II'));
    await settle(tester);
    await search(tester, 'january 5');
    expect(find.text('1 result'), findsOneWidget);
    await tester.tap(find.byType(SearchResultTile));
    await settle(tester);
    await pumpUntil(tester, () => bloc.currentVolume == Volume.two);
  });

  testWidgets('long quotes are trimmed to the first match', (tester) async {
    await pumpSearch(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume III'));
    await settle(tester);
    await search(tester, 'abounds');
    expect(find.text('365 results'), findsOneWidget);
    expect(find.textContaining('…', findRichText: true), findsWidgets);
  });

  testWidgets('parallel scripture matches are shown', (tester) async {
    await pumpSearch(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume II'));
    await settle(tester);
    await search(tester, 'romans');
    expect(
      find.textContaining('Romans 8:28', findRichText: true),
      findsWidgets,
    );
  });

  testWidgets('no matches, then clear returns to the hint', (tester) async {
    await pumpSearch(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume I'));
    await settle(tester);
    await search(tester, 'zzzzzzzz');
    expect(find.text('No readings match “zzzzzzzz”.'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear'));
    await settle(tester);
    expect(
      find.textContaining('Search across the daily readings'),
      findsOneWidget,
    );
  });

  testWidgets('errors are shown', (tester) async {
    final repo = SearchRepository(
      fakeReadingRepository(),
      matcher: const _ThrowingMatcher(),
    );
    await pumpSearch(tester, repository: repo);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume I'));
    await settle(tester);
    await search(tester, 'grace');
    expect(find.textContaining('Search failed'), findsOneWidget);
  });

  testWidgets('back button pops', (tester) async {
    await pumpSearch(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    expect(find.textContaining('stub:/ '), findsOneWidget);
  });
}
