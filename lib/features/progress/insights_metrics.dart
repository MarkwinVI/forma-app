import '../../data/catalog/exercise_catalog.dart';
import '../../data/models/workout_history_model.dart';

/// The muscle groups Insights counts sets for, in no particular order — the
/// table sorts them by sets.
enum InsightMuscle {
  lats('Lats'),
  shoulders('Shoulders'),
  chest('Chest'),
  abdominals('Abdominals'),
  biceps('Biceps'),
  triceps('Triceps'),
  upperBack('Upper back'),
  forearms('Forearms'),
  quads('Quads'),
  glutes('Glutes'),
  lowerBack('Lower back'),
  hamstrings('Hamstrings'),
  calves('Calves');

  final String label;

  const InsightMuscle(this.label);

  /// The group a catalogue muscle name counts toward, or null for the names
  /// that are not one place on the body (Full Body, Cardio, Other) or that
  /// the map has no region for (Adductors, Abductors, Neck).
  static InsightMuscle? fromCatalogName(String name) => switch (name) {
        'Lats' => lats,
        'Shoulders' => shoulders,
        'Chest' => chest,
        'Abdominals' => abdominals,
        'Biceps' => biceps,
        'Triceps' => triceps,
        'Upper Back' || 'Traps' => upperBack,
        'Forearms' => forearms,
        'Quadriceps' => quads,
        'Glutes' => glutes,
        'Lower Back' => lowerBack,
        'Hamstrings' => hamstrings,
        'Calves' => calves,
        _ => null,
      };
}

/// What an exercise works: the muscles it is for, and the ones that help.
typedef ExerciseMuscles = ({List<String> primary, List<String> secondary});

/// Looks an exercise's muscles up by id; null when the id is unknown.
typedef ExerciseMusclesLookup = ExerciseMuscles? Function(String exerciseId);

ExerciseMuscles? _catalogMuscles(String exerciseId) {
  final exercise = ExerciseCatalog.findById(exerciseId);
  if (exercise == null) return null;
  return (
    primary: exercise.primaryMuscles,
    secondary: exercise.secondaryMuscles,
  );
}

/// One muscle group's sets over a period.
class MuscleSets {
  final InsightMuscle muscle;

  /// A set counts once for each primary muscle and half for each secondary
  /// one, so this can end in .5.
  final double sets;

  /// 0 for no sets, then 1–3: against the most-worked muscle of a period,
  /// or on the fixed steps of [workoutMuscleLevel] for one workout.
  final int level;

  const MuscleSets({
    required this.muscle,
    required this.sets,
    required this.level,
  });

  /// The whole number the table shows; a half rounds up.
  int get shownSets => (sets + 0.5).floor();

  /// The count as one workout's table says it, halves kept: "2.5 sets",
  /// "1 set". The colour there is read off the same number, so the two
  /// have to agree.
  String get exactSetsLabel {
    final whole = sets == sets.roundToDouble();
    final count = whole ? sets.round().toString() : sets.toStringAsFixed(1);
    return sets == 1 ? '1 set' : '$count sets';
  }
}

/// Sets per muscle group for the workouts logged from [from] to [to], both
/// days included; a null [from] reaches back to the first workout. Every
/// group is returned, most sets first, the untrained ones last in enum
/// order.
List<MuscleSets> buildMuscleSets({
  required List<PastWorkout> workouts,
  required DateTime? from,
  required DateTime to,
  ExerciseMusclesLookup musclesOf = _catalogMuscles,
}) {
  final first = from == null ? null : _dateOnly(from);
  final last = _dateOnly(to);
  final totals = <InsightMuscle, double>{};

  for (final workout in workouts) {
    final day = _dateOnly(workout.loggedAt);
    if (day.isAfter(last)) continue;
    if (first != null && day.isBefore(first)) continue;
    for (final exercise in workout.exercises) {
      final sets = exercise.setCount;
      if (sets <= 0) continue;
      final muscles = musclesOf(exercise.exerciseId);
      if (muscles == null) continue;
      _muscleWeights(muscles).forEach((muscle, weight) {
        totals[muscle] = (totals[muscle] ?? 0) + sets * weight;
      });
    }
  }

  final most = totals.values.fold<double>(0, (a, b) => b > a ? b : a);
  final rows = [
    for (final muscle in InsightMuscle.values)
      MuscleSets(
        muscle: muscle,
        sets: totals[muscle] ?? 0,
        level: _level(totals[muscle] ?? 0, most),
      ),
  ];
  // Stable for ties: List.sort is not, so the enum order breaks them.
  rows.sort((a, b) {
    final bySets = b.sets.compareTo(a.sets);
    return bySets != 0 ? bySets : a.muscle.index.compareTo(b.muscle.index);
  });
  return rows;
}

/// What one set of an exercise counts toward each group: 1 for a muscle the
/// exercise is for, 0.5 for one that helps. A group named twice by one
/// exercise (Upper Back and Traps, or the same group as primary and
/// secondary) is counted once, at its higher weight.
Map<InsightMuscle, double> _muscleWeights(ExerciseMuscles muscles) {
  final weights = <InsightMuscle, double>{};
  for (final name in muscles.secondary) {
    final muscle = InsightMuscle.fromCatalogName(name);
    if (muscle != null) weights[muscle] = 0.5;
  }
  for (final name in muscles.primary) {
    final muscle = InsightMuscle.fromCatalogName(name);
    if (muscle != null) weights[muscle] = 1;
  }
  return weights;
}

/// A period's level: thirds of the most-worked muscle's sets.
int _level(double sets, double most) {
  if (sets <= 0 || most <= 0) return 0;
  final ratio = sets / most;
  if (ratio > 2 / 3) return 3;
  if (ratio > 1 / 3) return 2;
  return 1;
}

