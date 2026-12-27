import '../../data/models/exercise_model.dart';
import '../../data/models/training_program_model.dart';
import '../../data/services/training_schedule_service.dart';

/// Whether each kind of movement in the weekly program is trained too
/// little, in range, or too much.
///
/// What is counted is exercises per week per movement, as the program is
/// planned: an exercise counts once every time its workout runs. A split
/// takes turns across week boundaries (five days of push/pull is three
/// pushes one week and two the next), so the count is the average of two
/// weeks, which is where every split evens out.

/// The seven movements a week is judged on, in the order they are listed.
/// Skill work and the library's isolation/carry work (`other`) are not
/// patterns a week can be short of, so they are left out.
const List<ExerciseCategory> kBalanceMovements = [
  ExerciseCategory.horizontalPush,
  ExerciseCategory.verticalPush,
  ExerciseCategory.horizontalPull,
  ExerciseCategory.verticalPull,
  ExerciseCategory.squat,
  ExerciseCategory.hinge,
  ExerciseCategory.core,
];

/// Fewer than this many times a week is too little.
const double kBalanceFloor = 2;

/// More than this many times a week is too much — for everything but core,
/// which has no ceiling.
const double kBalanceCeiling = 5;

/// The fewest movements off in the same direction before the program itself
/// (its split or its number of days) is the thing to change.
const int kBalanceProgramLevelThreshold = 4;

/// Where an exercise in a workout comes from.
enum BalanceExerciseSource { skillTree, accessory }

enum MovementBalanceStatus { tooLittle, inRange, tooMuch }

/// One exercise of a workout, as the count needs it.
class BalanceExerciseInput {
  final String name;
  final ExerciseCategory category;
  final BalanceExerciseSource source;

  const BalanceExerciseInput({
    required this.name,
    required this.category,
    required this.source,
  });
}

/// One workout of the program: its type and what is in it.
class BalanceWorkoutInput {
  final TrainingSessionType sessionType;
  final List<BalanceExerciseInput> exercises;

  const BalanceWorkoutInput({
    required this.sessionType,
    required this.exercises,
  });
}

/// An exercise that counts toward a movement, and how often a week it runs.
class BalanceExercise {
  final String name;
  final double timesPerWeek;

  /// The fewest and the most times it comes up in a week. They differ only
  /// where a split's turns leave one week a workout short of the next.
  final int minPerWeek;
  final int maxPerWeek;
  final BalanceExerciseSource source;

  /// The workouts it is in, in the order the split runs them.
  final List<TrainingSessionType> sessionTypes;

  const BalanceExercise({
    required this.name,
    required this.timesPerWeek,
    required this.minPerWeek,
    required this.maxPerWeek,
    required this.source,
    required this.sessionTypes,
  });
}

/// One movement's week.
class MovementBalance {
  final ExerciseCategory category;

  /// Exercises a week, averaged over two weeks.
  final double timesPerWeek;

  /// The fewest and the most exercises in a week; see
  /// [BalanceExercise.minPerWeek].
  final int minPerWeek;
  final int maxPerWeek;
  final MovementBalanceStatus status;

  /// What adds up to [timesPerWeek], in program order. The same exercise in
  /// both workouts of a split is one entry.
  final List<BalanceExercise> exercises;

  const MovementBalance({
    required this.category,
    required this.timesPerWeek,
    required this.minPerWeek,
    required this.maxPerWeek,
    required this.status,
    required this.exercises,
  });

  bool get isOff => status != MovementBalanceStatus.inRange;
}

/// Changes to the program itself, any one of which would put every
/// movement in range.
class ProgramBalanceSuggestion {
  /// Other splits that fix it at the current number of days.
  final List<TrainingProgramType> splits;

  /// Other numbers of days a week that fix it on the current split,
  /// nearest first.
  final List<int> frequencies;

  const ProgramBalanceSuggestion({
    required this.splits,
    required this.frequencies,
  });
}

class ProgramBalance {
  final TrainingProgramType programType;
  final int frequencyPerWeek;

  /// All seven movements, in [kBalanceMovements] order.
  final List<MovementBalance> movements;

