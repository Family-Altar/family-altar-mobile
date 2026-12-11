part of 'search_bloc.dart';

sealed class SearchState extends Equatable {
  const SearchState({required this.query, required this.scope});

  final String query;
  final SearchScope scope;

  @override
  List<Object> get props => [query, scope];
}

/// Nothing has been typed yet.
class SearchIdle extends SearchState {
  const SearchIdle({required super.scope}) : super(query: '');
}

/// A volume is being loaded for the first time.
class SearchLoading extends SearchState {
  const SearchLoading({required super.query, required super.scope});
}

class SearchLoaded extends SearchState {
  const SearchLoaded({
    required this.results,
    required super.query,
    required super.scope,
  });

  final List<SearchResult> results;

  @override
  List<Object> get props => [...super.props, results];
}

class SearchEmpty extends SearchState {
  const SearchEmpty({required super.query, required super.scope});
}

class SearchError extends SearchState {
  const SearchError(this.message, {required super.query, required super.scope});

  final String message;

  @override
  List<Object> get props => [...super.props, message];
}
