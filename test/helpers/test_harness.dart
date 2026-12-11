import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:family_altar/i18n/strings.g.dart';
import 'package:family_altar/main.dart';
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/repository/reading_repository.dart';
import 'package:family_altar/repository/search_repository.dart';
import 'package:family_altar/screens/reader/bloc/reading_bloc.dart';
import 'package:family_altar/storage/local_reading_storage.dart';
import 'package:family_altar/theme/bloc/theme_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

/// The book text files are gitignored (see CLAUDE.md), so tests never read
/// real readings. These helpers generate small synthetic readings in each
/// volume's file format instead.
String fakeReadingText(DateTime date, Volume volume) {
  final day = DateFormat('MMMM d').format(date);
  final body =
      '(John 3:16)\n\n'
      'Quote for $day. The Lord is faithful and His grace abounds.\n\n';
  return switch (volume) {
    Volume.one =>
      '$day\n\n${body}Daily Reading: Genesis 1-3.\n\n'
          '[[[The Word Made Flesh — 1960]]]\n',
    Volume.two =>
      '$day\n\n${body}Parallel Scriptures: Romans 8:28\n\n'
          '[[[Faith Is the Substance — 1961]]]\n',
    Volume.three =>
      'Day 1\tThe Family Altar\t$day\n\n$body'
          '[[[Grace Upon Grace — 1962]]]\n',
  };
}

const fakeForewordText = 'Foreword first line\nwrapped line.\n\nSecond para.';
const fakePrefaceText = 'Preface first line\nwrapped line.\n\nSecond para.';

/// Encodes [text] the way Volume III's files are stored: UTF-16 LE + BOM.
Uint8List encodeUtf16LeWithBom(String text) {
  final bytes = BytesBuilder()..add([0xFF, 0xFE]);
  for (final unit in text.codeUnits) {
    bytes.add([unit & 0xFF, unit >> 8]);
  }
  return bytes.toBytes();
}

final Map<String, Volume> _volumeByFolder = {
  for (final v in Volume.values) v.assetBasePath.split('/').last: v,
};

/// Builds the synthetic contents for an asset [key], or null if [key] is
/// not a reading/static-page path.
Uint8List? fakeTextAsset(String key) {
  final parts = key.split('/');
  if (parts.length < 3 || !key.endsWith('.txt')) return null;
  final volume = _volumeByFolder[parts[1]];
  if (volume == null) return null;
  final fileName = parts.last;

  String text;
  if (parts.length == 4 && parts[2] == 'daily_readings') {
    // Parse by hand: DateFormat.parse defaults to 1970, which would roll
    // February_29 over to March 1.
    final [monthName, day] = fileName.replaceAll('.txt', '').split('_');
    final month = DateFormat('MMMM').parse(monthName).month;
    text = fakeReadingText(DateTime(2024, month, int.parse(day)), volume);
  } else if (fileName == 'Foreword.txt') {
    text = fakeForewordText;
  } else if (fileName.toLowerCase() == 'preface.txt') {
    text = fakePrefaceText;
  } else {
    return null;
  }

  return volume == Volume.three && parts[2] == 'daily_readings'
      ? encodeUtf16LeWithBom(text)
      : Uint8List.fromList(utf8.encode(text));
}

/// Asset keys that should fail to load (simulating a missing file).
final Set<String> failingAssetKeys = {};

/// Routes `rootBundle` through synthetic book text, falling back to the
/// real test asset bundle for images, fonts and the asset manifest.
void installFakeAssets() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (message) async {
        final key = Uri.decodeFull(
          utf8.decode(
            message!.buffer.asUint8List(
              message.offsetInBytes,
              message.lengthInBytes,
            ),
          ),
        );
        if (failingAssetKeys.contains(key)) return null;
        final fake = fakeTextAsset(key);
        if (fake != null) return ByteData.sublistView(fake);
        for (final base in ['build/unit_test_assets/', '']) {
          final file = File('$base$key');
          if (file.existsSync()) {
            return ByteData.sublistView(file.readAsBytesSync());
          }
        }
        return null;
      });
}

/// Every platform channel call recorded by [installPluginMocks].
final List<MethodCall> pluginCalls = [];

/// Answers for the notification plugin's permission queries.
bool fakeNotificationsPermitted = true;