  /// Set only when [kBalanceProgramLevelThreshold] or more movements are
  /// off in the same direction and a change of split or days fixes all
  /// seven.
  final ProgramBalanceSuggestion? suggestion;

  const ProgramBalance({
    required this.programType,
    required this.frequencyPerWeek,
    required this.movements,
    required this.suggestion,
  });

  /// Every movement is in range.
  bool get isBalanced => movements.every((movement) => !movement.isOff);

  /// The movements with the ones that are off first; otherwise in
  /// [kBalanceMovements] order.
  List<MovementBalance> get movementsOffFirst => [
        ...movements.where((movement) => movement.isOff),
        ...movements.where((movement) => !movement.isOff),
      ];

  MovementBalance movement(ExerciseCategory category) =>
      movements.firstWhere((movement) => movement.category == category);

  /// The loose push/pull check: every movement is in range, yet pushing is
  /// at least double pulling. Not part of the verdict.
  bool get pushOutweighsPull {
    if (!isBalanced) return false;
    final push = movement(ExerciseCategory.horizontalPush).timesPerWeek +
        movement(ExerciseCategory.verticalPush).timesPerWeek;
    final pull = movement(ExerciseCategory.horizontalPull).timesPerWeek +
        movement(ExerciseCategory.verticalPull).timesPerWeek;
    return push >= 2 * pull;
  }

  /// Where [timesPerWeek] of [category] falls against the range.
  static MovementBalanceStatus statusFor(
    ExerciseCategory category,
    double timesPerWeek,
  ) {
    if (timesPerWeek < kBalanceFloor) return MovementBalanceStatus.tooLittle;
    if (category != ExerciseCategory.core && timesPerWeek > kBalanceCeiling) {
      return MovementBalanceStatus.tooMuch;
    }
    return MovementBalanceStatus.inRange;
  }

  /// How often a week a workout of [sessionType] runs, averaged over two
  /// weeks. The schedule deals a split's workouts out in strict turn and
  /// carries the turn across the week boundary, so each one gets an equal
  /// share of the days: all of them on Full Body, half on a two-workout
  /// split. A type the split never runs gets none.
  static double runsPerWeek({
    required TrainingProgramType programType,
    required int frequencyPerWeek,
    required TrainingSessionType sessionType,
  }) {
    final sequence = TrainingScheduleService().trainingSequenceFor(programType);
    final turns = sequence.where((type) => type == sessionType).length;
    return frequencyPerWeek * turns / sequence.length;
  }

  /// How often a workout of [sessionType] runs in each week of one full
  /// turn of the split: five days of push/pull is `[3, 2]` for push and
  /// `[2, 3]` for pull. Full Body has the one week.
  static List<int> weeklyRuns({
    required TrainingProgramType programType,
    required int frequencyPerWeek,
    required TrainingSessionType sessionType,
  }) {
    final sequence = TrainingScheduleService().trainingSequenceFor(programType);
    return [
      for (var week = 0; week < sequence.length; week++)
        [
          for (var day = 0; day < frequencyPerWeek; day++)
            sequence[(week * frequencyPerWeek + day) % sequence.length],
        ].where((type) => type == sessionType).length,
    ];
  }

  static int _least(List<int> weeks) =>
      weeks.isEmpty ? 0 : weeks.reduce((a, b) => a < b ? a : b);

  static int _most(List<int> weeks) =>
      weeks.isEmpty ? 0 : weeks.reduce((a, b) => a > b ? a : b);

