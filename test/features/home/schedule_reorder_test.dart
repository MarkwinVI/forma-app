import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/data/services/training_schedule_service.dart';
import 'package:forma_app/features/home/schedule_reorder.dart';

void main() {
  const fb = TrainingSessionType.fullBody;
  const rest = TrainingSessionType.rest;
  // Wednesday 9 December 2026 is the day the list was rearranged.
  final wednesday = DateTime(2026, 12, 9);
  DateTime day(int offset) =>
      TrainingScheduleService.addDays(wednesday, offset);

  final signature = ScheduleReorder.signatureFor(
    programType: TrainingProgramType.fullBody,
    frequencyPerWeek: 3,
  );

  // Wed workout, Thu and Fri off, Sat workout, Sun off, Mon workout, Tue off.
  final reorder = ScheduleReorder(
    from: wednesday,
    days: const [fb, rest, rest, fb, rest, fb, rest],
    signature: signature,
  );

  bool holds({
    Set<DateTime> trained = const {},
    DateTime? today,
    String? withSignature,
  }) =>
      reorder.holds(
        signature: withSignature ?? signature,
        trainedDays: trained,
        today: today ?? wednesday,
      );

  group('what a day holds', () {
    test('is what was put there, and nothing outside its days', () {
      expect(reorder.on(wednesday), fb);
      expect(reorder.on(day(2)), rest);
      expect(reorder.on(DateTime(2026, 12, 12, 18)), fb);
      expect(reorder.on(day(-1)), isNull);
      expect(reorder.on(day(7)), isNull);
      expect(reorder.until, day(6));
    });

    test('the last workout is what later days follow on from', () {
      expect(reorder.lastWorkout, (day(5), fb));
      expect(reorder.workouts.keys, [wednesday, day(3), day(5)]);
    });
  });

  group('it holds', () {
    test('on the day it was made, trained or not', () {
      expect(holds(), isTrue);
      expect(holds(trained: {wednesday}), isTrue);
    });

    test('while each day behind it went as planned', () {
      expect(holds(trained: {wednesday}, today: day(2)), isTrue);
      expect(
        holds(trained: {wednesday, day(3)}, today: day(4)),
        isTrue,
      );
    });

    test('not once a planned workout was left untrained', () {
      expect(holds(today: day(1)), isFalse);
    });

    test('not once a day it kept free was trained', () {
      // Thursday was a day off in the plan.
      expect(holds(trained: {wednesday, day(1)}, today: day(1)), isFalse);
      expect(holds(trained: {wednesday, day(1)}, today: day(2)), isFalse);
    });

    test('not for another split or another count of days', () {
      expect(
        holds(
          withSignature: ScheduleReorder.signatureFor(
            programType: TrainingProgramType.pushPull,
            frequencyPerWeek: 3,
          ),
        ),
        isFalse,
      );
      expect(
        holds(
          withSignature: ScheduleReorder.signatureFor(
            programType: TrainingProgramType.fullBody,
            frequencyPerWeek: 4,
          ),
        ),
        isFalse,
      );
    });

    test('not past its last day', () {
      expect(
        holds(trained: {wednesday, day(3), day(5)}, today: day(7)),
        isFalse,
      );
    });
  });

  test('it survives being stored', () {
    final restored = ScheduleReorder.fromJson(reorder.toJson());
    expect(restored, isNotNull);
    expect(restored!.from, wednesday);
    expect(restored.days, reorder.days);
    expect(restored.signature, signature);
    expect(ScheduleReorder.fromJson(const {'from': 'x'}), isNull);
    expect(ScheduleReorder.fromJson('nonsense'), isNull);
  });

  test('later days follow on from the last workout it plans', () {
    // What the Train tab asks the schedule for: the rhythm resumed from the
    // plan's last workout, as if the planned workouts had been trained.
    final last = reorder.lastWorkout!;
    final days = TrainingScheduleService()
        .buildWindow(
          programType: TrainingProgramType.fullBody,
          frequencyPerWeek: 3,
          currentStepIndex: 0,
          currentSessionType: fb,
          lastPlannedWorkoutAt: last.$1,
          lastCompletedSessionType: last.$2,
          completedSessions: reorder.workouts,
          daysBeforeToday: 0,
          daysAfterToday: 20,
          now: wednesday,
        )
        .days;
    PlannedScheduleDay on(DateTime date) =>
        days.firstWhere((d) => d.date.isAtSameMomentAs(date));

    // Monday the 14th is the plan's last workout; the day after is off,
    // and the program's spacing brings the next workout two days on.
    expect(on(day(6)).isRestDay, isTrue);
    expect(on(day(7)).isRestDay, isFalse);
    expect(on(day(7)).isCompleted, isFalse);
  });
}
