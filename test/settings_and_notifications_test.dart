import 'dart:convert';

import 'package:family_altar/models/volume.dart';
import 'package:family_altar/notification_service.dart';
import 'package:family_altar/notification_settings.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/screens/reader/cubit/highlight_cubit.dart';
import 'package:family_altar/screens/settings/settings_screen.dart';
import 'package:family_altar/theme/bloc/theme_bloc.dart';
import 'package:family_altar/widgets/theme_widgets.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_harness.dart';

bool _called(String method) => pluginCalls.any((c) => c.method == method);

void main() {
  setUpAll(preloadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeAssets();
    installPluginMocks();
    fakeNotificationsPermitted = true;
  });

  Future<(ReadingBloc, ThemeBloc)> pumpSettings(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1400, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bloc = await loadedReadingBloc(tester);
    final theme = ThemeBloc();
    addTearDown(theme.close);
    final router = await pumpApp(
      tester,
      readingBloc: bloc,
      themeBloc: theme,
      routes: {'/settings': (_) => const SettingsScreen()},
    );
    router.push('/settings').ignore();
    await settle(tester);
    return (bloc, theme);
  }

  /// The app's ThemeData is built once (statically) for Android, so iOS
  /// flows are pumped with their own iOS-platform theme.
  Future<ReadingBloc> pumpIosSettings(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1400, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bloc = await loadedReadingBloc(tester);
    final theme = ThemeBloc();
    addTearDown(theme.close);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: bloc),
          BlocProvider.value(value: theme),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: const SettingsScreen(),
        ),
      ),
    );
    await settle(tester);
    return bloc;
  }

  group('SettingsScreen', () {
    testWidgets('theme radios set the theme mode', (tester) async {
      final (_, theme) = await pumpSettings(tester);
      await tester.tap(find.text('Dark'));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.dark);
      await tester.tap(find.text('Light'));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.light);
    });

    testWidgets('back button pops', (tester) async {
      await pumpSettings(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.textContaining('stub:/ '), findsOneWidget);
    });

    testWidgets('enabling reminders schedules them', (tester) async {
      await pumpSettings(tester);
      expect(find.text('Notifications are off'), findsOneWidget);

      await tester.tap(find.text('Daily reminder'));
      await settle(tester);
      expect(find.text('Notifications are enabled'), findsOneWidget);
      expect(await NotificationSettings.isEnabled(), isTrue);
      expect(_called('zonedSchedule'), isTrue);

      await tester.tap(find.text('Daily reminder'));
      await settle(tester);
      expect(find.text('Notifications are off'), findsOneWidget);
      expect(await NotificationSettings.isEnabled(), isFalse);
      expect(_called('cancel'), isTrue);
    });

    testWidgets('a denied permission shows a snackbar', (tester) async {
      fakeNotificationsPermitted = false;
      await pumpSettings(tester);
      await tester.tap(find.text('Daily reminder'));
      await settle(tester);
      expect(
        find.text('Notifications are disabled for this app.'),
        findsOneWidget,
      );
      expect(find.text('Notifications are off'), findsOneWidget);
    });

    testWidgets('reminder time uses the Material picker', (tester) async {
      await NotificationSettings.setEnabled(enabled: true);
      await pumpSettings(tester);
      expect(find.text('8:00 AM'), findsOneWidget);

      await tester.tap(find.text('Daily reminder time'));
      await settle(tester);
      // Switch the dial to PM and confirm.
      await tester.tap(find.text('PM'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(find.text('8:00 PM'), findsOneWidget);
      expect(
        await NotificationSettings.getTimeOfDay(),
        const TimeOfDay(hour: 20, minute: 0),
      );
      expect(_called('zonedSchedule'), isTrue);
    });

    testWidgets('reminder time uses the Cupertino picker on iOS', (
      tester,
    ) async {
      await NotificationSettings.setEnabled(enabled: true);
      await pumpIosSettings(tester);

      await tester.tap(find.text('Daily reminder time'));
      await settle(tester);
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      await tester.drag(
        find.byType(CupertinoDatePicker),
        const Offset(0, -64),
        warnIfMissed: false,
      );
      await settle(tester);
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(
        await NotificationSettings.getTimeOfDay(),
        isNot(NotificationSettings.defaultTime),
      );
    });

    group('reset', () {
      Future<void> seedProgressAndHighlights(ReadingBloc bloc) async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'highlights',
          json.encode({
            '01-01': {
              'quote': [
                {'id': 'x', 's': 0, 'e': 1, 'c': 'yellow'},
              ],
            },
          }),
        );
      }

      testWidgets('cancel keeps everything', (tester) async {
        await pumpSettings(tester);
        expect(
          find.text('Clear all reading progress for Volume I'),
          findsOneWidget,
        );
        await tester.tap(find.text('Reset'));
        await settle(tester);
        expect(
          find.textContaining('What would you like to clear'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        expect(find.textContaining('has been reset'), findsNothing);
      });

      testWidgets('progress only keeps highlights', (tester) async {
        final (bloc, _) = await pumpSettings(tester);
        await seedProgressAndHighlights(bloc);
        await tester.tap(find.text('Reset'));
        await settle(tester);
        await tester.tap(find.text('Just reading progress'));
        await settle(tester);
        expect(find.text('Reading progress has been reset'), findsOneWidget);
        expect(await loadAllHighlights(Volume.one), hasLength(1));
      });

      testWidgets('everything also clears highlights', (tester) async {
        final (bloc, _) = await pumpSettings(tester);
        await seedProgressAndHighlights(bloc);
        await tester.tap(find.text('Reset'));
        await settle(tester);
        await tester.tap(find.text('Everything, including highlights'));
        await settle(tester);
        expect(
          find.text('Reading progress and highlights have been cleared'),
          findsOneWidget,
        );
        expect(await loadAllHighlights(Volume.one), isEmpty);
      });

      testWidgets('iOS uses a Cupertino dialog', (tester) async {
        await pumpIosSettings(tester);
        await tester.tap(find.text('Reset'));
        await settle(tester);
        expect(find.byType(CupertinoAlertDialog), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await settle(tester);

        await tester.tap(find.text('Reset'));
        await settle(tester);
        await tester.tap(find.text('Just reading progress'));
        await settle(tester);
        expect(find.text('Reading progress has been reset'), findsOneWidget);

        // Let the first snackbar expire so the next one is shown.
        await tester.pump(const Duration(seconds: 10));
        await settle(tester);
        await tester.tap(find.text('Reset'));
        await settle(tester);
        await tester.tap(find.text('Everything, including highlights'));
        await settle(tester);
        expect(
          find.text('Reading progress and highlights have been cleared'),
          findsOneWidget,
        );
      });

      testWidgets('label follows the active volume', (tester) async {
        final (bloc, _) = await pumpSettings(tester);
        bloc.add(const SwitchVolumeEvent(Volume.two));
        await pumpUntil(
          tester,
          () =>
              bloc.state is ReadingLoaded &&
              (bloc.state as ReadingLoaded).currentVolume == Volume.two,
        );
        await settle(tester);
        expect(
          find.text('Clear all reading progress for Volume II'),
          findsOneWidget,
        );
      });
    });
  });

  group('NotificationService', () {
    test('initAndScheduleDaily does nothing while disabled', () async {
      expect(await NotificationService().initAndScheduleDaily(), isFalse);
      expect(pluginCalls, isEmpty);
    });

    test('initAndScheduleDaily schedules when enabled and allowed', () async {
      await NotificationSettings.setEnabled(enabled: true);
      expect(await NotificationService().initAndScheduleDaily(), isTrue);
      expect(_called('initialize'), isTrue);
      expect(_called('createNotificationChannel'), isTrue);
      expect(_called('zonedSchedule'), isTrue);
    });

    test('initAndScheduleDaily stops when the OS disallows', () async {
      await NotificationSettings.setEnabled(enabled: true);
      fakeNotificationsPermitted = false;
      expect(await NotificationService().initAndScheduleDaily(), isFalse);
      expect(_called('zonedSchedule'), isFalse);
    });

    test('dismissAndReschedule cancels and reschedules', () async {
      await NotificationService().dismissAndReschedule();
      expect(pluginCalls, isEmpty, reason: 'disabled: nothing to do');

      await NotificationSettings.setEnabled(enabled: true);
      await NotificationService().dismissAndReschedule();
      expect(_called('cancel'), isTrue);
      expect(_called('zonedSchedule'), isTrue);
    });

    test('battery optimization is a no-op off Android', () async {
      final service = NotificationService();
      expect(await service.isIgnoringBatteryOptimizations(), isTrue);
      expect(await service.requestIgnoreBatteryOptimizations(), isTrue);
    });

    testWidgets('bootstrapper prompts once, then just schedules', (
      tester,
    ) async {
      Future<void> boot() async {
        await tester.pumpWidget(
          const NotificationBootstrapper(child: SizedBox()),
        );
        await settle(tester);
      }

      await boot();
      expect(await NotificationSettings.hasPromptedForPermission(), isTrue);
      expect(await NotificationSettings.isEnabled(), isTrue);
      expect(_called('requestNotificationsPermission'), isTrue);

      pluginCalls.clear();
      await tester.pumpWidget(const SizedBox());
      await boot();
      expect(_called('requestNotificationsPermission'), isFalse);
      expect(_called('zonedSchedule'), isTrue);

      pluginCalls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(_called('cancel'), isTrue);
    });
  });

  group('theme widgets', () {
    Future<ThemeBloc> pumpWidgetWithTheme(
      WidgetTester tester,
      Widget child,
    ) async {
      final theme = ThemeBloc();
      addTearDown(theme.close);
      await tester.pumpWidget(
        BlocProvider.value(
          value: theme,
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );
      return theme;
    }

    testWidgets('toggle button cycles the theme and its icon', (tester) async {
      final theme = await pumpWidgetWithTheme(
        tester,
        const ThemeToggleButton(),
      );
      expect(find.byTooltip('Switch to Dark Mode'), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.dark);
      expect(find.byTooltip('Switch to Light Mode'), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.light);
      expect(find.byIcon(Icons.dark_mode), findsOneWidget);
    });

    testWidgets('selector radios set the mode', (tester) async {
      final theme = await pumpWidgetWithTheme(tester, const ThemeSelector());
      expect(find.text('Theme Settings'), findsOneWidget);
      await tester.tap(find.text('Dark'));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.dark);
      await tester.tap(find.text('System'));
      await settle(tester);
      expect(theme.state.themeMode, ThemeMode.system);
      // Back in system mode with the system dark: toggle offers light.
      theme.emit(theme.state.copyWith(isDarkMode: true));
      await tester.pump();
    });
  });
}
