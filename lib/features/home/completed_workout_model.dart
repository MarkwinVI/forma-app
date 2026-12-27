import '../../data/models/exercise_model.dart';
import '../../data/models/training_program_model.dart';

class CompletedWorkout {
  final String sessionLabel;
  final TrainingSessionType sessionType;
  final DateTime startedAt;
  final DateTime finishedAt;
  final List<CompletedWorkoutExercise> exercises;
  final DateTime? plannedDate;
  final int? plannedStepIndex;
  final bool affectsSchedule;

  /// Id minted when the session began, so the analytics start and finish
  /// events describe the same workout. The saved session's database id does
  /// not exist until the finish screen writes it.
  final String? analyticsId;

  const CompletedWorkout({
    required this.sessionLabel,
    required this.sessionType,
    required this.startedAt,
    required this.finishedAt,
    required this.exercises,
    this.plannedDate,
    this.plannedStepIndex,
    this.affectsSchedule = true,
    this.analyticsId,
  });

  String get historyTitle {
    switch (sessionType) {
      case TrainingSessionType.fullBody:
        return 'Full Body';
      case TrainingSessionType.push:
        return 'Push';
      case TrainingSessionType.pull:
        return 'Pull';
      case TrainingSessionType.upper:
        return 'Upper';
      case TrainingSessionType.lower:
        return 'Lower';
      case TrainingSessionType.rest:
        return 'Rest';
    }
  }

  Duration get totalDuration => finishedAt.difference(startedAt);

  int get totalSets =>
      exercises.fold(0, (sum, exercise) => sum + exercise.sets.length);

  int get totalReps =>
      exercises.fold(0, (sum, exercise) => sum + exercise.totalReps);

  int get totalTimedSeconds => exercises.fold(
        0,
        (sum, exercise) => sum + exercise.totalTimedSeconds,
      );
}

class CompletedWorkoutExercise {
  final TrainingRecommendationItem item;
  final List<CompletedWorkoutSet> sets;

  /// Prescribed target shown to the user when the session started: set count
  /// and per-set value (reps, or seconds when timed). Captured here so the
  /// saved log records the goal the user was actually working toward.
  final int? targetSets;
  final int? targetValue;

  const CompletedWorkoutExercise({
    required this.item,
    required this.sets,
    this.targetSets,
    this.targetValue,
  });

  Exercise get exercise => item.exercise;
  ExerciseStatus get status => item.status;
  TrainingTrack get track => item.track;

  bool get isTimed => sets.any((set) => set.isTimed);

  int get totalReps =>
      sets.where((set) => !set.isTimed).fold(0, (sum, set) => sum + set.value);

  int get totalTimedSeconds =>
      sets.where((set) => set.isTimed).fold(0, (sum, set) => sum + set.value);

  /// The sets progression is judged on: every logged set but the ones marked
  /// as poor form. A target moves on these alone, so 3 × 8 done well still
  /// counts when a rough fourth set follows it, and a target reached only
  /// with the help of a rough set does not.
  List<CompletedWorkoutSet> get progressionSets =>
      goodFormSets(sets).toList();

  /// Reps (or seconds) across [progressionSets].
  int get progressionVolume =>
      progressionSets.fold(0, (sum, set) => sum + set.value);

  /// The best single set a personal best is judged on: the highest value
  /// among [progressionSets], 0 when every set was poor form.
  int get bestSetValue => progressionSets.fold(
        0,
        (best, set) => set.value > best ? set.value : best,
      );

  static Iterable<CompletedWorkoutSet> goodFormSets(
    Iterable<CompletedWorkoutSet> sets,
  ) =>
      sets.where((set) => !set.poorForm);
}

class CompletedWorkoutSet {
  final int number;
  final int value;
  final bool isTimed;

  /// Load the set was performed with, on a reps-and-weight lift. 0 everywhere
  /// else, which is what the log has always stored for them.
  final double weightKg;

  /// Marked as done with poor form: saved with the workout, but not counted
  /// toward progression.
  final bool poorForm;

  const CompletedWorkoutSet({
    required this.number,
    required this.value,
    required this.isTimed,
    this.weightKg = 0,
    this.poorForm = false,
  });
}