/// One workout's level, on fixed steps so the map only ever fills in as
/// sets are ticked: under a set (a muscle that has only helped), one or two
/// sets, then three and up.
int workoutMuscleLevel(double sets) {
  if (sets <= 0) return 0;
  if (sets < 1) return 1;
  if (sets < 3) return 2;
  return 3;
}

/// Sets per muscle group for a workout in progress, from the sets ticked so
/// far on each exercise ([doneSets], by exercise id). Every group is
/// returned, most sets first, the untouched ones last in enum order.
List<MuscleSets> buildWorkoutMuscleSets({
  required Map<String, int> doneSets,
  required ExerciseMusclesLookup musclesOf,
}) {
  final totals = <InsightMuscle, double>{};
  doneSets.forEach((exerciseId, sets) {
    if (sets <= 0) return;
    final muscles = musclesOf(exerciseId);
    if (muscles == null) return;
    _muscleWeights(muscles).forEach((muscle, weight) {
      totals[muscle] = (totals[muscle] ?? 0) + sets * weight;
    });
  });

  final rows = [
    for (final muscle in InsightMuscle.values)
      MuscleSets(
        muscle: muscle,
        sets: totals[muscle] ?? 0,
        level: workoutMuscleLevel(totals[muscle] ?? 0),
      ),
  ];
  rows.sort((a, b) {
    final bySets = b.sets.compareTo(a.sets);
    return bySets != 0 ? bySets : a.muscle.index.compareTo(b.muscle.index);
  });
  return rows;
}

/// The periods Muscles worked can show. The first three are one tap; the
/// rest sit behind More.
enum MuscleRangePreset {
  last7Days('7 days', 'Last 7 days'),
  last14Days('14 days', 'Last 14 days'),
  last30Days('30 days', 'Last 30 days'),
  today('Today', 'Today'),
  yesterday('Yesterday', 'Yesterday'),
  last3Days('3 days', 'Last 3 days'),
  last3Months('3 months', 'Last 3 months'),
  last6Months('6 months', 'Last 6 months'),
  last12Months('12 months', 'Last 12 months'),
  allTime('All time', 'All time');

  /// As it reads inside the segmented control.
  final String shortLabel;

  /// As it reads in the More sheet.
  final String label;

  const MuscleRangePreset(this.shortLabel, this.label);

  /// The presets that are segments of their own.
  static const quick = [last7Days, last14Days, last30Days];

  /// The presets listed in the More sheet, in order.
  static const more = [
    today,
    yesterday,
    last3Days,
    last3Months,
    last6Months,
    last12Months,
    allTime,
  ];
}

/// The period Muscles worked is showing: a preset, or two dates of the
/// user's own.
class MuscleRange {
  final MuscleRangePreset? preset;
  final DateTime? customFrom;
  final DateTime? customTo;

  const MuscleRange.preset(MuscleRangePreset this.preset)
      : customFrom = null,
        customTo = null;

  MuscleRange.custom({required DateTime from, required DateTime to})
      : preset = null,
        customFrom = _dateOnly(from.isAfter(to) ? to : from),
        customTo = _dateOnly(from.isAfter(to) ? from : to);

  static const initial = MuscleRange.preset(MuscleRangePreset.last7Days);

  bool get isQuick => MuscleRangePreset.quick.contains(preset);

  /// First and last day of the period as of [now]; a null `from` is all
  /// time. "Last N days" ends today and starts N − 1 days before it.
  ({DateTime? from, DateTime to}) resolve(DateTime now) {
    final today = _dateOnly(now);
    DateTime daysBack(int days) =>
        DateTime(today.year, today.month, today.day - days);
    DateTime monthsBack(int months) =>
        DateTime(today.year, today.month - months, today.day + 1);
    return switch (preset) {
      null => (from: customFrom, to: customTo!),
      MuscleRangePreset.today => (from: today, to: today),
      MuscleRangePreset.yesterday => (from: daysBack(1), to: daysBack(1)),
      MuscleRangePreset.last3Days => (from: daysBack(2), to: today),
      MuscleRangePreset.last7Days => (from: daysBack(6), to: today),
      MuscleRangePreset.last14Days => (from: daysBack(13), to: today),
      MuscleRangePreset.last30Days => (from: daysBack(29), to: today),
      MuscleRangePreset.last3Months => (from: monthsBack(3), to: today),
      MuscleRangePreset.last6Months => (from: monthsBack(6), to: today),
      MuscleRangePreset.last12Months => (from: monthsBack(12), to: today),
      MuscleRangePreset.allTime => (from: null, to: today),
    };
  }

  /// What survives a restart: the preset's name, or the two dates.
  String encode() {
    final preset = this.preset;
    if (preset != null) return preset.name;
    return '${customFrom!.toIso8601String()}|${customTo!.toIso8601String()}';
  }

  /// Reads [encode] back; anything unreadable is the default period.
  static MuscleRange decode(String? stored) {
    if (stored == null || stored.isEmpty) return initial;
    for (final preset in MuscleRangePreset.values) {
      if (preset.name == stored) return MuscleRange.preset(preset);
    }
    final parts = stored.split('|');
    if (parts.length == 2) {
      final from = DateTime.tryParse(parts[0]);
      final to = DateTime.tryParse(parts[1]);
      if (from != null && to != null) {
        return MuscleRange.custom(from: from, to: to);
      }
    }
    return initial;
  }

  @override
  bool operator ==(Object other) =>
      other is MuscleRange &&
      other.preset == preset &&
      other.customFrom == customFrom &&
      other.customTo == customTo;

  @override
  int get hashCode => Object.hash(preset, customFrom, customTo);
}

DateTime _dateOnly(DateTime dateTime) =>
    DateTime(dateTime.year, dateTime.month, dateTime.day);
