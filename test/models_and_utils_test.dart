import 'package:family_altar/models/reading_entry.dart';
import 'package:family_altar/models/volume.dart';
import 'package:family_altar/notification_settings.dart';
import 'package:family_altar/screens/reader/domain/entities/reading.dart'
    as entities;
import 'package:family_altar/screens/reader/domain/page.dart';
import 'package:family_altar/screens/reader/domain/reader_route_args.dart';
import 'package:family_altar/screens/reader/domain/reading.dart';
import 'package:family_altar/screens/reader/domain/text_highlight.dart';
import 'package:family_altar/theme/app_colors.dart';
import 'package:family_altar/theme/app_icons.dart';
import 'package:family_altar/utils/utilities.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _reading = Reading(
  date: 'January 1',
  scripture: '(John 3:16)',
  quote: 'For God so loved the world.',
  dailyReading: 'Genesis 1-3',
  title: 'The Word — 1960',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ReadingEntry', () {
    test('round trips through JSON', () {
      final entry = ReadingEntry(
        date: DateTime(2024, 3, 4),
        status: ReadingStatus.missed,
      );
      expect(ReadingEntry.fromJson(entry.toJson()), entry);
    });

    test('copyWith replaces only the given fields', () {
      final entry = ReadingEntry(
        date: DateTime(2024, 3, 4),
        status: ReadingStatus.upcoming,
      );
      expect(entry.copyWith().status, ReadingStatus.upcoming);
      expect(
        entry.copyWith(status: ReadingStatus.completed).status,
        ReadingStatus.completed,
      );
      expect(entry.copyWith(date: DateTime(2025)).date, DateTime(2025));
    });

    test('isToday and normalizedDate', () {
      final now = DateTime.now();
      expect(
        ReadingEntry(date: now, status: ReadingStatus.upcoming).isToday,
        isTrue,
      );
      final other = ReadingEntry(
        date: DateTime(2000, 1, 2, 13, 45),
        status: ReadingStatus.upcoming,
      );
      expect(other.isToday, isFalse);
      expect(other.normalizedDate, DateTime(2000, 1, 2));
    });
  });

  group('Volume', () {
    test('each volume exposes distinct paths and keys', () {
      expect(Volume.values.map((v) => v.assetBasePath).toSet(), hasLength(3));
      expect(Volume.one.storageSuffix, '');
      expect(Volume.two.storageSuffix, '_v2');
      expect(Volume.three.storageSuffix, '_v3');
      expect(Volume.values.map((v) => v.volumeId), ['1', '2', '3']);
      expect(Volume.values.map((v) => v.displayTitle), [
        'Volume I',
        'Volume II',
        'Volume III',
      ]);
    });

    test('banner layout values are fractions', () {
      for (final v in Volume.values) {
        expect(v.bannerImagePath, startsWith('assets/images/'));
        expect(v.bannerFocalY, inInclusiveRange(0, 1));
        expect(v.bannerTargetY, inInclusiveRange(0, 1));
        expect(v.bannerAspectRatio, greaterThan(0));
      }
    });

    test('each volume has its own app bar color', () {
      for (final isDark in [true, false]) {
        expect(
          Volume.values.map((v) => v.appBarColor(isDark: isDark)).toSet(),
          hasLength(Volume.values.length),
        );
      }
    });
  });

  group('value objects', () {
    test('Reading, Page and entities.Reading use value equality', () {
      expect(
        _reading,
        const Reading(
          date: 'January 1',
          scripture: '(John 3:16)',
          quote: 'For God so loved the world.',
          dailyReading: 'Genesis 1-3',
          title: 'The Word — 1960',
        ),
      );
      expect(const Page(text: 'a'), const Page(text: 'a'));
      expect(const Page(text: 'a'), isNot(const Page(text: 'b')));
      const e = entities.Reading(
        date: 'd',
        scripture: 's',
        quote: 'q',
        dailyReading: 'r',
      );
      expect(e.props, ['d', 's', 'q', 'r']);
    });

    test('ReaderRouteArgs carries an optional scroll target', () {
      const highlight = TextHighlight(
        id: 'x',
        start: 0,
        end: 1,
        colorId: 'yellow',
      );
      final args = ReaderRouteArgs(
        date: DateTime(2024),
        scrollTarget: const HighlightScrollTarget(
          field: HighlightField.quote,
          highlight: highlight,
        ),
      );
      expect(args.scrollTarget!.field, HighlightField.quote);
      expect(args.scrollTarget!.highlight, highlight);
      expect(ReaderRouteArgs(date: DateTime(2024)).scrollTarget, isNull);
    });
  });

  group('Utils.getLastAccessedDay', () {
    test('returns null when nothing is stored', () async {
      expect(await Utils.getLastAccessedDay(), isNull);
    });

    test('reads the volume-namespaced key', () async {
      SharedPreferences.setMockInitialValues({
        'last_accessed_day': DateTime(2024, 5, 6).toIso8601String(),
        'last_accessed_day_v2': DateTime(2024, 7, 8).toIso8601String(),
      });
      expect(await Utils.getLastAccessedDay(), DateTime(2024, 5, 6));
      expect(
        await Utils.getLastAccessedDay(volume: Volume.two),
        DateTime(2024, 7, 8),
      );
      expect(await Utils.getLastAccessedDay(volume: Volume.three), isNull);
    });

    test('swallows a malformed stored date', () async {
      SharedPreferences.setMockInitialValues({
        'last_accessed_day': 'not a date',
      });
      expect(await Utils.getLastAccessedDay(), isNull);
    });
  });

  group('string helpers', () {
    test('stripMargin removes everything up to the margin character', () {
      expect('  |a\n    |b\nc'.stripMargin(), 'a\nb\nc');
      expect('  #a'.stripMargin('#'), 'a');
    });

    test('formatReadingForSharing uses the volume-specific label', () {
      final v1 = formatReadingForSharing(_reading);
      expect(v1, contains('Family Altar - Volume I'));
      expect(v1, contains('Daily Reading:'));
      expect(v1, contains(_reading.quote));
      expect(v1, contains(_reading.title));

      final v2 = formatReadingForSharing(_reading, volume: Volume.two);
      expect(v2, contains('Family Altar - Volume II'));
      expect(v2, contains('Parallel Scripture:'));
    });

    test('date formatters', () {
      expect(formatDateTypeToDDMMYYY(DateTime(2024, 3, 9)), '9 March 2024');
      expect(formatDateTypeToDDMM(DateTime(2024, 3, 9)), '9 March');
    });
  });

  group('NotificationSettings', () {
    test('defaults before anything is stored', () async {
      expect(await NotificationSettings.isEnabled(), isFalse);
      expect(await NotificationSettings.hasPromptedForPermission(), isFalse);
      expect(
        await NotificationSettings.hasPromptedForBatteryOptimization(),
        isFalse,
      );
      expect(
        await NotificationSettings.getTimeOfDay(),
        NotificationSettings.defaultTime,
      );
    });

    test('persists every setting', () async {
      await NotificationSettings.setEnabled(enabled: true);
      await NotificationSettings.setHasPromptedForPermission();
      await NotificationSettings.setHasPromptedForBatteryOptimization();
      await NotificationSettings.setTimeOfDay(
        const TimeOfDay(hour: 21, minute: 15),
      );

      expect(await NotificationSettings.isEnabled(), isTrue);
      expect(await NotificationSettings.hasPromptedForPermission(), isTrue);
      expect(
        await NotificationSettings.hasPromptedForBatteryOptimization(),
        isTrue,
      );
      expect(
        await NotificationSettings.getTimeOfDay(),
        const TimeOfDay(hour: 21, minute: 15),
      );
    });

    test('wraps an out-of-range stored minute count into a day', () async {
      SharedPreferences.setMockInitialValues({
        'notification_time_minutes': 24 * 60 + 90,
      });
      expect(
        await NotificationSettings.getTimeOfDay(),
        const TimeOfDay(hour: 1, minute: 30),
      );
    });
  });

  test('AppIcons sizes grow with the enum', () {
    final sizes = IconSize.values.map(AppIcons.getIconSize).toList();
    expect(sizes, [16, 20, 24, 32]);
  });

  testWidgets('ThemeColors resolves every color in light and dark', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final c = captured;
      expect(c.isDarkMode, brightness == Brightness.dark);
      final colors = <Color>[
        c.accent,
        c.primaryColor,
        c.backgroundColor,
        c.surfaceColor,
        c.textColor,
        c.errorColor,
        c.appBarColor,
        c.appBarTitleColor,
        c.appBarLeadingIconColor,
        c.primaryButtonBGColor,
        c.calendarTodayBG,
        c.calendarCompletedBG,
        c.calendarMissedBG,
        c.calendarUpcomingBG,
        c.calendarTodayBorder,
        c.calendarCompletedBorder,
        c.calendarMissedBorder,
        c.calendarUpcomingBorder,
        c.calendarCompletedIcon,
        c.calendarMissedIcon,
        c.calendarDayHeader,
        c.calendarCurrentWeekday,
        c.calendarCellBorder,
        c.calendarTrailingDate,
        c.calendarDayText,
        c.calendarDayTextSecondary,
        c.calendarUpcomingDayText,
        c.calendarMonthText,
        c.missedDaysBadgeBG,
        c.missedDaysBadgeText,
        c.legendBorder,
        c.legendText,
        c.dialogBG,
        c.dialogTitle,
        c.dialogContent,
        c.dialogCancel,
        for (final id in c.highlightColorIds) c.highlightColor(id),
        c.highlightColor('no-such-color'),
      ];
      expect(colors, everyElement(isA<Color>()));
      expect(c.highlightColorIds, isNotEmpty);
    }
  });
}
