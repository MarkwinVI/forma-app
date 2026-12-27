import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/skill_category_catalog.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/skill_track_model.dart';
import 'package:forma_app/data/models/workout_history_model.dart';
import 'package:forma_app/features/progress/skill_wheel_data.dart';

/// The wheel's "best workout" bar is read against what masters a step, so it
/// counts the sets mastery counts: a set logged with poor form is left out.
void main() {
  test('a poor-form set does not fill a step\'s best-workout bar', () {
    final squat = SkillCategoryCatalog.findById(SkillCategoryCatalog.squatId)!;
    final stepId = squat.pathFor(squat.foundationBranchId).first;
    final families = buildWheelFamilies(
      progressMap: {stepId: ExerciseStatus.active},
      skillTracks: [
        SkillTrack(
          skillCategoryId: squat.id,
          branchId: squat.foundationBranchId,
          included: true,
          updatedAt: DateTime(2026),
        ),
      ],
    );

    int bestWith({required bool thirdSetPoor}) {
      final stats = buildWheelStepStats(
        families: families,
        progressEntries: const {},
        pastWorkouts: [
          PastWorkout(
            id: 'w',
            title: 'Legs',
            sessionType: 'legs',
            startedAt: DateTime(2026),
            loggedAt: DateTime(2026),
            exercises: [
              PastWorkoutExercise(
                exerciseId: stepId,
                exerciseName: 'Step',
                setCount: 3,
                totalReps: 24,
                totalTimedSeconds: 0,
                sets: [
                  const PastWorkoutSet(number: 1, value: 8, isTimed: false),
                  const PastWorkoutSet(number: 2, value: 8, isTimed: false),
                  PastWorkoutSet(
                    number: 3,
                    value: 8,
                    isTimed: false,
                    poorForm: thirdSetPoor,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      return stats[stepId]!.bestVolume;
    }

    expect(bestWith(thirdSetPoor: false), 24);
    expect(bestWith(thirdSetPoor: true), 16);
  });
}
