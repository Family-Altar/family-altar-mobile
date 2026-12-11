import 'package:family_altar/screens/highlights/widgets/field_chip.dart';
import 'package:family_altar/screens/search/domain/search_document.dart';
import 'package:family_altar/screens/search/domain/search_result.dart';
import 'package:family_altar/theme/app_colors.dart';
import 'package:family_altar/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class SearchResultTile extends StatelessWidget {
  const SearchResultTile({
    required this.result,
    required this.onTap,
    super.key,
  });

  final SearchResult result;
  final VoidCallback onTap;

  /// Characters of context shown before the first match in the quote.
  static const int _snippetLead = 40;

  @override
  Widget build(BuildContext context) {
    final reading = result.reading;
    final date = DateFormat('MMMM d').format(result.readerDate());
    final secondary = context.calendarDayTextSecondary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.calendarCellBorder.withValues(alpha: 0.3),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            date,
                            style: AppFonts.bold(context, size: FontSize.small),
                          ),
                          const SizedBox(width: 8),
                          FieldChip(label: result.volume.displayTitle),
                        ],
                      ),
                      if (reading.title.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _highlighted(
                          context,
                          SearchField.title,
                          style: AppFonts.bold(context),
                          maxLines: 2,
                        ),
                      ],
                      if (reading.scripture.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        _highlighted(
                          context,
                          SearchField.scripture,
                          style: AppFonts.italics(
                            context,
                            size: FontSize.small,
                          ).copyWith(color: secondary),
                          // The scripture field holds the full verse text, so
                          // give a match in it room to show.
                          maxLines:
                              result.matches.containsKey(SearchField.scripture)
                                  ? 2
                                  : 1,
                        ),
                      ],
                      if (reading.dailyReading.isNotEmpty &&
                          result.matches.containsKey(
                            SearchField.dailyReading,
                          )) ...[
                        const SizedBox(height: 2),
                        _highlighted(
                          context,
                          SearchField.dailyReading,
                          style: AppFonts.normal(
                            context,
                            size: FontSize.small,
                          ).copyWith(color: secondary),
                          maxLines: 1,
                        ),
                      ],
                      if (reading.quote.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _highlighted(
                          context,
                          SearchField.quote,
                          style: AppFonts.normal(context),
                          maxLines: 3,
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: secondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [field]'s text with its matched words in bold accent. A field whose
  /// match falls past the first few words is trimmed to start a little
  /// before it, so the match is always visible in the preview.
  Widget _highlighted(
    BuildContext context,
    SearchField field, {
    required TextStyle style,
    required int maxLines,
  }) {
    var text = field.fieldText(result.reading).replaceAll('\n', ' ');
    var ranges = result.matches[field] ?? const <TextRange>[];

    final anchor =
        result.anchors[field] ?? (ranges.isEmpty ? null : ranges.first.start);
    final lead = maxLines == 1 ? _snippetLead ~/ 2 : _snippetLead;
    if (anchor != null && anchor > lead) {
      // Back up to a word boundary so the snippet doesn't start mid-word.
      var offset = anchor - lead;
      final space = text.indexOf(' ', offset);
      if (space != -1 && space < anchor) offset = space + 1;
      text = '…${text.substring(offset)}';
      ranges = [
        for (final r in ranges)
          if (r.start >= offset)
            TextRange(start: r.start - offset + 1, end: r.end - offset + 1),
      ];
    }

    final matchStyle = style.copyWith(
      fontWeight: FontWeight.bold,
      color: context.accent,
    );
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.start < cursor) continue;
      if (range.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, range.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: matchStyle,
        ),
      );
      cursor = range.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
