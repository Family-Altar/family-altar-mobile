import 'dart:convert';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/highlights/highlights_list_screen.dart';
import 'package:family_altar/screens/highlights/widgets/color_filter_dot.dart';
import 'package:family_altar/screens/highlights/widgets/highlight_tile.dart';
import 'package:family_altar/screens/highlights/widgets/month_day_range_picker.dart';
import 'package:family_altar/screens/reader/cubit/highlight_cubit.dart';
import 'package:family_altar/screens/reader/domain/text_highlight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

Map<String, dynamic> _h(String id, String color, String snippet, {String? n}) =>
    TextHighlight(
      id: id,
      start: 0,
      end: snippet.length,
      colorId: color,
      snippet: snippet,
      note: n,
    ).toJson();

final Map<String, String> _seed = {
  'highlights': json.encode({
    '01-10': {
      'quote': [_h('a', 'yellow', 'faith comes by hearing', n: 'Romans')],
    },
    '06-15': {
      'title': [_h('b', 'green', 'grace upon grace')],
    },
    '11-30': {
      'scripture': [_h('c', 'blue', 'love never fails')],
    },
  }),
};

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(_seed);
    installFakeAssets();
  });

  Future<GoRouter> pumpList(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1000, 2000)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bloc = await loadedReadingBloc(tester);
    final router = await pumpApp(
      tester,
      readingBloc: bloc,
      routes: {'/highlights': (_) => const HighlightsListScreen()},
    );
    router.push('/highlights').ignore();
    await settle(tester);
    return router;
  }

  testWidgets('lists highlights newest day first with notes', (tester) async {
    await pumpList(tester);
    expect(find.text('Volume I Highlights'), findsOneWidget);
    expect(find.byType(HighlightTile), findsNWidgets(3));
    final first = tester.widget<HighlightTile>(
      find.byType(HighlightTile).first,
    );
    expect(first.entry.highlight.id, 'c');
    expect(find.text('Romans'), findsOneWidget);
    expect(find.text('30 November'), findsOneWidget);
    expect(find.text('Scripture'), findsOneWidget);
  });

  testWidgets('empty state when there are no highlights', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpList(tester);
    expect(find.text('No highlights yet'), findsOneWidget);
    expect(find.byTooltip('Clear all highlights'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    expect(find.textContaining('stub:/ '), findsOneWidget);
  });

  testWidgets('search filters by snippet and note', (tester) async {
    await pumpList(tester);
    await tester.enterText(find.byType(TextField), 'ROMANS');
    await settle(tester);
    expect(find.byType(HighlightTile), findsOneWidget);
    expect(find.byTooltip('Clear filters'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'grace');
    await settle(tester);
    expect(find.text('“grace upon grace”'), findsOneWidget);

    // The field's own clear button.
    await tester.tap(find.byIcon(Icons.clear));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));

    await tester.enterText(find.byType(TextField), 'nothing matches');
    await settle(tester);
    expect(find.text('No highlights match your filters'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));
  });

  testWidgets('color dots toggle a color filter', (tester) async {
    await pumpList(tester);
    final green = find.byWidgetPredicate(
      (w) => w is ColorFilterDot && w.colorId == 'green',
    );
    await tester.tap(green);
    await settle(tester);
    expect(find.byType(HighlightTile), findsOneWidget);
    expect(tester.widget<ColorFilterDot>(green).isSelected, isTrue);

    await tester.tap(green);
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));

    // Selecting a dark swatch shows a contrasting check.
    final blue = find.byWidgetPredicate(
      (w) => w is ColorFilterDot && w.colorId == 'blue',
    );
    await tester.tap(blue);
    await settle(tester);
    await tester.tap(find.byTooltip('Clear filters'));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));
  });

  testWidgets('date range picker narrows by month and day', (tester) async {
    await pumpList(tester);
    await tester.tap(find.text('Date range'));
    await settle(tester);
    expect(find.byType(MonthDayRangePicker), findsOneWidget);

    // Cancel leaves the filter off.
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));

    await tester.tap(find.text('Date range'));
    await settle(tester);
    // From: January -> May. To stays December 31.
    await tester.tap(find.text('January'));
    await settle(tester);
    await tester.tap(find.text('May').last);
    await settle(tester);
    // From day 1 -> 5.
    await tester.tap(find.text('1').first);
    await settle(tester);
    await tester.tap(find.text('5').last);
    await settle(tester);
    // To: December -> June. Regression: day 31 is clamped to 30 rather
    // than rolling over into 1 July.
    await tester.tap(find.text('December'));
    await settle(tester);
    await tester.tap(find.text('June').last);
    await settle(tester);
    await tester.tap(find.text('Apply'));
    await settle(tester);

    expect(find.text('5 May – 30 June'), findsOneWidget);
    expect(find.byType(HighlightTile), findsOneWidget);

    // The chip's close icon clears the range.
    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));
  });

  testWidgets('a reversed range is swapped', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed: () async {
                  final range = await showModalBottomSheet<DateTimeRange>(
                    context: context,
                    builder:
                        (_) => MonthDayRangePicker(
                          initialRange: DateTimeRange(
                            start: DateTime(2024, 3, 3),
                            end: DateTime(2024, 4, 4),
                          ),
                        ),
                  );
                  expect(range!.start.month, 2);
                  expect(range.end.month, 3);
                },
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('April'));
    await settle(tester);
    await tester.tap(find.text('February').last);
    await settle(tester);
    await tester.tap(find.text('Apply'));
    await settle(tester);
  });

  testWidgets('tile menu changes color, edits note and removes', (
    tester,
  ) async {
    await pumpList(tester);

    Future<void> openTileMenu(String id) async {
      final tile = find.byWidgetPredicate(
        (w) => w is HighlightTile && w.entry.highlight.id == id,
      );
      await tester.tap(
        find.descendant(of: tile, matching: find.byTooltip('Edit highlight')),
      );
      await settle(tester);
    }

    await openTileMenu('a');
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) => w is InkWell && w.customBorder is CircleBorder,
          )
          .last,
    );
    await settle(tester);
    var stored = await loadAllHighlights(Volume.one);
    expect(
      stored.firstWhere((e) => e.highlight.id == 'a').highlight.colorId,
      isNot('yellow'),
    );

    await openTileMenu('a');
    await tester.tap(find.byTooltip('Add note'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'updated');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('updated'), findsOneWidget);
    stored = await loadAllHighlights(Volume.one);
    expect(
      stored.firstWhere((e) => e.highlight.id == 'a').highlight.note,
      'updated',
    );

    // Cancelling the note sheet keeps the note.
    await openTileMenu('a');
    await tester.tap(find.byTooltip('Add note'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('updated'), findsOneWidget);

    // Saving an empty note clears it.
    await openTileMenu('a');
    await tester.tap(find.byTooltip('Add note'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('updated'), findsNothing);

    await openTileMenu('b');
    await tester.tap(find.byTooltip('Remove highlight'));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(2));
    expect(await loadAllHighlights(Volume.one), hasLength(2));
  });

  testWidgets('tapping a tile opens the reader at that highlight', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.text('“love never fails”'));
    await settle(tester);
    expect(find.textContaining('stub:/reader'), findsOneWidget);
    expect(find.textContaining('ReaderRouteArgs'), findsOneWidget);
  });

  testWidgets('clear all asks for confirmation', (tester) async {
    await pumpList(tester);
    await tester.tap(find.byTooltip('Clear all highlights'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.byType(HighlightTile), findsNWidgets(3));

    await tester.tap(find.byTooltip('Clear all highlights'));
    await settle(tester);
    await tester.tap(find.text('Delete all'));
    await settle(tester);
    expect(find.text('No highlights yet'), findsOneWidget);
    expect(find.text('All highlights cleared'), findsOneWidget);
    expect(await loadAllHighlights(Volume.one), isEmpty);
  });
}
