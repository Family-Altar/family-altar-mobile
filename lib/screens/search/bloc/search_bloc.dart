import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/screens/search/domain/search_scope.dart';

part 'search_event.dart';
part 'search_state.dart';

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  SearchBloc({
    required this.searchRepository,
    SearchScope initialScope = SearchScope.all,
    this.debounce = const Duration(milliseconds: 300),
  }) : super(SearchIdle(scope: initialScope)) {
    // One handler for both events, restartable: any new keystroke or pill
    // tap cancels the search in flight, so stale results never land.
    on<SearchEvent>(_onEvent, transformer: restartable());
  }

  final SearchRepository searchRepository;
  final Duration debounce;

  Future<void> _onEvent(SearchEvent event, Emitter<SearchState> emit) async {
    final (query, scope) = switch (event) {
      SearchQueryChanged(:final query) => (query.trim(), state.scope),
      SearchScopeChanged(:final scope) => (state.query, scope),
    };

    if (query.isEmpty) {
      emit(SearchIdle(scope: scope));
      return;
    }

    if (event is SearchQueryChanged) {
      await Future<void>.delayed(debounce);
      // A newer event restarted the handler while we waited.
      if (emit.isDone) return;
    }

    if (!searchRepository.isIndexed(scope.volumes)) {
      emit(SearchLoading(query: query, scope: scope));
    }

    try {
      final results = await searchRepository.search(
        query,
        volumes: scope.volumes,
      );
      if (results.isEmpty) {
        emit(SearchEmpty(query: query, scope: scope));
      } else {
        emit(SearchLoaded(results: results, query: query, scope: scope));
      }
    } on Object catch (e) {
      emit(SearchError('Search failed: $e', query: query, scope: scope));
    }
  }
}
