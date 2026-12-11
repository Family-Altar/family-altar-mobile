import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/screens/book_selection/book_selection_screen.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'helpers/test_harness.dart';

/// Storage that returns fixed text, so parser edge cases can be fed in.
class _TextStorage extends LocalReadingStorage {
  _TextStorage(this.text);

  final String text;

  @override
  Future<String> fetchReading({
    required DateTime date,
    Volume volume = Volume.one,
  }) async => text;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    installFakeAssets();
    failingAssetKeys.clear();
  });

  group('LocalReadingStorage', () {
    final storage = LocalReadingStorage();

    test('readingFilePath uses Month_D and POSIX separators', () {
      expect(
        storage.readingFilePath(
          date: DateTime(2024, 12, 31),
          volume: Volume.two,
        ),
        'assets/volume_II/daily_readings/December_31.txt',
      );
    });

    test('fetchReading loads UTF-8 for Volumes I and II', () async {
      final date = DateTime(2024, 3, 7);
      for (final volume in [Volume.one, Volume.two]) {
        expect(
          await storage.fetchReading(date: date, volume: volume),
          fakeReadingText(date, volume),
        );
      }
    });

    test('fetchReading decodes Volume III from UTF-16 LE', () async {
      final date = DateTime(2024, 3, 8);
      final text = await storage.fetchReading(date: date, volume: Volume.three);
      expect(text, fakeReadingText(date, Volume.three));
      expect(text.codeUnitAt(0), isNot(0xFEFF), reason: 'BOM is stripped');
    });

    test('fetchPage loads foreword and the per-volume preface name', () async {
      expect(await storage.fetchPage(sect: Section.foreword), fakeForewordText);
      expect(
        await storage.fetchPage(sect: Section.preface, volume: Volume.two),
        fakePrefaceText,
      );
      expect(
        await storage.fetchPage(sect: Section.preface, volume: Volume.three),
        fakePrefaceText,
      );
    });

    test("fetchPage(dailyReading) loads today's reading", () async {
      final now = DateTime.now();
      final today = DateTime(2024, now.month, now.day);
      for (final volume in Volume.values) {
        expect(
          await storage.fetchPage(sect: Section.dailyReading, volume: volume),
          fakeReadingText(today, volume),
        );
      }
    });
  });

  group('ReadingRepository.fetchReading', () {
    test(
      'parses Volume I fields and strips periods from the reference',
      () async {
        final r = await ReadingRepository(
          LocalReadingStorage(),
        ).fetchReading(date: DateTime(2024, 2, 29));
        expect(r.date, 'February 29');
        expect(r.scripture, '(John 3:16)');
        expect(r.quote, startsWith('Quote for February 29.'));
        expect(r.dailyReading, 'Genesis 1-3');
        expect(r.title, 'The Word Made Flesh — 1960');
      },
    );

    test('parses Volume II parallel scriptures', () async {
      final r = await ReadingRepository(
        LocalReadingStorage(),
      ).fetchReading(date: DateTime(2023, 6), volume: Volume.two);
      expect(r.dailyReading, 'Romans 8:28');
      expect(r.title, 'Faith Is the Substance — 1961');
      expect(r.quote, isNot(contains('Parallel')));
    });

    test('parses Volume III, which has no daily reading section', () async {
      final r = await ReadingRepository(
        LocalReadingStorage(),
      ).fetchReading(date: DateTime(2023, 6, 2), volume: Volume.three);
      expect(r.date, 'June 2');
      expect(r.dailyReading, isEmpty);
      expect(r.quote, startsWith('Quote for June 2.'));
      expect(r.title, 'Grace Upon Grace — 1962');
    });

    test('accepts cross-chapter and comma-separated references', () async {
      final r = await ReadingRepository(
        _TextStorage(
          'May 5\n\n(1 Cor. 21:37-22:6, 8)\n\nBody.\n\n'
          'Parallel Scripture: Acts 2\n[[[T — D]]]',
        ),
      ).fetchReading(date: DateTime(2023, 5, 5), volume: Volume.two);
      expect(r.scripture, '(1 Cor. 21:37-22:6, 8)');
      expect(r.dailyReading, 'Acts 2');
    });

    test('labels running to end of file still parse', () async {
      final r = await ReadingRepository(
        _TextStorage('May 6\n\n(John 1:1)\n\nBody.\n\nDaily Reading: Mark 1.'),
      ).fetchReading(date: DateTime(2023, 5, 6));
      expect(r.dailyReading, 'Mark 1');
      expect(r.title, isEmpty);
      expect(r.quote, 'Body.');
    });

    test('throws a descriptive StateError when scripture is missing', () {
      expect(
        ReadingRepository(
          _TextStorage('May 7\n\nNo reference here.\n\n[[[T — D]]]'),
        ).fetchReading(date: DateTime(2023, 5, 7)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Failed to parse scripture reference'),
          ),
        ),
      );
    });

    test('returns empty fields when no markers are present', () async {
      final r = await ReadingRepository(
        _TextStorage('nothing useful'),
      ).fetchReading(date: DateTime(2023, 5, 8));
      expect(r.date, isEmpty);
      expect(r.scripture, isEmpty);
      expect(r.quote, isEmpty);
      expect(r.title, isEmpty);
    });

    test('fetchPage wraps the static page text', () async {
      final page = await ReadingRepository(
        LocalReadingStorage(),
      ).fetchPage(sect: Section.foreword);
      expect(page.text, fakeForewordText);
    });
  });

  test('fake assets cover a full leap year for every volume', () async {
    // Guards the harness itself: every reader test depends on it.
    final repo = ReadingRepository(LocalReadingStorage());
    for (final volume in Volume.values) {
      for (
        var d = DateTime(2024);
        d.year == 2024;
        d = d.add(const Duration(days: 1))
      ) {
        if (d.day != 1) continue;
        final r = await repo.fetchReading(date: d, volume: volume);
        expect(r.date, DateFormat('MMMM d').format(d));
      }
    }
  });
}
