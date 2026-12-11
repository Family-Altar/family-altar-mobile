import 'dart:convert';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/book_selection/book_selection_screen.dart';
import 'package:family_altar/screens/foreword_preface/foreword_preface_screen.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeAssets();
    installPluginMocks();
  });

  void useTallSurface(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(1000, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  group('BookSelectionScreen', () {
    Future<ReadingBloc> pumpBooks(WidgetTester tester) async {
      useTallSurface(tester);
      final bloc = await loadedReadingBloc(tester);
      final router = await pumpApp(
        tester,
        readingBloc: bloc,
        routes: {
          '/book-selection':
              (_) => const BookSelectionScreen(title: 'Book Selection'),
        },
      );
      router.push('/book-selection').ignore();
      await settle(tester);
      return bloc;
    }

    Future<void> openBook(WidgetTester tester, int index) async {
      final book = find.byType(BookItem).at(index);
      await tester.scrollUntilVisible(book, 200);
      await tester.tap(book);
      await settle(tester);
    }

    testWidgets('lists the three volumes', (tester) async {
      await pumpBooks(tester);
      expect(find.text('Book Selection'), findsOneWidget);
      expect(find.byType(BookItem), findsWidgets);
    });

    testWidgets('opening Volume I offers foreword, preface, reading', (
      tester,
    ) async {
      await pumpBooks(tester);
      await openBook(tester, 0);
      expect(find.text('Choose a section to begin reading:'), findsWidgets);
      expect(find.text('Foreword'), findsOneWidget);

      await tester.tap(find.text('Foreword'));
      await settle(tester);
      expect(
        find.textContaining(
          'stub:/foreword-preface extra:(Section.foreword, Volume.one)',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the close button and a second tap close the book', (
      tester,
    ) async {
      await pumpBooks(tester);
      await openBook(tester, 0);
      await tester.tap(find.byIcon(Icons.close).first);
      await settle(tester);
      // Closed again: re-open with a tap on the cover, then tap to close.
      await openBook(tester, 0);
      expect(find.text('Foreword'), findsOneWidget);
    });

    testWidgets("daily reading opens a volume's last accessed day", (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'last_accessed_day_v2': DateTime(2024, 2, 3).toIso8601String(),
      });
      final bloc = await pumpBooks(tester);
      await openBook(tester, 1);
      await tester.tap(find.text('Daily Reading').hitTestable());
      await settle(tester);
      expect(bloc.currentVolume, Volume.two);
      expect(
        find.textContaining('stub:/reader extra:${DateTime(2024, 2, 3)}'),
        findsOneWidget,
      );
    });

    testWidgets('Volume III preface switches volume', (tester) async {
      final bloc = await pumpBooks(tester);
      await openBook(tester, 2);
      await tester.tap(find.text('Preface').hitTestable());
      await settle(tester);
      expect(bloc.currentVolume, Volume.three);
      expect(
        find.textContaining('(Section.preface, Volume.three)'),
        findsOneWidget,
      );
    });

    testWidgets('back button pops', (tester) async {
      await pumpBooks(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.textContaining('stub:/ '), findsOneWidget);
    });

    testWidgets('unavailable books show a banner and ignore taps', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BookItem(
              data: BookItemData(
                imagePath: 'assets/images/FamilyAltarVolumeICover.jpg',
                title: 'Soon',
                isAvailable: false,
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('COMING SOON'), findsOneWidget);
      await tester.tap(find.byType(BookItem), warnIfMissed: false);
      await settle(tester);
      expect(find.text('Choose a section to begin reading:'), findsOneWidget);
      final opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity).first,
      );
      expect(opacity.opacity, 0, reason: 'stayed closed');
    });
  });

  group('ForewordPrefaceScreen', () {
    Future<ReadingBloc> pumpPages(
      WidgetTester tester, {
      Section section = Section.foreword,
      Volume volume = Volume.one,
    }) async {
      useTallSurface(tester);
      final bloc = await loadedReadingBloc(tester, volume: volume);
      final router = await pumpApp(
        tester,
        readingBloc: bloc,
        routes: {
          '/foreword-preface': (state) {
            final (s, v) = state.extra! as (Section, Volume);
            return ForewordPrefaceScreenProvider(section: s, volume: v);
          },
        },
      );
      router.push('/foreword-preface', extra: (section, volume)).ignore();
      await settle(tester);
      return bloc;
    }

    testWidgets('shows the page with hard wraps joined', (tester) async {
      await pumpPages(tester);
      expect(find.text('Foreword'), findsOneWidget);
      expect(
        find.text('Foreword first line wrapped line.\n\nSecond para.'),
        findsOneWidget,
      );
    });

    testWidgets('arrows step through sections; the reading opens the '
        'reader and returning steps back', (tester) async {
      // Loading the reader bloc records today as the last accessed day.
      await pumpPages(tester);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      await tester.tap(find.byIcon(Icons.arrow_circle_right_outlined));
      await settle(tester);
      expect(find.text('Preface'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_circle_left_outlined));
      await settle(tester);
      expect(find.text('Foreword'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_circle_right_outlined));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.arrow_circle_right_outlined));
      await settle(tester);
      expect(find.textContaining('stub:/reader extra:$today'), findsOneWidget);

      await tester.pageBack();
      await settle(tester);
      expect(find.text('Preface'), findsOneWidget);
    });

    testWidgets('horizontal swipes change section', (tester) async {
      await pumpPages(tester);
      final body = find.byType(SingleChildScrollView);
      await tester.fling(body, const Offset(-400, 0), 1500);
      await settle(tester);
      expect(find.text('Preface'), findsOneWidget);
      await tester.fling(body, const Offset(400, 0), 1500);
      await settle(tester);
      expect(find.text('Foreword'), findsOneWidget);
      // No previous section: nothing happens.
      await tester.fling(body, const Offset(400, 0), 1500);
      await settle(tester);
      expect(find.text('Foreword'), findsOneWidget);
    });

    testWidgets('switching to a volume without a foreword shows its '
        'preface', (tester) async {
      final bloc = await pumpPages(tester);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await settle(tester);
      await tester.tap(find.text('Volume II'));
      await settle(tester);
      expect(find.text('Preface'), findsOneWidget);
      expect(bloc.currentVolume, Volume.two);

      // Back to Volume I from the preface stays on the preface.
      await tester.tap(find.byIcon(Icons.more_horiz));
      await settle(tester);
      await tester.tap(find.text('Volume I'));
      await settle(tester);
      expect(find.text('Preface'), findsOneWidget);
    });

    testWidgets('share, highlights, home and back', (tester) async {
      await pumpPages(tester, section: Section.preface, volume: Volume.three);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await settle(tester);
      await tester.tap(find.text('Share Preface'));
      await settle(tester);
      final share = pluginCalls.singleWhere(
        (c) => c.method.startsWith('share'),
      );
      expect(jsonEncode(share.arguments), contains('Volume III'));

      await tester.tap(find.byIcon(Icons.more_horiz));
      await settle(tester);
      await tester.tap(find.text('Volume III Highlights'));
      await settle(tester);
      expect(find.textContaining('stub:/highlights'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);

      await tester.tap(find.byIcon(Icons.home));
      await settle(tester);
      expect(find.textContaining('stub:/ '), findsOneWidget);
    });

    testWidgets('back button pops', (tester) async {
      await pumpPages(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.textContaining('stub:/ '), findsOneWidget);
    });
  });
}
