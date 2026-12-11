import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/screens/search/bloc/search_bloc.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/screens/search/domain/search_scope.dart';
import 'package:family_altar/screens/search/widgets/scope_pills.dart';
import 'package:family_altar/screens/search/widgets/search_result_tile.dart';
import 'package:family_altar/theme/app_colors.dart';
import 'package:family_altar/theme/app_fonts.dart';
import 'package:family_altar/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SearchScreenProvider extends StatelessWidget {
  const SearchScreenProvider({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create:
          (context) =>
              SearchBloc(searchRepository: context.read<SearchRepository>()),
      child: const SearchScreen(),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openResult(SearchResult result) {
    FocusScope.of(context).unfocus();
    final date = result.readerDate();
    final readingBloc = context.read<ReadingBloc>();
    if (result.volume != readingBloc.currentVolume) {
      // Pass the date so the volume switch loads the same day the reader
      // is about to open, rather than the previously shown day.
      readingBloc.add(SwitchVolumeEvent(result.volume, date: date));
    }
    context.push('/reader', extra: date);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.backgroundColor,
      appBar: AppBar(
        toolbarHeight: 48,
        backgroundColor: context.read<ReadingBloc>().currentVolume.appBarColor(
          isDark: context.isDarkMode,
        ),
        title: Text(
          'Search',
          style: AppFonts.bold(
            context,
          ).copyWith(color: context.appBarTitleColor),
        ),
        leading: IconButton(
          onPressed: context.pop,
          icon: Icon(
            Icons.arrow_back,
            color: context.appBarLeadingIconColor,
            size: AppIcons.getIconSize(IconSize.medium),
          ),
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 12),
          BlocSelector<SearchBloc, SearchState, SearchScope>(
            selector: (state) => state.scope,
            builder:
                (context, scope) => ScopePills(
                  selected: scope,
                  onSelected:
                      (scope) => context.read<SearchBloc>().add(
                        SearchScopeChanged(scope),
                      ),
                ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _SearchField(controller: _controller),
          ),
          Expanded(child: _Results(onResultTap: _openResult)),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: context.calendarCellBorder.withValues(alpha: 0.5),
      ),
    );

    return TextField(
      controller: controller,
      autofocus: true,
      textInputAction: TextInputAction.search,
      cursorColor: context.accent,
      style: AppFonts.normal(context),
      onChanged:
          (value) => context.read<SearchBloc>().add(SearchQueryChanged(value)),
      decoration: InputDecoration(
        hintText: 'Search readings',
        hintStyle: AppFonts.normal(
          context,
        ).copyWith(color: context.calendarDayTextSecondary),
        prefixIcon: Icon(Icons.search, color: context.textColor),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder:
              (context, value, _) =>
                  value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                        tooltip: 'Clear',
                        icon: Icon(Icons.close, color: context.textColor),
                        onPressed: () {
                          controller.clear();
                          context.read<SearchBloc>().add(
                            const SearchQueryChanged(''),
                          );
                        },
                      ),
        ),
        filled: true,
        fillColor: context.backgroundColor,
        isDense: true,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: context.accent, width: 1.5),
        ),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.onResultTap});

  final ValueChanged<SearchResult> onResultTap;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SearchBloc, SearchState>(
      builder: (context, state) {
        return switch (state) {
          SearchIdle() => const _Message(
            icon: Icons.search,
            text:
                'Search across the daily readings by word, '
                'scripture, or sermon title.',
          ),
          SearchLoading() => Center(
            child: CircularProgressIndicator(color: context.accent),
          ),
          SearchEmpty(:final query) => _Message(
            icon: Icons.search_off,
            text: 'No readings match “$query”.',
          ),
          SearchError(:final message) => _Message(
            icon: Icons.error_outline,
            text: message,
          ),
          SearchLoaded(:final results) => ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: results.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    results.length == 1
                        ? '1 result'
                        : '${results.length} results',
                    style: AppFonts.normal(
                      context,
                      size: FontSize.small,
                    ).copyWith(color: context.calendarDayTextSecondary),
                  ),
                );
              }
              final result = results[index - 1];
              return SearchResultTile(
                result: result,
                onTap: () => onResultTap(result),
              );
            },
          ),
        };
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = context.calendarDayTextSecondary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: color),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppFonts.normal(context).copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
