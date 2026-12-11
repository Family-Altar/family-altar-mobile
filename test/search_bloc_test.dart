import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/search/bloc/search_bloc.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/screens/search/domain/search_scope.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSearchRepository extends SearchRepository {
  _FakeSearchRepository() : super(ReadingRepository(LocalReadingStorage()));

  final calls = <(String, List<Volume>)>[];
  List<SearchResult> results = const [];
  Exception? error;

  @override
  bool isIndexed(Iterable<Volume> volumes) => true;

  @override
  Future<List<SearchResult>> search(
    String query, {
    required Iterable<Volume> volumes,
  }) async {
    calls.add((query, volumes.toList()));
    if (error != null) throw error!;
    return results;
  }
}

void main() {
  late _FakeSearchRepository repository;
  late SearchBloc bloc;

  setUp(() {
    repository = _FakeSearchRepository();
    bloc = SearchBloc(
      searchRepository: repository,
      debounce: const Duration(milliseconds: 20),
    );
  });

  tearDown(() => bloc.close());

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('debounces typing into a single search', () async {
    bloc
      ..add(const SearchQueryChanged('g'))
      ..add(const SearchQueryChanged('gr'))
      ..add(const SearchQueryChanged('grace'));
    await settle();

    expect(repository.calls, hasLength(1));
    expect(repository.calls.single.$1, 'grace');
    expect(repository.calls.single.$2, Volume.values);
    expect(bloc.state, isA<SearchEmpty>());
  });

  test('changing scope re-runs the current query immediately', () async {
    bloc.add(const SearchQueryChanged('grace'));
    await settle();
    bloc.add(const SearchScopeChanged(SearchScope.two));
    await Future<void>.delayed(Duration.zero);

    expect(repository.calls.last.$1, 'grace');
    expect(repository.calls.last.$2, [Volume.two]);
    expect(bloc.state.scope, SearchScope.two);
  });

  test('clearing the query returns to idle without searching', () async {
    bloc.add(const SearchQueryChanged('  '));
    await settle();

    expect(repository.calls, isEmpty);
    expect(bloc.state, isA<SearchIdle>());
  });

  test('repository failures surface as SearchError', () async {
    repository.error = Exception('boom');
    bloc.add(const SearchQueryChanged('grace'));
    await settle();

    expect(bloc.state, isA<SearchError>());
  });
}
