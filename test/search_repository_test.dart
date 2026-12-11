@Tags(['local'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reads book files from disk (not rootBundle); see
/// daily_reading_parsing_test.dart.
class _DiskReadingStorage extends LocalReadingStorage {
  @override
  Future<String> fetchReading({
    required DateTime date,
    Volume volume = Volume.one,
  }) async {
    final bytes =
        await File(readingFilePath(date: date, volume: volume)).readAsBytes();
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final codeUnits = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        codeUnits.add(bytes[i] | (bytes[i + 1] << 8));
      }
      return String.fromCharCodes(codeUnits);
    }
    return utf8.decode(bytes);
  }
}

void main() {
  final readingRepository = ReadingRepository(_DiskReadingStorage());

  test('daysOf covers every reading in each volume', () {
    expect(SearchRepository.daysOf(Volume.one), hasLength(366));
    expect(SearchRepository.daysOf(Volume.two), hasLength(365));
    expect(SearchRepository.daysOf(Volume.three), hasLength(365));
  });

  for (final volume in Volume.values) {
    test(
      '${volume.displayTitle}: finds each reading by its own title',
      () async {
        final repository = SearchRepository(readingRepository);
        final probe = await readingRepository.fetchReading(
          date: DateTime(2023, 6, 15),
          volume: volume,
        );
        // First few words of the sermon title, as a user would type them.
        final query = probe.title.split(RegExp(r'\s+')).take(3).join(' ');

        final watch = Stopwatch()..start();
        final results = await repository.search(query, volumes: [volume]);
        final indexTime = watch.elapsedMilliseconds;
        watch.reset();
        await repository.search('${query}x', volumes: [volume]);
        // Printed so search cost can be tracked as the matcher evolves.
        // ignore: avoid_print
        print(
          '${volume.displayTitle}: index ${indexTime}ms, '
          'warm search ${watch.elapsedMilliseconds}ms',
        );

        expect(repository.isIndexed([volume]), isTrue);
        expect(
          results.where((r) => r.month == 6 && r.day == 15),
          isNotEmpty,
          reason: 'query "$query" should find June 15',
        );
        expect(results.first.kind.index, lessThan(MatchKind.fuzzy.index));
      },
    );
  }

  test('fuzzy search across all volumes keeps exact matches first', () async {
    final repository = SearchRepository(readingRepository);
    final results = await repository.search('faith', volumes: Volume.values);
    final kinds = results.map((r) => r.kind.index).toList();
    expect(kinds, orderedEquals([...kinds]..sort()));
    expect(results.first.kind, MatchKind.exact);
  });
}
