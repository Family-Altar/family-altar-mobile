import 'dart:math' as math;

import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:flutter/painting.dart';

/// Ranks [SearchDocument]s against a free-text query.
///
/// Every query word must match somewhere in a reading. Each word's match is
/// classified (exact word → start/part of a word → spelling variant or
/// variant word start, e.g. "mercy" → "mercies") and a
/// result's [MatchKind] is its weakest word's match, so all exact results
/// sort above all fuzzier ones. Within a kind, results are ordered by score
/// (matches in title/scripture count for more than in the quote).
class FuzzyMatcher {
  const FuzzyMatcher();

  /// Words shorter than this are never matched fuzzily or as a substring —
  /// otherwise "the" or "in" would match nearly every reading.
  static const int minPartialLength = 3;
  static const int minFuzzyLength = 4;

  static List<String> queryTokens(String query) => [
    for (final word in SearchDocument.tokenize(query)) word.normalized,
  ];

  List<SearchResult> search(String query, Iterable<SearchDocument> documents) {
    final tokens = queryTokens(query);
    if (tokens.isEmpty) return const [];

    // Many words repeat across readings; classify each distinct word once.
    final cache = {for (final token in tokens) token: <String, _WordKind?>{}};
    final results = <SearchResult>[];
    for (final document in documents) {
      final result = _match(document, tokens, cache);
      if (result != null) results.add(result);
    }

    results.sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byVolume = a.volume.index.compareTo(b.volume.index);
      if (byVolume != 0) return byVolume;
      final byMonth = a.month.compareTo(b.month);
      if (byMonth != 0) return byMonth;
      return a.day.compareTo(b.day);
    });
    return results;
  }

  SearchResult? _match(
    SearchDocument document,
    List<String> tokens,
    Map<String, Map<String, _WordKind?>> cache,
  ) {
    var matches = <SearchField, List<TextRange>>{};
    var worstKind = _WordKind.exact;
    var score = 0;
    // The snippet is anchored on the longest query word: it is the most
    // distinctive, whereas a short word like "and" occurs everywhere.
    final anchorToken = tokens.reduce((a, b) => b.length > a.length ? b : a);
    var anchors = <SearchField, int>{};

    for (final token in tokens) {
      _WordKind? bestKind;
      var tokenScore = 0;
      final hits = <(SearchField, IndexedWord, _WordKind)>[];
      final tokenCache = cache[token]!;

      for (final field in SearchField.values) {
        for (final word in document.words[field]!) {
          final kind = tokenCache.putIfAbsent(
            word.normalized,
            () => _classify(token, word.normalized),
          );
          if (kind == null) continue;
          hits.add((field, word, kind));
          if (bestKind == null || kind.index < bestKind.index) {
            bestKind = kind;
          }
        }
      }
      if (bestKind == null) return null;

      for (final (field, word, kind) in hits) {
        if (kind != bestKind) continue;
        if (token == anchorToken) anchors.putIfAbsent(field, () => word.start);
        (matches[field] ??= []).add(
          TextRange(start: word.start, end: word.end),
        );
        tokenScore += field.weight;
      }
      // Cap repeated hits so one common word can't swamp the ranking.
      final kindBonus = _WordKind.values.length - bestKind.index;
      score += math.min(tokenScore, 10) * kindBonus;
      if (bestKind.index > worstKind.index) worstKind = bestKind;
    }

    final phraseRanges =
        worstKind == _WordKind.exact && tokens.length > 1
            ? _phraseRanges(document, tokens)
            : const <SearchField, List<TextRange>>{};
    final kind = switch (worstKind) {
      _WordKind.exact when phraseRanges.isNotEmpty => MatchKind.phrase,
      _WordKind.exact => MatchKind.exact,
      _WordKind.prefix || _WordKind.substring => MatchKind.partial,
      _WordKind.fuzzy => MatchKind.fuzzy,
    };

    if (kind == MatchKind.phrase) {
      // Highlight only the phrase itself, not every stray "and" or "the".
      matches = phraseRanges;
      anchors = {
        for (final MapEntry(:key, :value) in phraseRanges.entries)
          key: value.first.start,
      };
    } else {
      for (final ranges in matches.values) {
        ranges.sort((a, b) => a.start.compareTo(b.start));
      }
    }

    return SearchResult(
      volume: document.volume,
      month: document.month,
      day: document.day,
      reading: document.reading,
      kind: kind,
      score: score,
      matches: matches,
      anchors: anchors,
    );
  }

  /// Every word-for-word occurrence of [tokens], as one range per
  /// occurrence spanning first word to last.
  Map<SearchField, List<TextRange>> _phraseRanges(
    SearchDocument document,
    List<String> tokens,
  ) {
    final ranges = <SearchField, List<TextRange>>{};
    for (final MapEntry(key: field, value: words) in document.words.entries) {
      for (var i = 0; i + tokens.length <= words.length; i++) {
        var all = true;
        for (var j = 0; j < tokens.length; j++) {
          if (words[i + j].normalized != tokens[j]) {
            all = false;
            break;
          }
        }
        if (all) {
          (ranges[field] ??= []).add(
            TextRange(
              start: words[i].start,
              end: words[i + tokens.length - 1].end,
            ),
          );
        }
      }
    }
    return ranges;
  }

  static _WordKind? _classify(String token, String word) {
    if (word == token) return _WordKind.exact;
    if (token.length >= minPartialLength) {
      if (word.startsWith(token)) return _WordKind.prefix;
      if (word.contains(token)) return _WordKind.substring;
    }
    if (token.length >= minFuzzyLength) {
      final maxEdits = token.length >= 8 ? 2 : 1;
      if (editDistance(token, word, maxEdits) <= maxEdits) {
        return _WordKind.fuzzy;
      }
      // Near-miss on the start of a longer word, so "mercy" still finds
      // "mercies" and "merciful".
      if (word.length > token.length &&
          editDistance(token, word.substring(0, token.length), maxEdits) <=
              maxEdits) {
        return _WordKind.fuzzy;
      }
    }
    return null;
  }

  /// Optimal-string-alignment distance (Levenshtein plus adjacent
  /// transpositions), returning `max + 1` as soon as it must exceed [max].
  static int editDistance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var prevPrev = List<int>.filled(b.length + 1, 0);
    var prev = List<int>.generate(b.length + 1, (j) => j);
    var current = List<int>.filled(b.length + 1, 0);

    for (var i = 1; i <= a.length; i++) {
      current[0] = i;
      var rowMin = current[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var value = math.min(
          math.min(prev[j] + 1, current[j - 1] + 1),
          prev[j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          value = math.min(value, prevPrev[j - 2] + 1);
        }
        current[j] = value;
        rowMin = math.min(rowMin, value);
      }
      if (rowMin > max) return max + 1;
      final recycled = prevPrev;
      prevPrev = prev;
      prev = current;
      current = recycled;
    }
    return prev[b.length];
  }
}

enum _WordKind { exact, prefix, substring, fuzzy }