  factory ProgramBalance.compute({
    required TrainingProgramType programType,
    required int frequencyPerWeek,
    required List<BalanceWorkoutInput> workouts,
  }) {
    final totals = <ExerciseCategory, double>{};
    final totalWeeks = <ExerciseCategory, List<int>>{};
    final contributors = <ExerciseCategory, List<BalanceExercise>>{};
    // Each contributor's count week by week, beside it in [contributors].
    final contributorWeeks = <ExerciseCategory, List<List<int>>>{};

    List<int> added(List<int>? a, List<int> b) =>
        a == null ? b : [for (var i = 0; i < b.length; i++) a[i] + b[i]];

    for (final workout in workouts) {
      final runs = runsPerWeek(
        programType: programType,
        frequencyPerWeek: frequencyPerWeek,
        sessionType: workout.sessionType,
      );
      if (runs <= 0) continue;
      final weeks = weeklyRuns(
        programType: programType,
        frequencyPerWeek: frequencyPerWeek,
        sessionType: workout.sessionType,
      );
      for (final exercise in workout.exercises) {
        final category = exercise.category;
        if (!kBalanceMovements.contains(category)) continue;
        totals[category] = (totals[category] ?? 0) + runs;
        totalWeeks[category] = added(totalWeeks[category], weeks);
        final list = contributors.putIfAbsent(category, () => []);
        final listWeeks = contributorWeeks.putIfAbsent(category, () => []);
        final index = list.indexWhere(
          (existing) =>
              existing.name == exercise.name &&
              existing.source == exercise.source,
        );
        final exerciseWeeks =
            index < 0 ? weeks : added(listWeeks[index], weeks);
        final entry = BalanceExercise(
          name: exercise.name,
          timesPerWeek: (index < 0 ? 0 : list[index].timesPerWeek) + runs,
          minPerWeek: _least(exerciseWeeks),
          maxPerWeek: _most(exerciseWeeks),
          source: exercise.source,
          sessionTypes: [
            if (index >= 0) ...list[index].sessionTypes,
            if (index < 0 ||
                !list[index].sessionTypes.contains(workout.sessionType))
              workout.sessionType,
          ],
        );
        if (index < 0) {
          list.add(entry);
          listWeeks.add(exerciseWeeks);
        } else {
          list[index] = entry;
          listWeeks[index] = exerciseWeeks;
        }
      }
    }

    final movements = [
      for (final category in kBalanceMovements)
        MovementBalance(
          category: category,
          timesPerWeek: totals[category] ?? 0,
          minPerWeek: _least(totalWeeks[category] ?? const []),
          maxPerWeek: _most(totalWeeks[category] ?? const []),
          status: statusFor(category, totals[category] ?? 0),
          exercises: List.unmodifiable(contributors[category] ?? const []),
        ),
    ];

    return ProgramBalance(
      programType: programType,
      frequencyPerWeek: frequencyPerWeek,
      movements: List.unmodifiable(movements),
      suggestion: _suggestionFor(
        programType: programType,
        frequencyPerWeek: frequencyPerWeek,
        movements: movements,
      ),
    );
  }

  static ProgramBalanceSuggestion? _suggestionFor({
    required TrainingProgramType programType,
    required int frequencyPerWeek,
    required List<MovementBalance> movements,
  }) {
    int count(MovementBalanceStatus status) =>
        movements.where((movement) => movement.status == status).length;
    if (count(MovementBalanceStatus.tooLittle) <
            kBalanceProgramLevelThreshold &&
        count(MovementBalanceStatus.tooMuch) < kBalanceProgramLevelThreshold) {
      return null;
    }

    bool allInRange(double Function(MovementBalance movement) timesPerWeek) =>
        movements.every(
          (movement) =>
              statusFor(movement.category, timesPerWeek(movement)) ==
              MovementBalanceStatus.inRange,
        );

    // (a) Another split on the same days. Changing the split rebuilds the
    // workouts from that split's defaults, so what the new week would hold
    // is not known here. This is an approximation: it assumes every exercise
    // in the program today is kept and runs as often as a workout of the new
    // split does — every training day on Full Body, every other one on a
    // two-workout split.
    final splits = <TrainingProgramType>[];
    for (final candidate in TrainingProgramType.values) {
      if (candidate == programType) continue;
      final runs = frequencyPerWeek /
          TrainingScheduleService().trainingSequenceFor(candidate).length;
      if (allInRange((movement) => movement.exercises.length * runs)) {
        splits.add(candidate);
      }
    }

    // (b) The same split on up to two days more or fewer. The workouts stay
    // as they are, so every count scales with the days: exact.
    final frequencies = <int>[];
    if (frequencyPerWeek > 0) {
      for (final step in const [1, -1, 2, -2]) {
        final candidate = frequencyPerWeek + step;
        if (candidate < 1 || candidate > 7) continue;
        if (allInRange(
          (movement) => movement.timesPerWeek * candidate / frequencyPerWeek,
        )) {
          frequencies.add(candidate);
        }
      }
    }

    if (splits.isEmpty && frequencies.isEmpty) return null;
    return ProgramBalanceSuggestion(
      splits: List.unmodifiable(splits),
      frequencies: List.unmodifiable(frequencies),
    );
  }
}

