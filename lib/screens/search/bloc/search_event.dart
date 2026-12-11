part of 'search_bloc.dart';

sealed class SearchEvent extends Equatable {
  const SearchEvent();

  @override
  List<Object> get props => [];
}

/// The text in the search field changed. Searching is debounced.
class SearchQueryChanged extends SearchEvent {
  const SearchQueryChanged(this.query);

  final String query;

  @override
  List<Object> get props => [query];
}

/// A different volume filter pill was selected. Searches immediately.
class SearchScopeChanged extends SearchEvent {
  const SearchScopeChanged(this.scope);

  final SearchScope scope;

  @override
  List<Object> get props => [scope];
}
