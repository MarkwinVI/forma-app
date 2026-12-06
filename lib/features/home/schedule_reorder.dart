import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/training_program_model.dart';
import '../../data/services/training_schedule_service.dart';

/// The next few days as the user rearranged them in the schedule: which
/// workout, or a day off, sits on which date.
///
/// It is a plan for those days and nothing more. It holds for as long as it
/// is followed and the program is the one it was made for; once a day goes
/// differently — a workout on a day it kept free, or a planned one not
/// trained — or the split or the number of training days changes, it is
/// simply no longer read, and the program's own rhythm takes over from what
/// was actually done.
class ScheduleReorder {
  /// The first date it covers, at local midnight.
  final DateTime from;

  /// What each consecutive day from [from] holds; rest for a day off.
  final List<TrainingSessionType> days;

  /// The program it was made for — see [signatureFor].
  final String signature;

  const ScheduleReorder({
    required this.from,
    required this.days,
    required this.signature,
  });

  /// The last date it covers.
  DateTime get until => TrainingScheduleService.addDays(from, days.length - 1);

  /// What identifies the program a reorder belongs to: its split, how many
  /// days a week it trains, and which days when the user chose them.
  /// Changing any of these rebuilds the schedule, so a reorder made before
  /// no longer applies.
  static String signatureFor({
    required TrainingProgramType programType,
    required int frequencyPerWeek,
    List<int>? dayMask,
  }) =>
      '${programType.dbValue}|$frequencyPerWeek|${dayMask?.join() ?? '-'}';

  /// What [date] holds, or null for a date it does not cover.
  TrainingSessionType? on(DateTime date) {
    final index = TrainingScheduleService.daysBetween(
      from,
      TrainingScheduleService.dateOnly(date),
    );
    return index < 0 || index >= days.length ? null : days[index];
  }

  /// Whether the plan is still the one to read on [today].
  ///
  /// [trainedDays] are the dates a program workout was logged on. Every day
  /// of the plan already past must have gone as planned, and today must not
  /// have been trained if the plan kept it free; a plan whose last day is
  /// behind us has run its course.
  bool holds({
    required String signature,
    required Set<DateTime> trainedDays,
    required DateTime today,
  }) {
    if (signature != this.signature) return false;
    final day = TrainingScheduleService.dateOnly(today);
    if (day.isAfter(until)) return false;

    for (var i = 0; i < days.length; i++) {
      final date = TrainingScheduleService.addDays(from, i);
      if (date.isAfter(day)) break;
      final planned = days[i] != TrainingSessionType.rest;
      final trained = trainedDays.contains(date);
      if (date.isBefore(day) ? planned != trained : trained && !planned) {
        return false;
      }
    }
    return true;
  }

  /// The last workout it plans, with its date — what the days after the
  /// plan follow on from. Null for a plan of days off only.
  (DateTime, TrainingSessionType)? get lastWorkout {
    for (var i = days.length - 1; i >= 0; i--) {
      if (days[i] != TrainingSessionType.rest) {
        return (TrainingScheduleService.addDays(from, i), days[i]);
      }
    }
    return null;
  }

  /// Every workout it plans, by date.
  Map<DateTime, TrainingSessionType> get workouts => {
        for (var i = 0; i < days.length; i++)
          if (days[i] != TrainingSessionType.rest)
            TrainingScheduleService.addDays(from, i): days[i],
      };

  Map<String, dynamic> toJson() => {
        'from': '${from.year.toString().padLeft(4, '0')}-'
            '${from.month.toString().padLeft(2, '0')}-'
            '${from.day.toString().padLeft(2, '0')}',
        'days': [for (final day in days) day.dbValue],
        'signature': signature,
      };

  /// Null for anything that is not a reorder — a stored value from a
  /// version that wrote it differently is dropped, not trusted.
  static ScheduleReorder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final from = DateTime.tryParse('${raw['from']}');
    final days = raw['days'];
    final signature = raw['signature'];
    if (from == null || days is! List || days.isEmpty || signature is! String) {
      return null;
    }
    return ScheduleReorder(
      from: TrainingScheduleService.dateOnly(from),
      days: [
        for (final day in days) TrainingSessionTypeX.fromDbValue('$day'),
      ],
      signature: signature,
    );
  }
}

/// Where a reorder is kept: on the device, per account. It is a few days'
/// plan, read only by the Train tab, so it does not travel with the
/// program.
class ScheduleReorderStore {
  static String _key(String userId) => 'schedule_reorder_v1_$userId';

  Future<ScheduleReorder?> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId));
    if (raw == null) return null;
    try {
      return ScheduleReorder.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String userId, ScheduleReorder reorder) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(userId), jsonEncode(reorder.toJson()));
  }

  Future<void> clear(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }
}