/// A count as it is shown: whole numbers bare, halves as "2.5".
String formatBalanceCount(double timesPerWeek) {
  if (timesPerWeek == timesPerWeek.roundToDouble()) {
    return timesPerWeek.round().toString();
  }
  return timesPerWeek.toStringAsFixed(1);
}

/// A week's count as it is shown: "3", or "2–3" where the weeks differ.
String formatBalanceRange(int minPerWeek, int maxPerWeek) =>
    minPerWeek == maxPerWeek ? '$minPerWeek' : '$minPerWeek–$maxPerWeek';

/// The program-level suggestion as copy, or null when there is none.
///
/// Where a nearby number of days fixes the week, the sentence is the rule
/// this split breaks: the days it needs, or the days it works with. If
/// another split fixes it too, a second sentence offers it as the way to
/// keep today's days. Where only another split fixes it, the sentence says
/// what is wrong with the week instead.
String? programBalanceSuggestionSentence(ProgramBalance balance) {
  final suggestion = balance.suggestion;
  if (suggestion == null) return null;

  String daysOf(int count) => count == 1 ? '1 day' : '$count days';
  String trainingDaysOf(int count) =>
      count == 1 ? '1 training day' : '$count training days';
  int off(MovementBalanceStatus status) =>
      balance.movements.where((m) => m.status == status).length;

  final label = balance.programType.label;
  final days = balance.frequencyPerWeek;
  final tooLittle = off(MovementBalanceStatus.tooLittle);
  final tooMuch = off(MovementBalanceStatus.tooMuch);
  final splits = suggestion.splits.map((split) => split.label).join(' or ');

  // The nearest count that fixes it comes first in the list.
  final frequency =
      suggestion.frequencies.isEmpty ? null : suggestion.frequencies.first;

  if (frequency == null) {
    // No number of days fixes a week that is both too light and too
    // heavy, so this is where that week lands: it names both. Otherwise
    // the side with more movements off is named, too little on a tie.
    final wrong = tooLittle > 0 && tooMuch > 0
        ? 'are trained too often and others not often enough'
        : tooLittle >= tooMuch
            ? "aren't trained often enough"
            : 'are trained too often';
    return 'With $label and ${trainingDaysOf(days)} a week, some movements '
        '$wrong. Try $splits instead.';
  }

  // "At least" and "up to" promise a range. They are said only when the
  // next count the same way fits as well; otherwise the one count that
  // fits is named on its own.
  bool fits(int count) =>
      count >= 1 &&
      count <= 7 &&
      balance.movements.every(
        (movement) =>
            ProgramBalance.statusFor(
              movement.category,
              movement.timesPerWeek * count / days,
            ) ==
            MovementBalanceStatus.inRange,
      );
  final more = frequency > days;
  final next = more ? frequency + 1 : frequency - 1;
  final ranged = next < 1 || next > 7 || fits(next);

  final rule = !ranged
      ? 'Your $label split fits ${trainingDaysOf(frequency)} a week'
      : more
          ? 'Your $label split needs at least ${trainingDaysOf(frequency)} '
              'a week'
          : 'Your $label split works best with up to '
              '${trainingDaysOf(frequency)} a week';

  if (splits.isNotEmpty) {
    return '$rule. To keep training ${daysOf(days)} a week, try $splits.';
  }
  // With no split to point at, the rule carries its own reason.
  if (!ranged) return '$rule.';
  return more
      ? '$rule to train each movement often enough.'
      : '$rule to avoid training some movements too often.';
}
