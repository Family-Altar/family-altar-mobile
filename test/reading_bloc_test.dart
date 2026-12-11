import 'dart:convert';

import 'package:family_altar/models/reading_entry.dart';
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:family_altar/utils/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

/// Serves synthetic readings, throwing for any date in [failing].
class _FlakyStorage extends LocalReadingStorage {
  final Set<DateTime> failing = {};
  int fetchCount = 0;

  @override
  Future<String> fetchReading({
    required DateTime date,
    Volume volume = Volume.one,
  }) async {
    fetchCount++;
    if (failing.contains(date)) throw Exception('missing $date');
    return fakeReadingText(date, volume);
  }
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

String _key(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

const _reading = Reading(
  date: 'd',
  scripture: 's',
  quote: 'q',
  dailyReading: 'r',
  title: 't',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FlakyStorage storage;

  ReadingBloc newBloc({Volume volume = Volume.one}) {
    final bloc = ReadingBloc(
      readingRepository: ReadingRepository(storage),
      initialVolume: volume,
    );
    addTearDown(bloc.close);
    return bloc;
  }

  Future<ReadingState> settle(ReadingBloc bloc, ReadingEvent event) async {
    final next = bloc.stream.firstWhere(
      (s) => s is ReadingLoaded || s is ReadingError,
    );
    bloc.add(event);
    return next;
  }

  Future<ReadingLoaded> load(ReadingBloc bloc, DateTime date) async =>
      await settle(bloc, LoadReadingEvent(date: date)) as ReadingLoaded;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = _FlakyStorage();
  });

  group('loading', () {
    test('emits loading then loaded, and remembers the day', () async {
      final bloc = newBloc();
      final date = DateTime(2024, 4, 10, 15, 30);
      final states = <ReadingState>[];
      final sub = bloc.stream.listen(states.add);

      final loaded = await load(bloc, date);
      await sub.cancel();

      expect(states.first, isA<ReadingLoading>());
      expect(loaded.currentDate, DateTime(2024, 4, 10));
      expect(loaded.reading.date, 'April 10');
      expect(loaded.currentVolume, Volume.one);
      expect(await Utils.getLastAccessedDay(), DateTime(2024, 4, 10));
    });

    test('emits ReadingError when the reading cannot be fetched', () async {
      final bloc = newBloc();
      storage.failing.add(DateTime(2024, 4, 10));
      final state = await settle(
        bloc,
        LoadReadingEvent(date: DateTime(2024, 4, 10)),
      );
      expect(
        state,
        isA<ReadingError>().having(
          (e) => e.message,
          'message',
          contains('Failed to load reading'),
        ),
      );
    });

    test('prefetches neighbors so navigation hits the cache', () async {
      final bloc = newBloc();
      await load(bloc, DateTime(2024, 4, 10));
      final before = storage.fetchCount;

      final next = await settle(bloc, const NextReadingEvent());
      expect((next as ReadingLoaded).currentDate, DateTime(2024, 4, 11));
      // Apr 11 came from the cache; only Apr 12 was prefetched.
      expect(storage.fetchCount, before + 1);
    });
  });

