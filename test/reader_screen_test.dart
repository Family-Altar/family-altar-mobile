import 'dart:convert';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/screens/reader/cubit/highlight_cubit.dart';
import 'package:family_altar/screens/reader/domain/reader_route_args.dart';
import 'package:family_altar/screens/reader/domain/text_highlight.dart';
import 'package:family_altar/screens/reader/reader_screen.dart';
import 'package:family_altar/screens/reader/widgets/highlightable_text.dart';
import 'package:family_altar/theme/bloc/theme_bloc.dart';
import 'package:family_altar/theme/bloc/theme_event.dart';
import 'package:family_altar/widgets/reading_settings_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

final _day = DateTime(2024, 5, 20);

Widget _readerRoute(GoRouterState state) {
  final extra = state.extra;
  if (extra is ReaderRouteArgs) {
    return ReaderScreenProvider(
      date: extra.date,
      scrollTarget: extra.scrollTarget,
    );
  }
  return ReaderScreenProvider(date: extra! as DateTime);
}

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeAssets();
    installPluginMocks();
  });

  Future<(ReadingBloc, ThemeBloc, GoRouter)> pumpReader(
    WidgetTester tester, {
    Object? extra,
    Volume volume = Volume.one,
  }) async {
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final bloc = await loadedReadingBloc(tester, volume: volume);
    final theme = ThemeBloc();
    addTearDown(theme.close);
    final router = await pumpApp(
      tester,
      readingBloc: bloc,
      themeBloc: theme,
      routes: {'/reader': _readerRoute},
    );
    router.push('/reader', extra: extra ?? _day).ignore();
    await settle(tester);
    return (bloc, theme, router);
  }

  ReadingLoaded loaded(ReadingBloc bloc) => bloc.state as ReadingLoaded;

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_horiz));
    await settle(tester);
  }

  testWidgets('renders every field of the reading', (tester) async {
    await pumpReader(tester);
    expect(find.text('May 20'), findsOneWidget);
    final texts =
        tester
            .widgetList<HighlightableText>(find.byType(HighlightableText))
            .toList();
    expect(texts.map((t) => t.field), [
      HighlightField.scripture,
      HighlightField.title,
      HighlightField.dailyReading,
    ]);
    expect(texts.last.prefixText, 'Daily Reading: ');
    expect(find.textContaining('for May 20', findRichText: true), findsWidgets);
  });

  testWidgets('Volume II labels the parallel scripture', (tester) async {
    await pumpReader(tester, volume: Volume.two);
    final last =
        tester
            .widgetList<HighlightableText>(find.byType(HighlightableText))
            .last;
    expect(last.prefixText, 'Parallel Scripture: ');
  });

  testWidgets('arrows and swipes move between days', (tester) async {
    final (bloc, _, _) = await pumpReader(tester);
    // Below the (short) content, so selectable text doesn't claim the drag.
    Offset blankArea() =>
        tester.getRect(find.byType(SingleChildScrollView)).bottomCenter -
        const Offset(0, 20);

    await tester.tap(find.byIcon(Icons.arrow_circle_right_outlined));
    await settle(tester);
    expect(loaded(bloc).currentDate, DateTime(2024, 5, 21));
    expect(find.text('May 21'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_circle_left_outlined));
    await settle(tester);
    expect(loaded(bloc).currentDate, _day);

    await tester.flingFrom(blankArea(), const Offset(-300, 0), 1500);
    await settle(tester);
    expect(loaded(bloc).currentDate, DateTime(2024, 5, 21));

    await tester.flingFrom(blankArea(), const Offset(300, 0), 1500);
    await settle(tester);
    expect(loaded(bloc).currentDate, _day);

    // A mostly vertical drag is not a day swipe.
    await tester.dragFrom(blankArea(), const Offset(10, -200));
    await settle(tester);
    expect(loaded(bloc).currentDate, _day);
  });

  testWidgets('short readings offer a Mark as Read button', (tester) async {
    final (bloc, _, _) = await pumpReader(tester);
    expect(find.text('Mark as Read'), findsOneWidget);
    await tester.tap(find.text('Mark as Read'));
    await settle(tester);
    expect(loaded(bloc).isCurrentDayRead(), isTrue);
    expect(find.text('Mark as Read'), findsNothing);
  });

  testWidgets('long readings are marked read by scrolling to the end', (
    tester,
  ) async {
    final (bloc, theme, _) = await pumpReader(tester);
    theme.add(const ThemeReadingFontSizeChanged(28));
    // Shrink the viewport so the content must scroll.
    tester.view.physicalSize = const Size(1200, 360);
    await settle(tester);
    expect(find.text('Mark as Read'), findsNothing);

    // Regression: a real drag can stop a float rounding error short of
    // maxScrollExtent, which an exact `==` check used to miss.
    expect(loaded(bloc).isCurrentDayRead(), isFalse);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -3000),
    );
    await settle(tester);
    expect(loaded(bloc).isCurrentDayRead(), isTrue);
  });

  testWidgets('app bar home and back buttons navigate', (tester) async {
    await pumpReader(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await settle(tester);
    expect(find.textContaining('stub:/ '), findsOneWidget);

    await pumpReader(tester);
    await tester.tap(find.byIcon(Icons.home));
    await settle(tester);
    expect(find.textContaining('stub:/ '), findsOneWidget);
  });

  group('menu', () {
    testWidgets('lists volumes with the current one checked', (tester) async {
      await pumpReader(tester);
      await openMenu(tester);
      expect(find.text('Volume I'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PopupMenuItem<Object>),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(find.text('Volume I Highlights'), findsOneWidget);

      // Choosing the current volume is a no-op.
      await tester.tap(find.text('Volume I'));
      await settle(tester);
      expect(find.text('May 20'), findsOneWidget);
    });

    testWidgets('switching volume reloads the same day', (tester) async {
      final (bloc, _, _) = await pumpReader(tester);
      await openMenu(tester);
      await tester.tap(find.text('Volume III'));
      await settle(tester);
      expect(loaded(bloc).currentVolume, Volume.three);
      expect(loaded(bloc).currentDate, _day);
      // Volume III has no daily reading section.
      expect(find.byType(HighlightableText), findsNWidgets(2));
    });

    testWidgets('share sends the formatted reading', (tester) async {
      await pumpReader(tester);
      await openMenu(tester);
      await tester.tap(find.text('Share Reading'));
      await settle(tester);
      final share = pluginCalls.singleWhere(
        (c) => c.method.startsWith('share'),
      );
      expect(jsonEncode(share.arguments), contains('Quote for May 20'));
    });

    testWidgets('highlights opens the list and reloads on return', (
      tester,
    ) async {
      await pumpReader(tester);
      await openMenu(tester);
      await tester.tap(find.text('Volume I Highlights'));
      await settle(tester);
      expect(find.textContaining('stub:/highlights'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('May 20'), findsOneWidget);
    });

    testWidgets('font and settings sheet changes size and theme', (
      tester,
    ) async {
      final (_, theme, _) = await pumpReader(tester);
      await openMenu(tester);
      await tester.tap(find.text('Font and Settings'));
      await settle(tester);
      expect(find.byType(ReadingSettingsBottomSheet), findsOneWidget);

      final bigA = find.text('A').last;
      await tester.tap(bigA);
      await settle(tester);
      expect(theme.state.readingFontSize, 17);
      await tester.tap(find.text('A').first);
      await settle(tester);
      expect(theme.state.readingFontSize, 16);

      await tester.tap(find.text('Dark'));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.dark);
      await tester.tap(find.byType(Radio<ThemeMode>).first);
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.light);
    });
  });

  group('highlights', () {
    testWidgets('selecting text and picking a color adds a highlight, '
        'then a note', (tester) async {
      await pumpReader(tester);
      final title = find.byType(HighlightableText).at(1);
      await tester.longPress(title);
      await settle(tester);

      // The custom toolbar replaces copy/paste with color swatches.
      final cubit = BlocProvider.of<HighlightCubit>(tester.element(title));
      final swatches = find.byWidgetPredicate(
        (w) => w is InkWell && w.customBorder is CircleBorder,
      );
      expect(swatches, findsWidgets);
      await tester.tap(swatches.first);
      await settle(tester, frames: 4);

      final added = cubit.state.forField(HighlightField.title).single;
      expect(added.colorId, 'yellow');
      expect(added.snippet, isNotEmpty);

      expect(find.text('Add note'), findsOneWidget);
      await tester.tap(find.text('Add note'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), '  my note  ');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(cubit.state.forField(HighlightField.title).single.note, 'my note');
    });

    testWidgets('add-note bubble disappears on its own', (tester) async {
      await pumpReader(tester);
      final scripture = find.byType(HighlightableText).first;
      await tester.longPress(scripture);
      await settle(tester);
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is InkWell && w.customBorder is CircleBorder,
            )
            .last,
      );
      await settle(tester, frames: 2);
      expect(find.text('Add note'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Add note'), findsNothing);
    });

    testWidgets('tapping a highlight opens its edit menu', (tester) async {
      SharedPreferences.setMockInitialValues({
        'highlights': json.encode({
          '05-20': {
            'quote': [
              const TextHighlight(
                id: 'q1',
                start: 0,
                end: 9,
                colorId: 'green',
                snippet: 'Quote for',
                note: 'old',
              ).toJson(),
            ],
          },
        }),
      });
      await pumpReader(tester);
      final cubit = BlocProvider.of<HighlightCubit>(
        tester.element(find.byType(HighlightableText).first),
      );
      expect(cubit.state.forField(HighlightField.quote), hasLength(1));

      Future<void> openHighlightMenu() async {
        final ctx = tester.element(find.byType(HighlightableText).first);
        showHighlightMenu(
          ctx,
          HighlightField.quote,
          const Offset(100, 200),
          cubit.state.forField(HighlightField.quote).single,
        ).ignore();
        await settle(tester);
      }

      // Change color.
      await openHighlightMenu();
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is InkWell && w.customBorder is CircleBorder,
            )
            .at(2),
      );
      await settle(tester);
      expect(cubit.state.forField(HighlightField.quote).single.colorId, 'blue');

      // Edit note: clearing it removes the note.
      await openHighlightMenu();
      await tester.tap(find.byTooltip('Add note'));
      await settle(tester);
      expect(find.text('old'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(cubit.state.forField(HighlightField.quote).single.note, isNull);

      // Cancelling the note sheet changes nothing.
      await openHighlightMenu();
      await tester.tap(find.byTooltip('Add note'));
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(cubit.state.forField(HighlightField.quote), hasLength(1));

      // Remove.
      await openHighlightMenu();
      await tester.tap(find.byTooltip('Remove highlight'));
      await settle(tester);
      expect(cubit.state.forField(HighlightField.quote), isEmpty);
    });

    testWidgets('opening from a highlight scrolls to it', (tester) async {
      const target = TextHighlight(
        id: 't1',
        start: 0,
        end: 5,
        colorId: 'pink',
        snippet: 'Daily',
      );
      SharedPreferences.setMockInitialValues({
        'highlights': json.encode({
          '05-20': {
            'dailyReading': [target.toJson()],
          },
        }),
      });
      await pumpReader(
        tester,
        extra: ReaderRouteArgs(
          date: _day,
          scrollTarget: const HighlightScrollTarget(
            field: HighlightField.dailyReading,
            highlight: target,
          ),
        ),
      );
      expect(find.text(DateFormat('MMMM d').format(_day)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
