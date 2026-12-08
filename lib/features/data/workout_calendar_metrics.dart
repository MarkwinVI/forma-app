import '../../data/models/workout_history_model.dart';
import '../../data/services/training_schedule_service.dart';

/// Calendar-shaped rollups over saved workouts: the week streak, the days a
/// month was trained, and per-day activity levels.
class WorkoutCalendarMetrics {
  final List<PastWorkout> workouts;
  final DateTime _now;

  WorkoutCalendarMetrics({
    required this.workouts,
    DateTime? now,
  }) : _now = now ?? DateTime.now();

  DateTime get now => _now;

  static DateTime dayOf(DateTime dateTime) =>
      DateTime(dateTime.year, dateTime.month, dateTime.day);

  /// Monday of the week containing [dateTime].
  static DateTime weekStartOf(DateTime dateTime) {
    final day = dayOf(dateTime);
    return TrainingScheduleService.addDays(day, 1 - day.weekday);
  }

  late final Map<DateTime, int> _sessionsPerWeek = () {
    final map = <DateTime, int>{};
    for (final workout in workouts) {
      final week = weekStartOf(workout.loggedAt);
      map[week] = (map[week] ?? 0) + 1;
    }
    return map;
  }();

  late final Map<DateTime, int> _setsPerDay = () {
    final map = <DateTime, int>{};
    for (final workout in workouts) {
      final day = dayOf(workout.loggedAt);
      map[day] = (map[day] ?? 0) + workout.totalSets;
    }
    return map;
  }();

  int get sessionsThisWeek => _sessionsPerWeek[weekStartOf(_now)] ?? 0;

  /// Sessions a week needs before it counts toward the streak.
  static const sessionsPerStreakWeek = 2;

  /// The shortest run that reads as a streak. One good week is a start, not
  /// a streak, so the number goes from 0 straight to 2.
  static const minStreakWeeks = 2;

  /// Consecutive weeks with at least [sessionsPerStreakWeek] sessions each,
  /// once [minStreakWeeks] of them follow one another; 0 before that.
  ///
  /// A week that has already reached its sessions extends the streak straight
  /// away; a week that has not reached them yet cannot break it until it is
  /// over.
  int get currentStreakWeeks {
    final week = weekStartOf(_now);
    final run = _counts(week)
        ? _runEndingAt(week)
        : _runEndingAt(TrainingScheduleService.addDays(week, -7));
    return run >= minStreakWeeks ? run : 0;
  }

  /// Longest streak so far, by the same rule as [currentStreakWeeks].
  int get bestStreakWeeks {
    if (_sessionsPerWeek.isEmpty) return 0;
    final weeks = _sessionsPerWeek.keys.toList()..sort();
    var best = 0;
    var run = 0;
    var cursor = weeks.first;
    final last = weekStartOf(_now);
    while (!cursor.isAfter(last)) {
      run = _counts(cursor) ? run + 1 : 0;
      if (run > best) best = run;
      cursor = TrainingScheduleService.addDays(cursor, 7);
    }
    return best >= minStreakWeeks ? best : 0;
  }

  bool _counts(DateTime weekStart) =>
      (_sessionsPerWeek[weekStart] ?? 0) >= sessionsPerStreakWeek;

  /// How many counting weeks run back from [weekStart], inclusive.
  int _runEndingAt(DateTime weekStart) {
    var week = weekStart;
    var streak = 0;
    while (_counts(week)) {
      streak++;
      week = TrainingScheduleService.addDays(week, -7);
    }
    return streak;
  }

  /// Sessions saved on or after [day].
  int sessionsSince(DateTime day) {
    final start = dayOf(day);
    return workouts
        .where((workout) => !workout.loggedAt.isBefore(start))
        .length;
  }

  List<PastWorkout> workoutsOnDay(DateTime day) {
    final target = dayOf(day);
    return workouts
        .where((workout) => dayOf(workout.loggedAt) == target)
        .toList();
  }

  /// Day numbers (1-based) in [month] with at least one saved session.
  Set<int> sessionDaysInMonth(DateTime month) => {
        for (final workout in workouts)
          if (workout.loggedAt.year == month.year &&
              workout.loggedAt.month == month.month)
            workout.loggedAt.day,
      };

  /// Activity level 0–4 for a day, scaled against the busiest logged day.
  int activityLevelForDay(DateTime day) {
    final sets = _setsPerDay[dayOf(day)] ?? 0;
    if (sets <= 0) return 0;
    final maxSets = _setsPerDay.values
        .fold<int>(0, (max, value) => value > max ? value : max);
    if (maxSets <= 0) return 0;
    final ratio = sets / maxSets;
    if (ratio > 0.85) return 4;
    if (ratio > 0.6) return 3;
    if (ratio > 0.35) return 2;
    return 1;
  }
}
