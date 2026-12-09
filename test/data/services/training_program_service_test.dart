import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/equipment_model.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/skill_track_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/data/services/skill_track_service.dart';
import 'package:forma_app/data/services/training_program_service.dart';

void main() {
  group('accessoryFor', () {
    Exercise? push(EquipmentAnswer equipment) =>
        TrainingProgramService.accessoryFor(
          TrainingSessionType.push,
          equipment,
        );

    Exercise? pull(EquipmentAnswer equipment) =>
        TrainingProgramService.accessoryFor(
          TrainingSessionType.pull,
          equipment,
        );

    test('the push accessory is a lateral raise, by what the user owns', () {
      expect(push(EquipmentAnswer.fullGym)?.id, 'lateral_raise_dumbbell');
      expect(
        push(EquipmentAnswer.some({EquipmentItem.dumbbells}))?.id,
        'lateral_raise_dumbbell',
      );
      // No kettlebell lateral raise in the library: the dumbbell one
      // stands in, and no press doubles the day's vertical push.
      expect(
        push(EquipmentAnswer.some({EquipmentItem.kettlebell}))?.id,
        'lateral_raise_dumbbell',
      );
      expect(
        push(EquipmentAnswer.some({EquipmentItem.bands}))?.id,
        'lateral_raise_band',
      );
      expect(
        push(EquipmentAnswer.some({EquipmentItem.pullUpBar})),
        isNull,
      );
      expect(push(EquipmentAnswer.none), isNull);
    });

    test('the pull accessory is a curl, at home as in a gym', () {
      expect(pull(EquipmentAnswer.fullGym)?.id, 'bicep_curl_dumbbell');
      expect(
        pull(EquipmentAnswer.some({EquipmentItem.dumbbells}))?.id,
        'bicep_curl_dumbbell',
      );
      expect(
        pull(EquipmentAnswer.some({EquipmentItem.kettlebell}))?.id,
        'kettlebell_curl',
      );
      expect(
        pull(EquipmentAnswer.some({EquipmentItem.bands}))?.id,
        'hammer_curl_band',
      );
      expect(
        pull(EquipmentAnswer.some({EquipmentItem.pullUpBar})),
        isNull,
      );
      expect(pull(EquipmentAnswer.none), isNull);
    });

    test('no default accessory counts toward a movement the trees train', () {
      for (final sessionType in const [
        TrainingSessionType.push,
        TrainingSessionType.pull,
      ]) {
        for (final equipment in [
          EquipmentAnswer.fullGym,
          EquipmentAnswer.some({EquipmentItem.dumbbells}),
          EquipmentAnswer.some({EquipmentItem.kettlebell}),
          EquipmentAnswer.some({EquipmentItem.bands}),
        ]) {
          expect(
            TrainingProgramService.accessoryFor(sessionType, equipment)
                ?.category,
            ExerciseCategory.other,
          );
        }
      }
    });

    test('the calf raise takes a bar, dumbbells, a kettlebell or a band', () {
      expect(
        TrainingProgramService.accessoryFor(
          TrainingSessionType.lower,
          EquipmentAnswer.some({EquipmentItem.dumbbells}),
        )?.id,
        'single_leg_standing_calf_raise_dumbbell',
      );
      expect(
        TrainingProgramService.accessoryFor(
          TrainingSessionType.lower,
          EquipmentAnswer.some({EquipmentItem.kettlebell}),
        )?.id,
        'single_leg_kettlebell_calf_raise',
      );
      expect(
        TrainingProgramService.accessoryFor(
          TrainingSessionType.lower,
          EquipmentAnswer.some({EquipmentItem.bands}),
        )?.id,
        'banded_standing_calf_raise',
      );
      expect(
        TrainingProgramService.accessoryFor(
          TrainingSessionType.lower,
          EquipmentAnswer.none,
        ),
        isNull,
      );
      expect(
        TrainingProgramService.accessoryFor(
          TrainingSessionType.fullBody,
          EquipmentAnswer.fullGym,
        ),
        isNull,
      );
    });
  });

  final service = TrainingProgramService();

  SkillTrack track(String categoryId, String branchId, {bool included = true}) {
    return SkillTrack(
      skillCategoryId: categoryId,
      branchId: branchId,
      included: included,
      updatedAt: DateTime(2026),
    );
  }

  group('skills as independent tracks', () {
    test('two tracks on the same movement pattern are both scheduled', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        skillTracks: [
          track('pushups', 'one_arm'),
          track('planche', 'main'),
          track('squat', 'pistol'),
        ],
      );

      final categories = recommendation.items
          .map((item) => item.sourceSkillCategoryId)
          .toSet();
      expect(categories, containsAll(['pushups', 'planche', 'squat']));
      // Both horizontal-push tracks coexist — the lane model allowed one.
      expect(
        recommendation.items
            .where((item) =>
                item.exercise.category == ExerciseCategory.horizontalPush)
            .length,
        greaterThanOrEqualTo(2),
      );
    });

    test('a paused track leaves future workouts', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        skillTracks: [
          track('pushups', 'one_arm'),
          track('planche', 'main', included: false),
        ],
      );

      final categories = recommendation.items
          .map((item) => item.sourceSkillCategoryId)
          .toSet();
      expect(categories, contains('pushups'));
      expect(categories, isNot(contains('planche')));
    });

    test('pull-day tracks only schedule pull-day patterns', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.pull,
        skillTracks: [
          track('pullups', 'weighted'),
          track('pushups', 'one_arm'),
        ],
      );

      final categories = recommendation.items
          .map((item) => item.sourceSkillCategoryId)
          .toSet();
      expect(categories, contains('pullups'));
      expect(categories, isNot(contains('pushups')));
    });

    test('seeding converts lane selections and adds goal-only categories', () {
      final seeds = SkillTrackService.seedTracksFrom(
        laneSelections: service.defaultBranchSelections(),
        goalSkillIds: const ['shrimp'],
      );

      expect(seeds['pullups'], 'weighted');
      // The skill lane claims the core category first; the core lane's
      // ab_wheel selection can't double-book the same category.
      expect(seeds['core'], 'l_sit');
      // A goal referencing an already-claimed category doesn't override the
      // lane's branch...
      expect(seeds['squat'], 'pistol');

      // ...but with no lane coverage the goal creates the track.
      final goalOnly = SkillTrackService.seedTracksFrom(
        laneSelections: const {},
        goalSkillIds: const ['shrimp'],
      );
      expect(goalOnly, {'squat': 'shrimp'});
    });
  });

  group('branchSelectionsForGoals', () {
    test('each goal claims its branch on the track that offers it', () {
      final selections =
          service.branchSelectionsForGoals(const ['pistol', 'frontlever']);

      expect(selections[TrainingTrack.squat], 'squat:pistol');
      expect(selections[TrainingTrack.horizontalPull], 'rows:front_lever');
    });

    test('goals disagreeing about one track leave it on the default', () {
      final selections =
          service.branchSelectionsForGoals(const ['pistol', 'shrimp']);

      expect(selections.containsKey(TrainingTrack.squat), isFalse);
    });

    test('goals without a lane branch are ignored', () {
      expect(service.branchSelectionsForGoals(const ['muscleup']), isEmpty);
    });

    test('every mapped goal branch exists in the branch universe', () {
      final optionIds =
          service.allBranchOptions().map((option) => option.id).toSet();
      for (final branchId in TrainingProgramService.goalBranchIds.values) {
        expect(
          optionIds,
          contains(branchId),
          reason: '$branchId is not an offered branch option',
        );
      }
    });
  });

  group('saved plans follow the skill tracks', () {
    SkillTrack track(String categoryId, String branchId,
            {bool included = true}) =>
        SkillTrack(
          skillCategoryId: categoryId,
          branchId: branchId,
          included: included,
          updatedAt: DateTime(2026, 10, 21),
        );

    // A push day saved by hand: the push-up progression and an accessory.
    const pushPlan = {
      'push': {
        'strength': [
          {
            'kind': 'progression',
            'skill_category_id': 'pushups',
            'branch_id': 'planche',
          },
          {'kind': 'exercise', 'exercise_id': 'lateral_raise_dumbbell'},
        ],
      },
    };

    List<String> trees(DailyTrainingRecommendation recommendation) => [
          for (final item in recommendation.items)
            if (item.isProgression) item.sourceSkillCategoryId,
        ];

    test('a tree stopped on the wheel leaves the saved plan', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        sessionItemsConfig: pushPlan,
        skillTracks: [track('pushups', 'planche', included: false)],
      );

      expect(trees(recommendation), isEmpty);
      expect(
        recommendation.items.map((item) => item.exercise.id),
        ['lateral_raise_dumbbell'],
      );
    });

    test(
        'a tree started on the wheel joins the saved plan, before the '
        'accessories', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        sessionItemsConfig: pushPlan,
        skillTracks: [
          track('pushups', 'planche'),
          track('dips', 'weighted'),
        ],
      );

      expect(trees(recommendation), ['pushups', 'dips']);
      expect(recommendation.items.last.exercise.id, 'lateral_raise_dumbbell');
    });

    test(
        'a tree another workout still runs does not join a plan it was '
        'taken off', () {
      // The muscle-up is skill work, which push and pull days both
      // schedule. Taken off the saved push day, it still runs on the
      // generated pull day — so it stays off push.
      final tracks = [track('pushups', 'planche'), track('muscle_up', 'main')];
      final push = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        sessionItemsConfig: pushPlan,
        skillTracks: tracks,
      );
      final pull = service.buildToday(
        progressMap: const {},
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.pull,
        sessionItemsConfig: pushPlan,
        skillTracks: tracks,
      );

      expect(trees(push), ['pushups']);
      expect(trees(pull), contains('muscle_up'));
    });

    test('a day with no saved plan is left to the generator', () {
      expect(
        service.reconciledDayConfig(
          programType: TrainingProgramType.pushPull,
          sessionType: TrainingSessionType.pull,
          sessionItemsConfig: pushPlan,
          skillTracks: [track('pullups', 'weighted')],
          progressMap: const {},
        ),
        isNull,
      );
    });

    test(
        'saving a plan without a tree pauses it, unless another workout '
        'still runs it', () {
      final tracks = [
        track('pushups', 'planche'),
        track('dips', 'weighted'),
        track('muscle_up', 'main'),
        track('pullups', 'weighted'),
      ];
      final left = service.treesLeftBySavedDay(
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.push,
        sessionItemsConfig: pushPlan,
        skillTracks: tracks,
      );

      // Dips were taken off the only day that trains them; the muscle-up
      // carries on with the pull day, and pull-ups never were push work.
      expect(left, ['dips']);
    });

    test('a jump to another branch on the wheel moves the saved row with it',
        () {
      // A pull day saved while the rows tree ran the front lever branch.
      const pullPlan = {
        'pull': {
          'strength': [
            {
              'kind': 'progression',
              'skill_category_id': 'rows',
              'branch_id': 'front_lever',
            },
          ],
        },
      };
      // Then, on the wheel, Front Lever Row (Tuck) → Inverted Row (+20%),
      // which lives on the weighted branch: the track moved, the saved row
      // still says front_lever. Resolved on the stale branch, where nothing
      // is active any more, the Train tab kept showing the tuck row.
      final recommendation = service.buildToday(
        progressMap: const {
          'rows_tuck_front_lever_rows': ExerciseStatus.inactive,
          'rows_weighted_rows_plus_20': ExerciseStatus.active,
        },
        programType: TrainingProgramType.pushPull,
        sessionType: TrainingSessionType.pull,
        sessionItemsConfig: pullPlan,
        skillTracks: [track('rows', 'weighted')],
      );

      final row = recommendation.items
          .singleWhere((item) => item.sourceSkillCategoryId == 'rows');
      expect(row.exercise.id, 'rows_weighted_rows_plus_20');
      expect(
          row.progressionExerciseIds, contains('rows_weighted_rows_plus_20'));
      expect(
        row.progressionExerciseIds,
        isNot(contains('rows_tuck_front_lever_rows')),
      );
    });
  });

  group('TrainingRecommendationItem.isProgression', () {
    test('lane-built items carry their progression path', () {
      final recommendation = service.buildToday(progressMap: const {});

      expect(recommendation.items, isNotEmpty);
      for (final item in recommendation.items) {
        expect(
          item.isProgression,
          isTrue,
          reason: '${item.exercise.id} came from a skill-tree lane',
        );
        expect(item.progressionExerciseIds, contains(item.exercise.id));
      }
    });

    test('configured progression items carry their path, singles do not', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        sessionItemsConfig: {
          'full_body': {
            'skill': [
              {
                'kind': 'progression',
                'skill_category_id': 'core',
                'branch_id': 'l_sit',
              },
            ],
            'strength': [
              {
                'kind': 'exercise',
                'exercise_id': 'pushups_push_up',
              },
              {
                'kind': 'exercise',
                'name': 'Farmer carry',
              },
            ],
          },
        },
      );

      expect(recommendation.items, hasLength(3));

      final progressionItem = recommendation.items.first;
      expect(progressionItem.isProgression, isTrue);
      expect(
        progressionItem.progressionExerciseIds,
        contains(progressionItem.exercise.id),
      );

      for (final standalone in recommendation.items.skip(1)) {
        expect(
          standalone.isProgression,
          isFalse,
          reason: '${standalone.exercise.id} is a standalone exercise',
        );
      }
    });

    test('a configured accessory keeps what the catalog says it is', () {
      // A saved day names its exercises by id; what comes back must be the
      // catalog movement whole — a face pull is lifted for reps × weight, a
      // plank is held for time — or the live workout draws the wrong row.
      final recommendation = service.buildToday(
        progressMap: const {},
        sessionItemsConfig: {
          'full_body': {
            'strength': [
              {'kind': 'exercise', 'exercise_id': 'face_pull'},
              {'kind': 'exercise', 'exercise_id': 'plank'},
            ],
          },
        },
      );

      final facePull = recommendation.items
          .firstWhere((item) => item.exercise.id == 'face_pull')
          .exercise;
      final plank = recommendation.items
          .firstWhere((item) => item.exercise.id == 'plank')
          .exercise;

      expect(facePull.isWeighted, isTrue);
      expect(facePull.isLibrary, isTrue);
      expect(facePull.primaryMuscles, isNotEmpty);
      expect(plank.isTimed, isTrue);
    });

    test('configured progression picks the current exercise from the path', () {
      final recommendation = service.buildToday(
        progressMap: const {},
        sessionItemsConfig: {
          'full_body': {
            'skill': [
              {
                'kind': 'progression',
                'skill_category_id': 'core',
                'branch_id': 'l_sit',
              },
            ],
          },
        },
      );

      final item = recommendation.items.single;
      // No progress yet: the current exercise is the first in the path.
      expect(item.exercise.id, item.progressionExerciseIds.first);
      expect(item.status, ExerciseStatus.inactive);
    });
  });
}
