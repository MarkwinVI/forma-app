import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/weekly_quota.dart';

void main() {
  // Monday 9 November 2026 starts the week; Thursday the 12th is "now".
  final monday = DateTime(2026, 11, 9);
  final thursday = DateTime(2026, 11, 12, 9);

  WeeklyQuota quota(
    List<DateTime> dates, {
    int target = 3,
    DateTime? now,
  }) =>
      WeeklyQuota.resolve(
        sessionDates: dates,
        target: target,
        now: now ?? thursday,
      );

  group('the week', () {
    test('runs Monday to Sunday', () {
      expect(WeeklyQuota.weekStartOf(thursday), monday);
      expect(WeeklyQuota.weekStartOf(DateTime(2026, 11, 15, 23)), monday);
      expect(WeeklyQuota.weekStartOf(monday), monday);
      expect(WeeklyQuota.weekStartOf(DateTime(2026, 11, 16)),
          DateTime(2026, 11, 16));
    });

    test('counts the days left with today included', () {
      expect(quota([], now: monday).daysLeft, 7);
      expect(quota([]).daysLeft, 4);
      expect(quota([], now: DateTime(2026, 11, 15)).daysLeft, 1);
    });

    test('holds across a clock change', () {
      // Clocks go back on Sunday 25 October 2026 in Europe; whatever the
      // zone, the Monday before is still that week's start.
      expect(
        WeeklyQuota.weekStartOf(DateTime(2026, 10, 25, 12)),
        DateTime(2026, 10, 19),
      );
    });
  });

  group('the count', () {
    test('is nothing with no sessions', () {
      final week = quota([]);
      expect(week.done, 0);
      expect(week.remaining, 3);
      expect(week.isComplete, isFalse);
    });

    test('takes this week’s sessions and leaves last week’s out', () {
      final week = quota([
        DateTime(2026, 11, 6, 18), // last week
        DateTime(2026, 11, 9, 18),
        DateTime(2026, 11, 11, 7),
      ]);
      expect(week.done, 2);
      expect(week.remaining, 1);
    });

    test('a week that ended short leaves nothing behind', () {
      // One of three last week: this week still starts from zero.
      expect(quota([DateTime(2026, 11, 3)]).done, 0);
    });

    test('is complete at the target, and reads past it', () {
      final week = quota([
        DateTime(2026, 11, 9),
        DateTime(2026, 11, 10),
        DateTime(2026, 11, 11),
        DateTime(2026, 11, 12, 8),
      ]);
      // Four days on a three-day program is four.
      expect(week.done, 4);
      expect(week.isComplete, isTrue);
      expect(week.remaining, 0);
    });

    test('two sessions on one day are one training day', () {
      final week = quota([
        DateTime(2026, 11, 9, 8),
        DateTime(2026, 11, 9, 18),
        DateTime(2026, 11, 11, 7),
      ]);
      expect(week.done, 2);
      expect(week.remaining, 1);
    });

    test('days past last week’s target do not carry into this week', () {
      // Four last week on a three-a-week program: this week starts at zero.
      final week = quota([
        DateTime(2026, 11, 2),
        DateTime(2026, 11, 3),
        DateTime(2026, 11, 5),
        DateTime(2026, 11, 7),
      ]);
      expect(week.done, 0);
    });

    test('a workout dated past this week counts nowhere', () {
      // A clock set back: next week's date is not this week's day.
      expect(quota([DateTime(2026, 11, 17)]).done, 0);
    });

    test('a target below one is read as one', () {
      final week = quota([DateTime(2026, 11, 10)], target: 0);
      expect(week.target, 1);
      expect(week.isComplete, isTrue);
    });
  });
}