/// Stubs the share, notification, timezone and permission plugins.
void installPluginMocks() {
  pluginCalls.clear();
  // Tests don't run the generated plugin registrant.
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  messenger
    // SystemChrome calls otherwise never complete under fake async, which
    // would stall main()'s `await SystemChrome.setEnabledSystemUIMode`.
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null)
    ..setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        pluginCalls.add(call);
        return 'dev.fluttercommunity.plus/share/unavailable';
      },
    )
    ..setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async {
        pluginCalls.add(call);
        return switch (call.method) {
          'initialize' => true,
          'requestNotificationsPermission' => fakeNotificationsPermitted,
          'areNotificationsEnabled' => fakeNotificationsPermitted,
          _ => null,
        };
      },
    )
    ..setMockMethodCallHandler(const MethodChannel('flutter_timezone'), (
      call,
    ) async {
      pluginCalls.add(call);
      return 'UTC';
    })
    ..setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        pluginCalls.add(call);
        return switch (call.method) {
          'checkPermissionStatus' => 1,
          'requestPermissions' => <int, int>{},
          _ => null,
        };
      },
    );
}

/// Placeholder for any route a test isn't exercising. Shows the path and
/// the `extra` it was pushed with, so navigation can be asserted on.
Widget routeStub(GoRouterState state) => Scaffold(
  appBar: AppBar(),
  body: Text('stub:${state.uri.path} extra:${state.extra}'),
);

const _knownPaths = [
  '/',
  '/settings',
  '/search',
  '/book-selection',
  '/reader',
  '/highlights',
  '/foreword-preface',
  '/missed-days/book-:volumeId',
];

ReadingRepository fakeReadingRepository() =>
    ReadingRepository(LocalReadingStorage());

/// Pumps [MyApp] with a router whose [routes] are real screens and every
/// other app path is a [routeStub]. Returns the router so tests can push
/// screens onto a stub home (letting back buttons pop).
Future<GoRouter> pumpApp(
  WidgetTester tester, {
  required ReadingBloc readingBloc,
  Map<String, Widget Function(GoRouterState state)> routes = const {},
  ThemeBloc? themeBloc,
  SearchRepository? searchRepository,
  String initialLocation = '/',
  Object? initialExtra,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    initialExtra: initialExtra,
    routes: [
      for (final path in {..._knownPaths, ...routes.keys})
        GoRoute(
          path: path,
          builder: (context, state) => (routes[path] ?? routeStub)(state),
        ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    TranslationProvider(
      child: MultiRepositoryProvider(
        providers: [
          RepositoryProvider.value(value: readingBloc.readingRepository),
          RepositoryProvider.value(
            value:
                searchRepository ??
                SearchRepository(readingBloc.readingRepository),
          ),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: readingBloc),
            BlocProvider.value(value: themeBloc ?? ThemeBloc()),
          ],
          child: MyApp(router: router),
        ),
      ),
    ),
  );
  await tester.pump();
  return router;
}

/// A [ReadingBloc] already loaded on [date], backed by synthetic assets.
Future<ReadingBloc> loadedReadingBloc(
  WidgetTester tester, {
  DateTime? date,
  Volume volume = Volume.one,
}) async {
  final bloc = ReadingBloc(
    readingRepository: fakeReadingRepository(),
    initialVolume: volume,
  );
  addTearDown(bloc.close);
  await bloc.initializeFirstLaunchDate();
  bloc.add(LoadReadingEvent(date: date ?? DateTime.now()));
  await pumpUntil(tester, () => bloc.state is ReadingLoaded);
  return bloc;
}

/// Pumps frames until [condition] holds. Blocs created inside a widget
/// test live in its fake-async zone, so they only progress when pumped.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxPumps = 100,
}) async {
  for (var i = 0; i < maxPumps && !condition(); i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue, reason: 'condition not met after pumping');
}

/// Like `pumpAndSettle`, but bounded — safe with repeating animations
/// (e.g. the calendar's pulsing missed-days badge).
Future<void> settle(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Loads the bundled Google Fonts up front. Otherwise they finish loading
/// partway through the first test of a file, changing text metrics between
/// layout and paint. Call from `setUpAll`, after [installFakeAssets].
Future<void> preloadFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeAssets();
  GoogleFonts.openSans();
  GoogleFonts.openSans(fontWeight: FontWeight.w700);
  GoogleFonts.openSans(fontWeight: FontWeight.w900);
  GoogleFonts.openSans(fontStyle: FontStyle.italic);
  GoogleFonts.allura();
  await GoogleFonts.pendingFonts();
}
