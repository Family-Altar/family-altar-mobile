import 'package:family_altar/main.dart' as app;
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/navigation_service.dart';
import 'package:family_altar/screens/book_selection/book_selection_screen.dart';
import 'package:family_altar/screens/foreword_preface/foreword_preface_screen.dart';
import 'package:family_altar/screens/highlights/highlights_list_screen.dart';
import 'package:family_altar/screens/home/home_screen.dart';
import 'package:family_altar/screens/missed_days/missed_days_screen.dart';
import 'package:family_altar/screens/reader/domain/reader_route_args.dart';
import 'package:family_altar/screens/reader/domain/text_highlight.dart';
import 'package:family_altar/screens/reader/reader_screen.dart';
import 'package:family_altar/screens/search/search_screen.dart';
import 'package:family_altar/screens/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

void main() {
  setUpAll(preloadFonts);

  testWidgets('main() boots the app and every route builds', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      // An out-of-range saved volume is clamped.
      'active_volume': 99,
    });
    installFakeAssets();
    installPluginMocks();

    app.main();
    await pumpUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Volume III'), findsOneWidget);

    GoRouter router() => GoRouter.of(rootNavigatorKey.currentContext!);

    Future<void> visit(String path, Type screen, {Object? extra}) async {
      router().go(path, extra: extra);
      await settle(tester);
      expect(find.byType(screen), findsOneWidget, reason: path);
    }

    await visit('/settings', SettingsScreen);
    await visit('/search', SearchScreen);
    await visit('/book-selection', BookSelectionScreen);
    await visit('/highlights', HighlightsListScreen);
    await visit('/missed-days/book-2', MissedDaysScreen);
    await visit('/foreword-preface', ForewordPrefaceScreen);
    await visit(
      '/foreword-preface',
      ForewordPrefaceScreen,
      extra: (Section.preface, Volume.two),
    );
    await visit(
      '/reader',
      ReaderScreen,
      extra: ReaderRouteArgs(
        date: DateTime(2024, 3, 3),
        scrollTarget: const HighlightScrollTarget(
          field: HighlightField.quote,
          highlight: TextHighlight(
            id: 'x',
            start: 0,
            end: 1,
            colorId: 'yellow',
          ),
        ),
      ),
    );

    // Tapping a notification lands on today's reading.
    router().go('/');
    await settle(tester);
    navigateToTodayReading();
    await settle(tester);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byType(ReaderScreenProvider), findsOneWidget);
  });
}
