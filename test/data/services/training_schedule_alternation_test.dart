import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/data/services/training_schedule_service.dart';

/// Trains every session the Train tab offers, on the day it offers it, from
/// a Monday until [count] sessions are done, and returns them in order.
///
/// The session offered is picked the way the Train tab picks it: the first
/// day in the plan from today that trains and is not done yet. The weekly
/// count caps a week at [frequencyPerWeek] sessions, so a week is that many
/// sessions in a row.
List<TrainingSessionType> _trainAsOffered({
  required TrainingProgramType programType,
  required int frequencyPerWeek,
  required int count,
}) {
  final service = TrainingScheduleService();
  final start = DateTime(2026, 6, 15); // a Monday
  final completed = <DateTime, TrainingSessionType>{};
  DateTime? anchorDate;
  TrainingSessionType? anchorType;
  final first = service.trainingSequenceFor(programType).first;
  final trained = <TrainingSessionType>[];

  for (var offset = 0; trained.length < count && offset < count * 8; offset++) {
    final today = TrainingScheduleService.addDays(start, offset);
    final plan = service.buildWindow(
      programType: programType,
      frequencyPerWeek: frequencyPerWeek,
      currentStepIndex: 0,
      currentSessionType: anchorType ?? first,
      lastPlannedWorkoutAt: anchorDate,
      lastCompletedSessionType: anchorType,
      completedSessions: completed,
      daysBeforeToday: 0,
      daysAfterToday: 20,
      now: today.add(const Duration(hours: 9)),
    );
    final next = plan.days.firstWhere(
      (day) => !day.isRestDay && !day.isCompleted,
    );
    if (!next.isToday) continue;

    completed[today] = next.sessionType;
    anchorDate = today.add(const Duration(hours: 18));
    anchorType = next.sessionType;
    trained.add(next.sessionType);
  }
  return trained;
}

void main() {
  const push = TrainingSessionType.push;
  const pull = TrainingSessionType.pull;

  test('five days of push/pull starts the second week on the other workout',
      () {
    final sessions = _trainAsOffered(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: 5,
      count: 10,
    );

    expect(sessions.sublist(0, 5), const [push, pull, push, pull, push]);
    expect(sessions.sublist(5), const [pull, push, pull, push, pull]);
  });

  test('an uneven week of a split evens out over two weeks', () {
    for (final programType in const [
      TrainingProgramType.pushPull,
      TrainingProgramType.upperLower,
    ]) {
      final sequence = TrainingScheduleService().trainingSequenceFor(
        programType,
      );
      for (final frequency in const [1, 3, 5, 7]) {
        final sessions = _trainAsOffered(
          programType: programType,
          frequencyPerWeek: frequency,
          count: frequency * 2,
        );
        final reason = '$programType, $frequency days a week: $sessions';

        expect(sessions, hasLength(frequency * 2), reason: reason);
        expect(
          sessions.where((session) => session == sequence[0]).length,
          sessions.where((session) => session == sequence[1]).length,
          reason: reason,
        );
        for (var i = 1; i < sessions.length; i++) {
          expect(sessions[i], isNot(sessions[i - 1]), reason: reason);
        }
      }
    }
  });
}
