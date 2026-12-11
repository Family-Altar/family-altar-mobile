import 'dart:convert';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/reader/cubit/highlight_cubit.dart';
import 'package:family_altar/screens/reader/domain/text_highlight.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _h(String id, int s, int e, {String? note}) => {
  'id': id,
  's': s,
  'e': e,
  'c': 'yellow',
  'tx': 'snip $id',
  if (note != null) 'n': note,
};

Future<Map<String, dynamic>> _stored([String key = 'highlights']) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(key);
  return raw == null ? {} : json.decode(raw) as Map<String, dynamic>;
}

/// The stored highlight list for [day]/[field].
Future<List<Map<String, dynamic>>> _field(String day, String field) async {
  final days = await _stored();
  final fields = days[day] as Map<String, dynamic>;
  return (fields[field] as List<dynamic>).cast<Map<String, dynamic>>();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('loadAllHighlights', () {
    test('returns entries for every day, newest first', () async {
      SharedPreferences.setMockInitialValues({
        'highlights_v2': json.encode({
          '01-05': {
            'quote': [_h('a', 0, 3)],
            'unknownField': [_h('z', 0, 1)],
          },
          '03-10': {
            'title': [_h('b', 1, 2, note: 'n')],
          },
        }),
      });

      final entries = await loadAllHighlights(Volume.two);
      expect(entries.map((e) => e.highlight.id), ['b', 'a']);
      expect(entries.first.field, HighlightField.title);
      expect(entries.first.date.month, 3);
      expect(entries.first.highlight.note, 'n');
      expect(await loadAllHighlights(Volume.one), isEmpty);
    });

    test('migrates legacy full-date keys, merging same-day lists', () async {
      SharedPreferences.setMockInitialValues({
        'highlights': json.encode({
          '2024-01-05': {
            'quote': [_h('a', 0, 3)],
          },
          '2025-01-05': {
            'quote': [_h('b', 5, 8)],
            'title': [_h('c', 0, 1)],
          },
          '02-02': {
            'quote': [_h('d', 0, 1)],
          },
        }),
      });

      final entries = await loadAllHighlights(Volume.one);
      expect(entries.map((e) => e.highlight.id).toSet(), {'a', 'b', 'c', 'd'});

      expect((await _stored()).keys.toSet(), {'01-05', '02-02'});
      expect(await _field('01-05', 'quote'), hasLength(2));
    });

    test('corrupt storage yields an empty list', () async {
      SharedPreferences.setMockInitialValues({'highlights': '{nope'});
      expect(await loadAllHighlights(Volume.one), isEmpty);
    });
  });

  group('entry mutations', () {
    late HighlightListEntry entry;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'highlights': json.encode({
          '04-01': {
            'quote': [_h('a', 0, 3), _h('b', 5, 9)],
            'title': [_h('c', 0, 2)],
          },
        }),
      });
      entry = (await loadAllHighlights(
        Volume.one,
      )).firstWhere((e) => e.highlight.id == 'a');
    });

    test('changeHighlightEntryColor updates only that highlight', () async {
      await changeHighlightEntryColor(Volume.one, entry, 'blue');
      final quote = await _field('04-01', 'quote');
      expect(quote[0]['c'], 'blue');
      expect(quote[1]['c'], 'yellow');
    });

    test('setHighlightEntryNote sets and clears notes', () async {
      await setHighlightEntryNote(Volume.one, entry, 'remember');
      var quote = await _field('04-01', 'quote');
      expect(quote[0]['n'], 'remember');

      await setHighlightEntryNote(Volume.one, entry, null);
      quote = await _field('04-01', 'quote');
      expect(quote[0].containsKey('n'), isFalse);
    });

    test('removeHighlightEntry prunes empty fields and days', () async {
      final all = await loadAllHighlights(Volume.one);
      for (final e in all) {
        await removeHighlightEntry(Volume.one, e);
        if (e.highlight.id == 'a') {
          expect((await _field('04-01', 'quote')).single['id'], 'b');
        }
      }
      expect(await _stored(), isEmpty);
    });

    test('mutating a day that no longer exists is a no-op', () async {
      await clearAllHighlights(Volume.one);
      await removeHighlightEntry(Volume.one, entry);
      expect(await _stored(), isEmpty);
    });
  });

  group('HighlightCubit', () {
    test('ignores unknown fields and empty lists when loading', () async {
      SharedPreferences.setMockInitialValues({
        'highlights': json.encode({
          '06-06': {
            'bogus': [_h('x', 0, 1)],
            'quote': <Object>[],
            'title': [_h('t', 0, 1)],
          },
        }),
      });
      final cubit = HighlightCubit();
      addTearDown(cubit.close);
      await cubit.loadForDate(date: DateTime(2031, 6, 6), volume: Volume.one);
      expect(cubit.state.highlightsByField.keys, [HighlightField.title]);
    });

    test('removing the last highlight drops the day from storage', () async {
      final cubit = HighlightCubit();
      addTearDown(cubit.close);
      await cubit.loadForDate(date: DateTime(2024, 6, 7), volume: Volume.one);
      await cubit.addHighlight(
        field: HighlightField.quote,
        start: 0,
        end: 2,
        colorId: 'green',
        snippet: 'ab',
        id: 'fixed',
      );
      expect(cubit.state.forField(HighlightField.quote).single.id, 'fixed');
      expect((await _stored()).keys, ['06-07']);

      await cubit.removeHighlight(
        field: HighlightField.quote,
        highlight: cubit.state.forField(HighlightField.quote).single,
      );
      expect(await _stored(), isEmpty);
      expect(
        cubit.state.copyWith(currentVolume: Volume.two).currentVolume,
        Volume.two,
      );
    });
  });

  group('TextHighlight', () {
    test('legacy JSON without id derives a stable one', () {
      final h = TextHighlight.fromJson(const {'s': 1, 'e': 4, 'c': 'pink'});
      expect(h.id, '1-4-pink');
      expect(h.snippet, isEmpty);
      expect(h.toJson().containsKey('n'), isFalse);
    });

    test('field keys round trip', () {
      for (final f in HighlightField.values) {
        expect(HighlightField.fromStorageKey(f.storageKey), f);
        expect(f.displayLabel, isNotEmpty);
      }
      expect(HighlightField.fromStorageKey('nope'), isNull);
      expect(generateHighlightId(), isNot(generateHighlightId()));
    });
  });
}
