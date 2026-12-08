import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/workout_history_model.dart';
import 'package:forma_app/features/progress/insights_metrics.dart';

/// Three made-up exercises, so the counts do not move with the catalogue.
ExerciseMuscles? _muscles(String id) => switch (id) {
      'pull_up' => (
          primary: const ['Lats'],
          secondary: const ['Biceps', 'Forearms'],
        ),
      'row' => (
          primary: const ['Upper Back', 'Traps'],
          secondary: const ['Lats', 'Full Body'],
        ),
      'squat' => (
          primary: const ['Quadriceps', 'Glutes'],
          secondary: const ['Adductors'],
        ),
      _ => null,
    };

PastWorkout _workout(DateTime day, Map<String, int> setsByExercise) {
  return PastWorkout(
    id: 'w-${day.toIso8601String()}',
    title: 'Session',
    sessionType: 'full_body',
    startedAt: day,
    loggedAt: day.add(const Duration(minutes: 40)),
    exercises: [
      for (final entry in setsByExercise.entries)
        PastWorkoutExercise(
          exerciseId: entry.key,
          exerciseName: entry.key,
          setCount: entry.value,
          totalReps: entry.value * 8,
          totalTimedSeconds: 0,
          sets: const [],
        ),
    ],
  );
}

double _sets(List<MuscleSets> rows, InsightMuscle muscle) =>
    rows.firstWhere((row) => row.muscle == muscle).sets;

void main() {
  group('buildMuscleSets', () {
    test('a set is one for a primary muscle and half for a secondary', () {
      final rows = buildMuscleSets(
        workouts: [
          _workout(DateTime(2026, 12, 7), {'pull_up': 4}),
        ],
        from: DateTime(2026, 12, 2),
        to: DateTime(2026, 12, 8),
        musclesOf: _muscles,
      );

      expect(_sets(rows, InsightMuscle.lats), 4);
      expect(_sets(rows, InsightMuscle.biceps), 2);
      expect(_sets(rows, InsightMuscle.forearms), 2);
      expect(_sets(rows, InsightMuscle.chest), 0);
    });

    test('two names for one group count the set once', () {
      final rows = buildMuscleSets(
        workouts: [
          _workout(DateTime(2026, 12, 7), {'row': 3}),
        ],
        from: null,
        to: DateTime(2026, 12, 8),
        musclesOf: _muscles,
      );

      // Upper Back and Traps are the same group: 3 sets, not 6.
      expect(_sets(rows, InsightMuscle.upperBack), 3);
      expect(_sets(rows, InsightMuscle.lats), 1.5);
    });

    test('only the days from first to last, both included, count', () {
      final rows = buildMuscleSets(
        workouts: [
          _workout(DateTime(2026, 12, 1), {'squat': 5}),
          _workout(DateTime(2026, 12, 2), {'squat': 3}),
          _workout(DateTime(2026, 12, 8), {'squat': 2}),
          _workout(DateTime(2026, 12, 9), {'squat': 7}),
        ],
        from: DateTime(2026, 12, 2),
        to: DateTime(2026, 12, 8),
        musclesOf: _muscles,
      );

      expect(_sets(rows, InsightMuscle.quads), 5);
      expect(_sets(rows, InsightMuscle.glutes), 5);
    });

    test('every group is listed, most sets first, then in a fixed order', () {
      final rows = buildMuscleSets(
        workouts: [
          _workout(DateTime(2026, 12, 7), {'pull_up': 4, 'squat': 6}),
        ],
        from: null,
        to: DateTime(2026, 12, 8),
        musclesOf: _muscles,
      );

      expect(rows, hasLength(InsightMuscle.values.length));
      expect(
        rows.take(5).map((row) => row.muscle),
        [
          InsightMuscle.quads,
          InsightMuscle.glutes,
          InsightMuscle.lats,
          InsightMuscle.biceps,
          InsightMuscle.forearms,
        ],
      );
      // The top muscle is level 4, an untrained one level 0.
      expect(rows.first.level, 4);
      expect(rows.last.level, 0);
      expect(rows.last.sets, 0);
    });

    test('a half set rounds up in the table', () {
      const row = MuscleSets(
        muscle: InsightMuscle.lats,
        sets: 1.5,
        level: 1,
      );

      expect(row.shownSets, 2);
    });

    test('unknown exercises and nothing logged leave every group at 0', () {
      final rows = buildMuscleSets(
        workouts: [
          _workout(DateTime(2026, 12, 7), {'mystery': 4}),
        ],
        from: null,
        to: DateTime(2026, 12, 8),
        musclesOf: _muscles,
      );

      expect(rows.every((row) => row.sets == 0 && row.level == 0), isTrue);
    });
  });

  group('MuscleRange', () {
    final now = DateTime(2026, 12, 8, 21, 30);

    test('last 7 days is today and the six days before it', () {
      final range =
          const MuscleRange.preset(MuscleRangePreset.last7Days).resolve(now);

      expect(range.from, DateTime(2026, 12, 2));
      expect(range.to, DateTime(2026, 12, 8));
    });

    test('yesterday is one day; all time has no first day', () {
      final yesterday =
          const MuscleRange.preset(MuscleRangePreset.yesterday).resolve(now);
      final allTime =
          const MuscleRange.preset(MuscleRangePreset.allTime).resolve(now);

      expect(yesterday.from, DateTime(2026, 12, 7));
      expect(yesterday.to, DateTime(2026, 12, 7));
      expect(allTime.from, isNull);
      expect(allTime.to, DateTime(2026, 12, 8));
    });

    test('three months reaches back across the year end', () {
      final range = const MuscleRange.preset(MuscleRangePreset.last3Months)
          .resolve(DateTime(2027, 1, 15));

      expect(range.from, DateTime(2026, 10, 16));
      expect(range.to, DateTime(2027, 1, 15));
    });

    test('custom dates are put in order and survive a restart', () {
      final range = MuscleRange.custom(
        from: DateTime(2026, 12, 8),
        to: DateTime(2026, 9, 8),
      );

      expect(range.resolve(now).from, DateTime(2026, 9, 8));
      expect(range.resolve(now).to, DateTime(2026, 12, 8));
      expect(MuscleRange.decode(range.encode()), range);
    });

    test('a preset survives a restart; rubbish falls back to 7 days', () {
      const range = MuscleRange.preset(MuscleRangePreset.last6Months);

      expect(MuscleRange.decode(range.encode()), range);
      expect(MuscleRange.decode('nonsense'), MuscleRange.initial);
      expect(MuscleRange.decode(null), MuscleRange.initial);
    });
  });
}
