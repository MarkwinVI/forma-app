import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/workout_history_model.dart';
import 'package:forma_app/features/data/workout_calendar_metrics.dart';

void main() {
  group('WorkoutCalendarMetrics', () {
    // Thursday Jun 18 2026 throughout. Weeks start Monday: Jun 15 (this
    // week), Jun 8, Jun 1, May 25.
    test('two sessions in each of two weeks in a row start a streak', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 9)),
          _workout('b', DateTime(2026, 6, 11)),
          _workout('c', DateTime(2026, 6, 15)),
          _workout('d', DateTime(2026, 6, 17)),
        ],
      );

      expect(metrics.currentStreakWeeks, 2);
      expect(metrics.bestStreakWeeks, 2);
      expect(metrics.sessionsThisWeek, 2);
    });

    test('one session does not carry a week', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 9)),
          _workout('b', DateTime(2026, 6, 11)),
          _workout('c', DateTime(2026, 6, 2)),
        ],
      );

      // Last week counts, the week before had a single session.
      expect(metrics.currentStreakWeeks, 0);
      expect(metrics.bestStreakWeeks, 0);
    });

    test('one counting week alone is not a streak yet', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 15)),
          _workout('b', DateTime(2026, 6, 16)),
        ],
      );

      expect(metrics.currentStreakWeeks, 0);
    });

    test('a current week still short of two sessions does not break it', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          _workout('a', DateTime(2026, 6, 2)),
          _workout('b', DateTime(2026, 6, 4)),
          _workout('c', DateTime(2026, 6, 9)),
          _workout('d', DateTime(2026, 6, 11)),
          _workout('e', DateTime(2026, 6, 15)),
        ],
      );

      expect(metrics.currentStreakWeeks, 2);
    });

    test('a week short of two sessions ends the streak; best remembers', () {
      final metrics = WorkoutCalendarMetrics(
        now: DateTime(2026, 6, 18),
        workouts: [
          // Three counting weeks: May 11, May 18, May 25.
          for (final day in [12, 14, 19, 21, 26, 28])
            _workout('may-$day', DateTime(2026, 5, day)),
          // Jun 1: one session only.
          _workout('gap', DateTime(2026, 6, 3)),
          // Jun 8 and Jun 15 count again.
          _workout('a', DateTime(2026, 6, 9)),
          _workout('b', DateTime(2026, 6, 11)),
          _workout('c', DateTime(2026, 6, 15)),
          _workout('d', DateTime(2026, 6, 17)),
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
