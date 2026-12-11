import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/screens/book_selection/book_selection_screen.dart';
import 'package:family_altar/screens/foreword_preface/bloc/foreword_preface_bloc.dart';
import 'package:family_altar/screens/reader/domain/page.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:family_altar/theme/bloc/theme_bloc.dart';
import 'package:family_altar/theme/bloc/theme_event.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PageStorage extends LocalReadingStorage {
  final Set<Section> failing = {};
  final List<Section> fetched = [];

  @override
  Future<String> fetchPage({
    required Section sect,
    Volume volume = Volume.one,
  }) async {
    fetched.add(sect);
    if (failing.contains(sect)) throw Exception('missing $sect');
    return '${volume.displayTitle} ${sect.displayName}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ThemeBloc', () {
    ThemeBloc newBloc() {
      final bloc = ThemeBloc();
      addTearDown(bloc.close);
      return bloc;
    }

    test('starts in system mode at the default font size', () {
      final s = newBloc().state;
      expect(s.themeMode, ThemeMode.system);
      expect(s.readingFontSize, 16);
      expect(s.lightTheme.brightness, Brightness.light);
      expect(s.darkTheme.brightness, Brightness.dark);
    });

    test('initialize restores saved mode and font size', () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': ThemeMode.dark.index,
        'reading_font_size': 20.0,
      });
      final bloc = newBloc()..add(const ThemeInitializeEvent());
      final s = await bloc.stream.first;
      expect(s.themeMode, ThemeMode.dark);
      expect(s.isDarkMode, isTrue);
      expect(s.readingFontSize, 20);
    });

    test('initialize ignores an out-of-range saved mode', () async {
      SharedPreferences.setMockInitialValues({'theme_mode': 99});
      final bloc = newBloc()..add(const ThemeInitializeEvent());
      final s = await bloc.stream.first;
      expect(s.themeMode, ThemeMode.system);
    });

    test('toggle cycles system -> dark -> light -> dark', () async {
      final bloc = newBloc()..add(const ThemeToggleEvent());
      var s = await bloc.stream.first;
      expect(s.themeMode, ThemeMode.dark);
      bloc.add(const ThemeToggleEvent());
      s = await bloc.stream.first;
      expect(s.themeMode, ThemeMode.light);
      bloc.add(const ThemeToggleEvent());
      s = await bloc.stream.first;
      expect(s.themeMode, ThemeMode.dark);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('theme_mode'), ThemeMode.dark.index);
    });

    test('set theme and clamp font size', () async {
      final bloc = newBloc()..add(const ThemeSetEvent(ThemeMode.light));
      expect((await bloc.stream.first).themeMode, ThemeMode.light);

      bloc.add(const ThemeReadingFontSizeChanged(100));
      expect((await bloc.stream.first).readingFontSize, 28);
      bloc.add(const ThemeReadingFontSizeChanged(1));
      expect((await bloc.stream.first).readingFontSize, 12);
    });

    test('ThemeState.currentTheme follows mode', () {
      final s = newBloc().state;
      expect(s.copyWith(themeMode: ThemeMode.light).currentTheme, s.lightTheme);
      expect(s.copyWith(themeMode: ThemeMode.dark).currentTheme, s.darkTheme);
      expect(s.copyWith(isDarkMode: true).currentTheme, s.darkTheme);
      expect(s.currentTheme, s.lightTheme);
      final custom = ThemeData();
      expect(
        s.copyWith(lightTheme: custom, darkTheme: custom).lightTheme,
        custom,
      );
    });

    test('events compare by value', () {
      expect(const ThemeSetEvent(ThemeMode.dark).props, [ThemeMode.dark]);
      expect(const ThemeReadingFontSizeChanged(3).props, [3]);
      expect(const ThemeToggleEvent().props, isEmpty);
    });
  });

  group('ForewordPrefaceBloc', () {
    late _PageStorage storage;

    ForewordPrefaceBloc newBloc(Volume volume) {
      final bloc = ForewordPrefaceBloc(
        readingRepository: ReadingRepository(storage),
        volume: volume,
      );
      addTearDown(bloc.close);
      return bloc;
    }

    setUp(() => storage = _PageStorage());

    test('section order: only Volume I has a foreword', () {
      expect(ForewordPrefaceBloc.orderedSectionsFor(Volume.one), [
        Section.foreword,
        Section.preface,
        Section.dailyReading,
      ]);
      for (final v in [Volume.two, Volume.three]) {
        expect(ForewordPrefaceBloc.orderedSectionsFor(v), [
          Section.preface,
          Section.dailyReading,
        ]);
      }
    });

    test('load, next and previous walk the sections', () async {
      final bloc = newBloc(Volume.one)
        ..add(const LoadPageEvent(sect: Section.foreword));
      final states = await bloc.stream.take(2).toList();
      expect(states.first, isA<PageLoading>());
      var loaded = states.last as PageLoaded;
      expect(loaded.section, Section.foreword);
      expect(loaded.page, const Page(text: 'Volume I Foreword'));
      expect(loaded.hasPrevious, isFalse);
      expect(loaded.hasNext, isTrue);

      bloc.add(const NextPageEvent());
      loaded = await bloc.stream.first as PageLoaded;
      expect(loaded.section, Section.preface);
      expect(loaded.hasPrevious, isTrue);

      bloc.add(const NextPageEvent());
      loaded = await bloc.stream.first as PageLoaded;
      expect(loaded.section, Section.dailyReading);
      expect(loaded.hasNext, isFalse);

      // Already at the end: nothing happens.
      bloc.add(const NextPageEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, loaded);

      bloc.add(const PreviousPageEvent());
      loaded = await bloc.stream.first as PageLoaded;
      expect(loaded.section, Section.preface);

      // Each section fetched exactly once thanks to the cache/prefetch.
      expect(storage.fetched.toSet().length, storage.fetched.length);
    });

    test('previous at the first section does nothing', () async {
      final bloc = newBloc(Volume.two)
        ..add(const LoadPageEvent(sect: Section.preface));
      final loaded = await bloc.stream.take(2).last;
      bloc.add(const PreviousPageEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, loaded);
    });

    test('next/previous before loading are ignored', () async {
      final bloc =
          newBloc(Volume.one)
            ..add(const NextPageEvent())
            ..add(const PreviousPageEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<PageInitial>());
    });

    test('a failed load emits PageError; failed prefetch is ignored', () async {
      storage.failing.addAll([Section.foreword, Section.dailyReading]);
      final bloc = newBloc(Volume.one)
        ..add(const LoadPageEvent(sect: Section.preface));
      final loaded = await bloc.stream.take(2).last;
      expect(loaded, isA<PageLoaded>());

      bloc.add(const PreviousPageEvent());
      final err = await bloc.stream.first;
      expect(
        err,
        isA<PageError>().having(
          (e) => e.message,
          'message',
          contains('Failed'),
        ),
      );
    });

    test('PageLoaded.copyWith', () {
      const s = PageLoaded(
        page: Page(text: 'a'),
        section: Section.preface,
        hasNext: true,
        hasPrevious: false,
      );
      expect(s.copyWith(), s);
      expect(
        s
            .copyWith(
              page: const Page(text: 'b'),
              section: Section.foreword,
              hasNext: false,
              hasPrevious: true,
            )
            .props,
        [const Page(text: 'b'), Section.foreword, false, true],
      );
      expect(const LoadPageEvent(sect: Section.preface).props, [
        Section.preface,
      ]);
    });
  });

  test('Section display names', () {
    expect(Section.values.map((s) => s.displayName), [
      'Foreword',
      'Preface',
      'Daily Reading',
    ]);
  });
}
