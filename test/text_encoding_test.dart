import 'dart:convert';
import 'dart:io';

import 'package:family_altar/models/volume.dart';
import 'package:flutter_test/flutter_test.dart';

/// Traces left when text is decoded or saved with the wrong encoding, so
/// that quotes, apostrophes, dashes and accents turn into other characters.
final Map<String, RegExp> _encodingErrors = {
  // UTF-8 punctuation read as Windows-1252: ’ “ ” – — … become â€™ â€œ …
  'garbled quote, apostrophe or dash': RegExp('â(?:€|\u0080)'),
  // UTF-8 accents and symbols read as Windows-1252: é becomes Ã©
  'garbled accent or symbol': RegExp('[ÃÂ][\u0080-\u00BF]'),
  // Windows-1252 punctuation read as Latin-1: ’ becomes U+0092
  'invisible control character': RegExp(
    '[\u0000-\u0008\u000E-\u001F\u007F-\u009F]',
  ),
  'replacement character': RegExp('\uFFFD'),
  // Characters lost in a conversion to ASCII: God’s becomes God?s
  'question mark inside a word': RegExp(r'[A-Za-z]\?[a-z]'),
};

/// Describes every encoding error in [text], with its line for context.
List<String> findEncodingErrors(String text) => [
  for (final (index, line) in const LineSplitter().convert(text).indexed)
    for (final MapEntry(key: name, value: pattern) in _encodingErrors.entries)
      for (final match in pattern.allMatches(line))
        'line ${index + 1}: $name in "${_context(line, match)}"',
];

String _context(String line, Match match) => line.substring(
  (match.start - 15).clamp(0, line.length),
  (match.end + 15).clamp(0, line.length),
);

/// Decodes a book file strictly, so malformed UTF-8 throws rather than being
/// replaced. Volume III's daily readings are UTF-16 LE with a BOM.
String _decode(List<int> bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        bytes[i] | (bytes[i + 1] << 8),
    ]);
  }
  return utf8.decode(bytes);
}

void main() {
  group('findEncodingErrors', () {
    test('accepts correct punctuation and accents', () {
      const text = 'God’s “Word” — 1957–58… It\'s "so"?\nJairus’ café, naïve';
      expect(findEncodingErrors(text), isEmpty);
    });

    for (final character in ['’', '‘', '“', '”', '–', '—', '…', 'é', '£']) {
      test('flags a garbled $character', () {
        // UTF-8 bytes decoded one at a time, as a wrong encoding would.
        final garbled = latin1.decode(utf8.encode(character));
        expect(findEncodingErrors('God${garbled}s'), isNotEmpty);
      });
    }

    test('flags the Windows-1252 forms seen in real files', () {
      for (final text in ['Canâ€™t', 'â€œWord', '1957 â€“ 58', 'cafÃ©']) {
        expect(findEncodingErrors(text), isNotEmpty, reason: text);
      }
    });

    test('flags control, replacement and lost characters', () {
      for (final text in ['God\u0092s', 'God\uFFFDs', 'God?s']) {
        expect(findEncodingErrors(text), isNotEmpty, reason: text);
      }
    });
  });

  // The book files are gitignored, so these only run where they exist.
  for (final volume in Volume.values) {
    test('${volume.displayTitle}: text has no encoding errors', () {
      final files =
          Directory(volume.assetBasePath)
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.txt'))
              .toList();
      expect(files.length, greaterThanOrEqualTo(365));

      final errors = <String>[];
      for (final file in files) {
        try {
          final text = _decode(file.readAsBytesSync());
          errors.addAll(
            findEncodingErrors(text).map((error) => '${file.path} $error'),
          );
        } on FormatException catch (e) {
          errors.add('${file.path} is not valid UTF-8: ${e.message}');
        }
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
    }, tags: 'local');
  }
}
