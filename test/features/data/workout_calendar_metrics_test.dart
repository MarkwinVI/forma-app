import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/workout_history_model.dart';
import 'package:forma_app/features/data/workout_calendar_metrics.dart';

void main() {
  group('WorkoutCalendarMetrics', () {
    // Thursday Jun 18 2026 throughout. Weeks start Monday: Jun 15 (this
    // week), Jun 8, Jun 1, May 25.
    test('one session a week, weeks in a row, is a streak', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 1)),
          _workout('b', DateTime(2026, 6, 8)),
          _workout('c', DateTime(2026, 6, 15)),
        ],
      );

      expect(metrics.currentStreakWeeks, 3);
      expect(metrics.bestStreakWeeks, 3);
      expect(metrics.sessionsThisWeek, 1);
    });

    test('one trained week is a streak of one', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 15)),
          _workout('b', DateTime(2026, 6, 16)),
        ],
      );

      expect(metrics.currentStreakWeeks, 1);
      expect(metrics.bestStreakWeeks, 1);
    });

    test('a current week with no session yet does not break it', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 2)),
          _workout('b', DateTime(2026, 6, 11)),
        ],
      );

      expect(metrics.currentStreakWeeks, 2);
    });

    test('a finished week with no session ends the streak', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 5, 26)),
          _workout('b', DateTime(2026, 6, 2)),
        ],
      );

      // Jun 8 went by untrained, and this week has nothing yet.
      expect(metrics.currentStreakWeeks, 0);
      expect(metrics.bestStreakWeeks, 2);
    });

    test('a week off ends the streak; best remembers', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          // Three weeks: May 11, May 18, May 25.
          for (final day in [12, 19, 26])
            _workout('may-$day', DateTime(2026, 5, day)),
          // Jun 1: nothing. Jun 8 and Jun 15 trained again.
          _workout('a', DateTime(2026, 6, 9)),
          _workout('b', DateTime(2026, 6, 17)),
        ],
      );

      expect(metrics.currentStreakWeeks, 2);
      expect(metrics.bestStreakWeeks, 3);
    });

    test('no sessions at all is no streak', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: const [],
      );

      expect(metrics.currentStreakWeeks, 0);
      expect(metrics.bestStreakWeeks, 0);
    });
  });
}

PastWorkout _workout(String id, DateTime loggedAt) {
  return PastWorkout(
    id: id,
    title: id,
    sessionType: 'full_body',
    startedAt: loggedAt,
    loggedAt: loggedAt,
    exercises: const [],
  );
}
