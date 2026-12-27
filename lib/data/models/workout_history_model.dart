class PastWorkout {
  final String id;
  final String title;
  final String sessionType;
  final DateTime startedAt;
  final DateTime loggedAt;
  final List<PastWorkoutExercise> exercises;
  final String scheduleSource;
  final DateTime? plannedDate;
  final int? plannedStepIndex;

  const PastWorkout({
    required this.id,
    required this.title,
    required this.sessionType,
    required this.startedAt,
    required this.loggedAt,
    required this.exercises,
    this.scheduleSource = 'planned',
    this.plannedDate,
    this.plannedStepIndex,
  });

  bool get affectsSchedule => scheduleSource != 'ad_hoc';

  int get totalSets =>
      exercises.fold(0, (sum, exercise) => sum + exercise.setCount);

  int get totalReps =>
      exercises.fold(0, (sum, exercise) => sum + exercise.totalReps);

  int get totalTimedSeconds => exercises.fold(
        0,
        (sum, exercise) => sum + exercise.totalTimedSeconds,
      );
}

class PastWorkoutExercise {
  final String exerciseId;
  final String exerciseName;
  final int setCount;
  final int totalReps;
  final int totalTimedSeconds;
  final List<PastWorkoutSet> sets;

  const PastWorkoutExercise({
    required this.exerciseId,
    required this.exerciseName,
    required this.setCount,
    required this.totalReps,
    required this.totalTimedSeconds,
    required this.sets,
  });

  bool get isTimed => totalTimedSeconds > 0 && totalReps == 0;
}

class PastWorkoutSet {
  final int number;
  final int value;
  final bool isTimed;

  /// External load on the set, in kilograms; 0 for bodyweight work.
  final double weightKg;

  /// Logged as done with poor form: part of the history, and not counted
  /// toward a target or a step's mastery.
  final bool poorForm;

  const PastWorkoutSet({
    required this.number,
    required this.value,
    required this.isTimed,
    this.weightKg = 0,
    this.poorForm = false,
  });
}
