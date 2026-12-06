import '../../data/services/training_schedule_service.dart';

/// Where the week stands against the number of training days the program
/// asks for.
///
/// The program does not put sessions on days. It asks for a count — three
/// days a week, say — and the week is Monday to Sunday. Any day is a day to
/// train; the only thing that can fall short is the week, and a session
/// that was not reached simply stays next in line.
///
/// What is counted is days trained, not workouts: a second program workout
/// on a day already trained adds nothing to the week. And it is this week's
/// days only — a week that went past its count reads past it ("4 of 3"),
/// and nothing is carried into the next.
class WeeklyQuota {
  /// Training days the program asks for in a week; at least one.
  final int target;

  /// Days trained this week. It can pass [target]: a fourth day on a
  /// three-day program is four.
  final int done;

  /// The Monday this week starts on, at local midnight.
  final DateTime weekStart;

  /// Days left in the week, today included: 7 on Monday, 1 on Sunday.
  final int daysLeft;

  const WeeklyQuota({
    required this.target,
    required this.done,
    required this.weekStart,
    required this.daysLeft,
  });

  /// Days still to train to meet the count; never below zero.
  int get remaining => done >= target ? 0 : target - done;
  bool get isComplete => done >= target;

  /// The Monday of the week [date] falls in.
  static DateTime weekStartOf(DateTime date) => TrainingScheduleService.addDays(
        TrainingScheduleService.dateOnly(date),
        -(date.weekday - 1),
      );

  /// Counts the week [now] falls in.
  ///
  /// [sessionDates] are when program sessions were logged, in any order;
  /// several on one day are that one day, and only days of this week
  /// count.
  static WeeklyQuota resolve({
    required Iterable<DateTime> sessionDates,
    required int target,
    required DateTime now,
  }) {
    final goal = target < 1 ? 1 : target;
    final thisWeek = weekStartOf(now);

    final days = {
      for (final date in sessionDates)
        if (TrainingScheduleService.daysBetween(weekStartOf(date), thisWeek) ==
            0)
          TrainingScheduleService.dateOnly(date),
    };

    return WeeklyQuota(
      target: goal,
      done: days.length,
      weekStart: thisWeek,
      daysLeft: 8 - now.weekday,
    );
  }
}
