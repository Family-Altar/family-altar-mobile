import 'package:family_altar/models/reading_entry.dart';
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/screens/home/home_screen.dart';
import 'package:family_altar/screens/missed_days/missed_days_screen.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/widgets/banner_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void _usePhonePortrait(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1200, 2000)
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeAssets();
  });

  Future<ReadingBloc> pumpHome(WidgetTester tester) async {
    final bloc = await loadedReadingBloc(tester);
    await pumpApp(
      tester,
      readingBloc: bloc,
      routes: {'/': (_) => const HomeScreen(title: 'The Family Altar')},
    );
    await tester.pump(const Duration(milliseconds: 100));
    return bloc;
  }

  group('HomeScreen', () {
    testWidgets('shows title, volume, banner and calendar stats', (
      tester,
    ) async {
      _usePhonePortrait(tester);
      await pumpHome(tester);

      expect(find.text('The Family Altar'), findsOneWidget);
      expect(find.text('Volume I'), findsOneWidget);
      expect(find.byType(FamilyAltarBanner), findsOneWidget);
      expect(find.textContaining('Read'), findsWidgets);
      expect(find.textContaining('Missed'), findsOneWidget);
      expect(find.text(DateFormat('MMMM').format(_today())), findsOneWidget);
    });

    testWidgets('drawer links push their routes', (tester) async {
      _usePhonePortrait(tester);
      await pumpHome(tester);

      for (final (label, path) in [
        ('Select Volume', '/book-selection'),
        ('Search', '/search'),
        ('Settings', '/settings'),
      ]) {
        await tester.tap(find.byIcon(Icons.menu));
        await settle(tester);
        await tester.tap(find.text(label));
        await settle(tester);
        expect(find.textContaining('stub:$path'), findsOneWidget);
        await tester.pageBack();
        await settle(tester);
      }
    });

    testWidgets('landscape layout puts the banner in a fixed band', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(2400, 1200)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pumpHome(tester);
      expect(find.byType(FamilyAltarBanner), findsOneWidget);
    });

    testWidgets('tracks the current volume from the bloc', (tester) async {
      _usePhonePortrait(tester);
      final bloc = await pumpHome(tester);
      bloc.add(const SwitchVolumeEvent(Volume.two));
      await pumpUntil(
        tester,
        () =>
            bloc.state is ReadingLoaded &&
            (bloc.state as ReadingLoaded).currentVolume == Volume.two,
      );
      await tester.pump();
      expect(find.text('Volume II'), findsOneWidget);
    });
  });

  group('FamilyAltarCalendar', () {
    testWidgets('month navigation stays within the current year', (
      tester,
    ) async {
      _usePhonePortrait(tester);
      await pumpHome(tester);
      final today = _today();
      String month(int m) => DateFormat('MMMM').format(DateTime(2000, m));

      // Walk to December, then try to go past it.
      for (var m = today.month; m < 12; m++) {
        await tester.tap(find.byIcon(Icons.chevron_right).first);
        await settle(tester);
      }
      expect(find.text(month(12)), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      await settle(tester);
      expect(find.text(month(12)), findsOneWidget);

      // Walk back to January, then try to go before it.
      for (var m = 12; m > 1; m--) {
        await tester.tap(find.byIcon(Icons.chevron_left));
        await settle(tester);
      }
      expect(find.text(month(1)), findsOneWidget);

      await tester.tap(find.byIcon(Icons.today));
      await settle(tester);
      expect(find.text(month(today.month)), findsOneWidget);
    });

    testWidgets('tapping a day opens the reader for it', (tester) async {
      _usePhonePortrait(tester);
      await pumpHome(tester);
      await tester.tap(find.text('15').hitTestable().first);
      await settle(tester);
      final today = _today();
      expect(
        find.textContaining(
          'stub:/reader extra:${DateTime(today.year, today.month, 15)}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('long press toggles read status through a dialog', (
      tester,
    ) async {
      _usePhonePortrait(tester);
      final bloc = await pumpHome(tester);
      final today = _today();
      final day = DateTime(today.year, today.month, 15);

      await tester.longPress(find.text('15').hitTestable().first);
      await settle(tester);
      expect(find.text('Mark as Read'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Mark as Read'), findsNothing);

      await tester.longPress(find.text('15').hitTestable().first);
      await settle(tester);
      await tester.tap(find.text('Mark Read'));
      await settle(tester);
      expect(
        (bloc.state as ReadingLoaded).getStatus(day),
        ReadingStatus.completed,
      );
      expect(find.text('1 / ${_daysInYear(today.year)} Read'), findsOneWidget);

      await tester.longPress(find.text('15').hitTestable().first);
      await settle(tester);
      expect(find.text('Mark as Unread'), findsOneWidget);
      await tester.tap(find.text('Mark Unread'));
      await settle(tester);
      expect((bloc.state as ReadingLoaded).getEntry(day), isNull);
    });

    testWidgets('missed badge opens the missed days screen', (tester) async {
      _usePhonePortrait(tester);
      final today = _today();
      SharedPreferences.setMockInitialValues({
        'first_launch_date': DateTime(today.year).toIso8601String(),
      });
      await pumpHome(tester);
      await tester.tap(find.textContaining('Missed'));
      await settle(tester);
      expect(find.textContaining('stub:/missed-days/book-1'), findsOneWidget);
    });
  });

  group('MissedDaysScreen', () {
    Future<void> pumpMissed(WidgetTester tester, String volumeId) async {
      final bloc = await loadedReadingBloc(tester);
      final router = await pumpApp(
        tester,
        readingBloc: bloc,
        routes: {
          '/missed-days/book-:volumeId':
              (s) => MissedDaysScreen(volumeId: s.pathParameters['volumeId']!),
        },
      );
      unawaited(router.push('/missed-days/book-$volumeId'));
      await settle(tester);
    }

    testWidgets('shows the all-caught-up state', (tester) async {
      await pumpMissed(tester, '2');
      expect(find.text('Volume II · Missed Days'), findsOneWidget);
      expect(find.text("You're all caught up!"), findsOneWidget);
    });

    testWidgets('lists missed days and opens one in the reader', (
      tester,
    ) async {
      final today = _today();
      final start = DateTime(today.year);
      SharedPreferences.setMockInitialValues({
        'first_launch_date': start.toIso8601String(),
      });
      await pumpMissed(tester, '1');

      final missed = today.difference(start).inDays;
      if (missed == 0) {
        expect(find.text("You're all caught up!"), findsOneWidget);
        return;
      }
      expect(
        find.text('$missed ${missed == 1 ? 'day' : 'days'} to catch up'),
        findsOneWidget,
      );
      await tester.tap(find.text(DateFormat('d MMMM yyyy').format(start)));
      await settle(tester);
      expect(find.textContaining('stub:/reader extra:$start'), findsOneWidget);

      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.textContaining('stub:/ '), findsOneWidget);
    });

    testWidgets('titles unknown volume ids generically', (tester) async {
      await pumpMissed(tester, '9');
      expect(find.text('Volume 9 · Missed Days'), findsOneWidget);
      await pumpMissed(tester, '3');
      expect(find.text('Volume III · Missed Days'), findsOneWidget);
    });
  });
}

int _daysInYear(int year) =>
    DateTime(year + 1).difference(DateTime(year)).inDays;

void unawaited(Future<void> _) {}