  group('navigation', () {
    test('next and previous move one day at a time', () async {
      final bloc = newBloc();
      await load(bloc, DateTime(2024, 12, 31));

      final next = await settle(bloc, const NextReadingEvent());
      expect((next as ReadingLoaded).currentDate, DateTime(2025));
      expect(next.reading.date, 'January 1');

      final prev = await settle(bloc, const PreviousReadingEvent());
      expect((prev as ReadingLoaded).currentDate, DateTime(2024, 12, 31));
    });

    test('next/previous are ignored before anything is loaded', () async {
      final bloc =
          newBloc()
            ..add(const NextReadingEvent())
            ..add(const PreviousReadingEvent())
            ..add(MarkAsUnreadEvent(DateTime(2024)))
            ..add(ToggleDayEvent(DateTime(2024)));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state, isA<ReadingInitial>());
    });

    test('next/previous emit errors when the fetch fails', () async {
      final bloc = newBloc();
      await load(bloc, DateTime(2024, 6, 10));
      storage.failing.addAll([DateTime(2024, 6, 12), DateTime(2024, 6, 8)]);

      // Jun 11 was prefetched; Jun 12 fails on the next hop.
      await settle(bloc, const NextReadingEvent());
      final err = await settle(bloc, const NextReadingEvent());
      expect(
        (err as ReadingError).message,
        contains('Failed to load next reading'),
      );

      final bloc2 = newBloc();
      await load(bloc2, DateTime(2024, 6, 10));
      await settle(bloc2, const PreviousReadingEvent());
      final err2 = await settle(bloc2, const PreviousReadingEvent());
      expect(
        (err2 as ReadingError).message,
        contains('Failed to load previous reading'),
      );
    });
  });

  group('progress', () {
    test('mark read / unread / toggle persist across blocs', () async {
      final day = DateTime(2024, 8);
      final bloc = newBloc();
      await load(bloc, day);

      bloc.add(MarkAsReadEvent(day));
      var s = await bloc.stream.first as ReadingLoaded;
      expect(s.getStatus(day), ReadingStatus.completed);
      expect(s.isCurrentDayRead(), isTrue);

      bloc.add(ToggleDayEvent(day));
      s = await bloc.stream.first as ReadingLoaded;
      expect(s.getStatus(day), ReadingStatus.missed);

      bloc.add(ToggleDayEvent(day));
      s = await bloc.stream.first as ReadingLoaded;
      expect(s.getStatus(day), ReadingStatus.completed);

      final reloaded = await load(newBloc(), day);
      expect(reloaded.getEntry(day)?.status, ReadingStatus.completed);

      bloc.add(MarkAsUnreadEvent(day));
      s = await bloc.stream.first as ReadingLoaded;
      expect(s.getEntry(day), isNull);
    });

    test('days since first launch are auto-marked missed', () async {
      final today = _today();
      final startOfYear = DateTime(today.year);
      final yesterday = today.subtract(const Duration(days: 1));
      SharedPreferences.setMockInitialValues({
        'first_launch_date': startOfYear.toIso8601String(),
        'reading_entries': json.encode({
          // An "upcoming" entry in the past gets converted to missed.
          _key(startOfYear):
              ReadingEntry(
                date: startOfYear,
                status: ReadingStatus.upcoming,
              ).toJson(),
          _key(yesterday):
              ReadingEntry(
                date: yesterday,
                status: ReadingStatus.completed,
              ).toJson(),
        }),
      });

      final s = await load(newBloc(), today);
      final elapsed = today.difference(startOfYear).inDays;
      if (elapsed >= 2) {
        expect(s.getStatus(startOfYear), ReadingStatus.missed);
        expect(s.getTotalCompletedDaysCount(), 1);
        expect(s.getTotalMissedDaysCount(), elapsed - 1);
        expect(s.getMissedEntries(), hasLength(elapsed - 1));
        expect(s.getCompletedEntries().single.date, yesterday);
        expect(s.getTotalEntriesCount(), elapsed);
      }
      expect(s.firstLaunchDate, startOfYear);
      expect(s.getDaysSinceFirstLaunch(), elapsed + 1);
    });

    test('initializeFirstLaunchDate only writes once', () async {
      final bloc = newBloc(volume: Volume.two);
      await bloc.initializeFirstLaunchDate();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('first_launch_date_v2'), isNotNull);

      await prefs.setString('first_launch_date_v2', '2020-01-01T00:00:00');
      await bloc.initializeFirstLaunchDate();
      expect(prefs.getString('first_launch_date_v2'), '2020-01-01T00:00:00');
    });

    test('corrupt stored progress is treated as empty', () async {
      SharedPreferences.setMockInitialValues({
        'reading_entries': '{not json',
        'first_launch_date': 'garbage',
      });
      final bloc = newBloc();
      // `_loadEntries` swallows the bad entry; first launch falls back
      // to today.
      final s = await settle(bloc, LoadReadingEvent(date: _today()));
      expect(s, isA<ReadingLoaded>());
      expect((s as ReadingLoaded).firstLaunchDate, _today());
    });

    test('well-formed JSON of the wrong shape is treated as empty', () async {
      // Regression: the cast failure is a TypeError, not an Exception, and
      // used to escape, leaving the reader stuck loading.
      SharedPreferences.setMockInitialValues({'reading_entries': '{"x": 1}'});
      final s = await settle(newBloc(), LoadReadingEvent(date: _today()));
      expect(s, isA<ReadingLoaded>());
      expect((s as ReadingLoaded).entries, isEmpty);
    });

    test('reset clears entries and restarts the first launch date', () async {
      final day = DateTime(2024, 8, 2);
      SharedPreferences.setMockInitialValues({
        'first_launch_date': DateTime(2020).toIso8601String(),
      });
      final bloc = newBloc();
      await load(bloc, day);
      bloc.add(MarkAsReadEvent(day));
      await bloc.stream.first;

      bloc.add(const ResetReadingProgressEvent());
      final s = await bloc.stream.first as ReadingLoaded;
      expect(s.getEntry(day), isNull);
      expect(s.firstLaunchDate, _today());
      expect(await Utils.getLastAccessedDay(), isNull);
    });

    test('reset before loading only clears storage', () async {
      SharedPreferences.setMockInitialValues({'reading_entries': '{}'});
      final bloc = newBloc()..add(const ResetReadingProgressEvent());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bloc.state, isA<ReadingInitial>());
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('reading_entries'), isNull);
    });
  });

  group('volumes', () {
    test('switching keeps the current day and saves the choice', () async {
      final bloc = newBloc();
      await load(bloc, DateTime(2024, 9, 9));

      final s = await settle(bloc, const SwitchVolumeEvent(Volume.three));
      expect(bloc.currentVolume, Volume.three);
      expect((s as ReadingLoaded).currentVolume, Volume.three);
      expect(s.currentDate, DateTime(2024, 9, 9));
      expect(s.reading.dailyReading, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('active_volume'), Volume.three.index);
    });

    test('switching with an explicit date loads that date', () async {
      final bloc = newBloc();
      await load(bloc, DateTime(2024, 9, 9));
      final s = await settle(
        bloc,
        SwitchVolumeEvent(Volume.two, date: DateTime(2024, 1, 2)),
      );
      expect((s as ReadingLoaded).currentDate, DateTime(2024, 1, 2));
    });

    test('switching to the active volume does nothing', () async {
      final bloc = newBloc()..add(const SwitchVolumeEvent(Volume.one));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bloc.state, isA<ReadingInitial>());
    });

    test('progress is namespaced per volume', () async {
      final day = DateTime(2024, 10);
      final bloc = newBloc();
      await load(bloc, day);
      bloc.add(MarkAsReadEvent(day));
      await bloc.stream.first;

      final s = await settle(bloc, const SwitchVolumeEvent(Volume.two));
      expect((s as ReadingLoaded).getEntry(day), isNull);
    });
  });

  group('ReadingLoaded', () {
    final today = _today();
    final state = ReadingLoaded(
      reading: _reading,
      currentDate: today,
      entries: const {},
      firstLaunchDate: today,
      currentVolume: Volume.one,
    );

    test('derives status for days without an entry', () {
      expect(
        state.getStatus(today.subtract(const Duration(days: 3))),
        ReadingStatus.upcoming,
        reason: 'before first launch',
      );
      expect(state.getStatus(today), ReadingStatus.upcoming);
      expect(
        state
            .copyWith(firstLaunchDate: DateTime(2000))
            .getStatus(today.subtract(const Duration(days: 1))),
        ReadingStatus.missed,
      );
      expect(state.isCurrentDayRead(), isFalse);
      expect(state.getDaysSinceFirstLaunch(), 1);
    });

    test('copyWith and equality', () {
      expect(state.copyWith(), state);
      expect(state.copyWith(currentVolume: Volume.two), isNot(state));
      final other = state.copyWith(
        reading: _reading,
        currentDate: DateTime(2000),
        entries: {},
      );
      expect(other.currentDate, DateTime(2000));
    });
  });

  test('events compare by value', () {
    expect(
      const SwitchVolumeEvent(Volume.two),
      const SwitchVolumeEvent(Volume.two),
    );
    expect(SwitchVolumeEvent(Volume.two, date: DateTime(2024)).props, [
      Volume.two,
      DateTime(2024),
    ]);
    expect(LoadReadingEvent(date: DateTime(2024)).props, [DateTime(2024)]);
    expect(MarkAsReadEvent(DateTime(2024)).props, [DateTime(2024)]);
    expect(MarkAsUnreadEvent(DateTime(2024)).props, [DateTime(2024)]);
    expect(ToggleDayEvent(DateTime(2024)).props, [DateTime(2024)]);
    expect(const NextReadingEvent().props, isEmpty);
    expect(const ReadingError('x').props, ['x']);
    expect(ReadingInitial().props, isEmpty);
  });
}
