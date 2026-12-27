import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/live_workout_view.dart';

/// Which exercise the lock screen shows as sets are ticked.
void main() {
  test('nothing ticked yet: the first exercise', () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [true, true, true],
        lastLoggedIndex: null,
      ),
      0,
    );
  });

  test('a skipped exercise does not take over from the one being trained',
      () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [true, true, true],
        lastLoggedIndex: 1,
      ),
      1,
    );
  });

  test('finishing an exercise moves on down the list, past the skipped one',
      () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [true, false, true],
        lastLoggedIndex: 1,
      ),
      2,
    );
  });

  test('the skipped exercise comes back once nothing below is open', () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [true, false, false],
        lastLoggedIndex: 2,
      ),
      0,
    );
  });

  test('everything done: the last exercise', () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [false, false, false],
        lastLoggedIndex: 1,
      ),
      2,
    );
  });

  test('an empty workout shows no exercise', () {
    expect(
      activityExerciseIndex(hasOpenSet: [], lastLoggedIndex: null),
      isNull,
    );
  });

  test('the last ticked exercise was removed: back to the top', () {
    expect(
      activityExerciseIndex(
        hasOpenSet: [false, true],
        lastLoggedIndex: -1,
      ),
      1,
    );
  });
}
