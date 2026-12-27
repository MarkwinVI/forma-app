import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/program_balance.dart';

BalanceExerciseInput _exercise(
  ExerciseCategory category, {
  String? name,
  BalanceExerciseSource source = BalanceExerciseSource.skillTree,
}) =>
    BalanceExerciseInput(
      name: name ?? category.name,
      category: category,
      source: source,
    );

BalanceWorkoutInput _workout(
  TrainingSessionType sessionType,
  List<BalanceExerciseInput> exercises,
) =>
    BalanceWorkoutInput(sessionType: sessionType, exercises: exercises);

const _pushSide = [
  ExerciseCategory.horizontalPush,
  ExerciseCategory.verticalPush,
  ExerciseCategory.squat,
  ExerciseCategory.core,
];
const _pullSide = [
  ExerciseCategory.horizontalPull,
  ExerciseCategory.verticalPull,
  ExerciseCategory.hinge,
];

/// Push/pull with one exercise for each of the seven movements.
ProgramBalance _pushPull(int frequency) => ProgramBalance.compute(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: frequency,
      workouts: [
        _workout(TrainingSessionType.push, _pushSide.map(_exercise).toList()),
        _workout(TrainingSessionType.pull, _pullSide.map(_exercise).toList()),
      ],
    );

ProgramBalance _fullBody(
  int frequency,
  List<BalanceExerciseInput> exercises,
) =>
    ProgramBalance.compute(
      programType: TrainingProgramType.fullBody,
      frequencyPerWeek: frequency,
      workouts: [_workout(TrainingSessionType.fullBody, exercises)],
    );

void main() {
  test('the movements are listed in a fixed order of seven', () {
    final balance = _pushPull(4);
    expect(
      balance.movements.map((movement) => movement.category),
      kBalanceMovements,
    );
    expect(kBalanceMovements, hasLength(7));
  });

  test('full body on three days trains every movement three times', () {
    final balance = _fullBody(3, kBalanceMovements.map(_exercise).toList());

    for (final movement in balance.movements) {
      expect(movement.timesPerWeek, 3);
      expect(movement.status, MovementBalanceStatus.inRange);
    }
    expect(balance.isBalanced, isTrue);
    expect(balance.suggestion, isNull);
  });

  test('push/pull on four days trains each workout twice a week', () {
    final balance = _pushPull(4);

    expect(balance.movements.map((m) => m.timesPerWeek), everyElement(2));
    expect(balance.isBalanced, isTrue);
    expect(balance.suggestion, isNull);
  });

  test('push/pull on five days averages two and a half over two weeks', () {
    final balance = _pushPull(5);

    expect(balance.movements.map((m) => m.timesPerWeek), everyElement(2.5));
    expect(balance.isBalanced, isTrue);
    expect(
      balance.movement(ExerciseCategory.squat).exercises.single.timesPerWeek,
      2.5,
    );
  });

  test('a split shows the weeks as they fall: two one week, three the next',
      () {
    final balance = _pushPull(5);

    for (final movement in balance.movements) {
      expect((movement.minPerWeek, movement.maxPerWeek), (2, 3));
    }
    final squat = balance.movement(ExerciseCategory.squat).exercises.single;
    expect((squat.minPerWeek, squat.maxPerWeek), (2, 3));
    expect(
      ProgramBalance.weeklyRuns(
        programType: TrainingProgramType.pushPull,
        frequencyPerWeek: 5,
        sessionType: TrainingSessionType.push,
      ),
      [3, 2],
    );
    expect(
      ProgramBalance.weeklyRuns(
        programType: TrainingProgramType.pushPull,
        frequencyPerWeek: 5,
        sessionType: TrainingSessionType.pull,
      ),
      [2, 3],
    );
    // An even week has nothing to range over.
    final even = _pushPull(4).movements.first;
    expect((even.minPerWeek, even.maxPerWeek), (2, 2));
  });

  test('two exercises on one workout widen the range together', () {
    final balance = ProgramBalance.compute(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: 5,
      workouts: [
        const BalanceWorkoutInput(
          sessionType: TrainingSessionType.pull,
          exercises: [
            BalanceExerciseInput(
              name: 'Ring row',
              category: ExerciseCategory.horizontalPull,
              source: BalanceExerciseSource.skillTree,
            ),
            BalanceExerciseInput(
              name: 'Face pull',
              category: ExerciseCategory.horizontalPull,
              source: BalanceExerciseSource.accessory,
            ),
          ],
        ),
      ],
    );
    final pull = balance.movement(ExerciseCategory.horizontalPull);

    expect(pull.timesPerWeek, 5);
    expect((pull.minPerWeek, pull.maxPerWeek), (4, 6));
    expect(pull.exercises.first.sessionTypes, [TrainingSessionType.pull]);
    // The verdict is on the average, so this is in range.
    expect(pull.status, MovementBalanceStatus.inRange);
  });

  test('ranges read as one number or two', () {
    expect(formatBalanceRange(3, 3), '3');
    expect(formatBalanceRange(2, 3), '2–3');
  });

  test('a workout runs its equal share of the days', () {
    double runs(TrainingProgramType program, TrainingSessionType session) =>
        ProgramBalance.runsPerWeek(
          programType: program,
          frequencyPerWeek: 5,
          sessionType: session,
        );

    expect(
      runs(TrainingProgramType.fullBody, TrainingSessionType.fullBody),
      5,
    );
    expect(runs(TrainingProgramType.pushPull, TrainingSessionType.pull), 2.5);
    expect(
        runs(TrainingProgramType.upperLower, TrainingSessionType.upper), 2.5);
    // A workout the split never runs counts for nothing.
    expect(runs(TrainingProgramType.pushPull, TrainingSessionType.upper), 0);
  });

  test('push/pull on two days is too little everywhere, and says what helps',
      () {
    final balance = _pushPull(2);

    expect(balance.movements.map((m) => m.timesPerWeek), everyElement(1));
    expect(
      balance.movements.map((m) => m.status),
      everyElement(MovementBalanceStatus.tooLittle),
    );
    expect(balance.isBalanced, isFalse);
    expect(balance.suggestion, isNotNull);
    expect(balance.suggestion!.splits, [TrainingProgramType.fullBody]);
    expect(balance.suggestion!.frequencies, [4]);
    expect(
      programBalanceSuggestionSentence(balance),
      'Your Push / Pull split needs at least 4 training days a week. To keep '
      'training 2 days a week, try Full Body.',
    );
  });

  test('a movement nothing trains counts zero', () {
    final balance = _fullBody(3, [
      for (final category in kBalanceMovements)
        if (category != ExerciseCategory.hinge) _exercise(category),
    ]);

    final hinge = balance.movement(ExerciseCategory.hinge);
    expect(hinge.timesPerWeek, 0);
    expect(hinge.status, MovementBalanceStatus.tooLittle);
    expect(hinge.exercises, isEmpty);
    expect(balance.isBalanced, isFalse);
    // One movement off is that movement's problem, not the program's.
    expect(balance.suggestion, isNull);
    expect(balance.movementsOffFirst.first.category, ExerciseCategory.hinge);
    expect(
      balance.movementsOffFirst.skip(1).map((m) => m.category),
      kBalanceMovements.where((c) => c != ExerciseCategory.hinge),
    );
  });

  test('three exercises for one movement on a four-day split is too much', () {
    final balance = ProgramBalance.compute(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: 4,
      workouts: [
        _workout(TrainingSessionType.push, [
          ..._pushSide.map(_exercise),
          _exercise(ExerciseCategory.horizontalPush, name: 'Dips'),
          _exercise(
            ExerciseCategory.horizontalPush,
            name: 'Bench press',
            source: BalanceExerciseSource.accessory,
          ),
        ]),
        _workout(TrainingSessionType.pull, _pullSide.map(_exercise).toList()),
      ],
    );

    final push = balance.movement(ExerciseCategory.horizontalPush);
    expect(push.timesPerWeek, 6);
    expect(push.status, MovementBalanceStatus.tooMuch);
    expect(push.exercises.map((e) => e.name), [
      'horizontalPush',
      'Dips',
      'Bench press',
    ]);
    expect(push.exercises.map((e) => e.timesPerWeek), everyElement(2));
    expect(push.exercises.map((e) => e.source), [
      BalanceExerciseSource.skillTree,
      BalanceExerciseSource.skillTree,
      BalanceExerciseSource.accessory,
    ]);
    expect(balance.isBalanced, isFalse);
  });

  test('core has no ceiling', () {
    final balance = _fullBody(7, [_exercise(ExerciseCategory.core)]);

    final core = balance.movement(ExerciseCategory.core);
    expect(core.timesPerWeek, 7);
    expect(core.status, MovementBalanceStatus.inRange);
    expect(
      ProgramBalance.statusFor(ExerciseCategory.squat, 7),
      MovementBalanceStatus.tooMuch,
    );
    expect(
      ProgramBalance.statusFor(ExerciseCategory.core, 1.5),
      MovementBalanceStatus.tooLittle,
    );
  });

  test('the range runs from two to five, both included', () {
    MovementBalanceStatus status(double times) =>
        ProgramBalance.statusFor(ExerciseCategory.squat, times);

    expect(status(1.5), MovementBalanceStatus.tooLittle);
    expect(status(2), MovementBalanceStatus.inRange);
    expect(status(5), MovementBalanceStatus.inRange);
    expect(status(5.5), MovementBalanceStatus.tooMuch);
  });

  test('skill and other exercises are not counted', () {
    final balance = _fullBody(3, [
      ...kBalanceMovements.map(_exercise),
      _exercise(ExerciseCategory.skill, name: 'Handstand'),
      _exercise(ExerciseCategory.other, name: 'Biceps curl'),
    ]);

    expect(balance.movements, hasLength(7));
    expect(balance.movements.map((m) => m.timesPerWeek), everyElement(3));
    expect(
      balance.movements.expand((m) => m.exercises).map((e) => e.name),
      isNot(anyOf(contains('Handstand'), contains('Biceps curl'))),
    );
  });

  test('the same exercise in both workouts of a split is one contributor', () {
    final plank = _exercise(
      ExerciseCategory.core,
      name: 'Plank',
      source: BalanceExerciseSource.accessory,
    );
    final balance = ProgramBalance.compute(
      programType: TrainingProgramType.upperLower,
      frequencyPerWeek: 4,
      workouts: [
        _workout(TrainingSessionType.upper, [plank]),
        _workout(TrainingSessionType.lower, [plank]),
      ],
    );

    final core = balance.movement(ExerciseCategory.core);
    expect(core.timesPerWeek, 4);
    expect(core.exercises.single.name, 'Plank');
    expect(core.exercises.single.timesPerWeek, 4);
  });

  group('push outweighing pull', () {
    List<BalanceExerciseInput> week(
            {required int pushes, required int pulls}) =>
        [
          for (var i = 0; i < pushes; i++) ...[
            _exercise(ExerciseCategory.horizontalPush, name: 'hpush $i'),
            _exercise(ExerciseCategory.verticalPush, name: 'vpush $i'),
          ],
          for (var i = 0; i < pulls; i++) ...[
            _exercise(ExerciseCategory.horizontalPull, name: 'hpull $i'),
            _exercise(ExerciseCategory.verticalPull, name: 'vpull $i'),
          ],
          for (final category in const [
            ExerciseCategory.squat,
            ExerciseCategory.hinge,
            ExerciseCategory.core,
          ]) ...[
            _exercise(category, name: '${category.name} a'),
            _exercise(category, name: '${category.name} b'),
          ],
        ];

    test('is flagged when pushing is at least double pulling, all in range',
        () {
      // One day of full body: 4 + 4 pushes against 2 + 2 pulls.
      final balance = _fullBody(1, week(pushes: 4, pulls: 2));

      expect(balance.isBalanced, isTrue);
      expect(balance.pushOutweighsPull, isTrue);
    });

    test('is not flagged when pushing is less than double', () {
      final balance = _fullBody(1, week(pushes: 3, pulls: 2));

      expect(balance.isBalanced, isTrue);
      expect(balance.pushOutweighsPull, isFalse);
    });

    test('is not flagged while a movement is out of range', () {
      // 6 + 6 against 2 + 2 is more than double, but pushing is too much.
      final balance = _fullBody(1, week(pushes: 6, pulls: 2));

      expect(balance.isBalanced, isFalse);
      expect(balance.pushOutweighsPull, isFalse);
    });
  });

  group('the program-level suggestion', () {
    test('needs four movements off in the same direction', () {
      // Three too little, the rest fine.
      final balance = _fullBody(2, [
        for (final category in kBalanceMovements.skip(3)) _exercise(category),
      ]);

      expect(balance.movements.where((m) => m.isOff), hasLength(3));
      expect(balance.suggestion, isNull);
    });

    test('offers fewer days when everything is trained too much', () {
      final balance = _fullBody(7, kBalanceMovements.map(_exercise).toList());

      expect(
        balance.movements.where(
          (m) => m.status == MovementBalanceStatus.tooMuch,
        ),
        hasLength(6),
      );
      // Half as often on a two-workout split; five days is the nearest
      // count that fits on Full Body.
      expect(balance.suggestion!.splits, [
        TrainingProgramType.pushPull,
        TrainingProgramType.upperLower,
      ]);
      expect(balance.suggestion!.frequencies, [5]);
      expect(
        programBalanceSuggestionSentence(balance),
        'Your Full Body split works best with up to 5 training days a week. '
        'To keep training 7 days a week, try Push / Pull or Upper / Lower.',
      );
    });

    test('offers more days, nearest first, staying within a week', () {
      final balance = _fullBody(1, kBalanceMovements.map(_exercise).toList());

      expect(balance.suggestion!.splits, isEmpty);
      expect(balance.suggestion!.frequencies, [2, 3]);
      expect(
        programBalanceSuggestionSentence(balance),
        'Your Full Body split needs at least 2 training days a week to '
        'train each movement often enough.',
      );
    });

    test('is none when no split or nearby count fixes it', () {
      // Four movements missing altogether: no schedule adds an exercise.
      final balance = _fullBody(3, [
        for (final category in kBalanceMovements.take(3)) _exercise(category),
      ]);

      expect(balance.movements.where((m) => m.isOff), hasLength(4));
      expect(balance.suggestion, isNull);
      expect(programBalanceSuggestionSentence(balance), isNull);
    });
  });

  test('counts read as whole numbers or halves', () {
    expect(formatBalanceCount(0), '0');
    expect(formatBalanceCount(2), '2');
    expect(formatBalanceCount(2.5), '2.5');
    expect(formatBalanceCount(10), '10');
  });

  group('the suggestion sentence', () {
    // A week written out by hand: one count per movement, in list order.
    ProgramBalance week(
      TrainingProgramType type,
      int days,
      List<double> counts, {
      List<TrainingProgramType> splits = const [],
      List<int> frequencies = const [],
    }) =>
        ProgramBalance(
          programType: type,
          frequencyPerWeek: days,
          movements: [
            for (var i = 0; i < kBalanceMovements.length; i++)
              MovementBalance(
                category: kBalanceMovements[i],
                timesPerWeek: counts[i],
                minPerWeek: counts[i].floor(),
                maxPerWeek: counts[i].ceil(),
                status: ProgramBalance.statusFor(
                  kBalanceMovements[i],
                  counts[i],
                ),
                exercises: const [],
              ),
          ],
          suggestion: ProgramBalanceSuggestion(
            splits: splits,
            frequencies: frequencies,
          ),
        );

    test('with only another split to offer, says what is wrong', () {
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.pushPull,
          3,
          [1.5, 1.5, 1.5, 1.5, 3, 3, 3],
          splits: [TrainingProgramType.fullBody],
        )),
        "With Push / Pull and 3 training days a week, some movements aren't "
        'trained often enough. Try Full Body instead.',
      );
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.fullBody,
          1,
          [6, 6, 3, 3, 3, 3, 3],
          splits: [
            TrainingProgramType.pushPull,
            TrainingProgramType.upperLower,
          ],
        )),
        'With Full Body and 1 training day a week, some movements are '
        'trained too often. Try Push / Pull or Upper / Lower instead.',
      );
    });

    test('a week both too light and too heavy names both', () {
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.upperLower,
          5,
          [7.5, 2.5, 2.5, 2.5, 1, 1, 1],
          splits: [TrainingProgramType.fullBody],
        )),
        'With Upper / Lower and 5 training days a week, some movements are '
        'trained too often and others not often enough. Try Full Body '
        'instead.',
      );
    });

    test('names one count, not a range, when the next count does not fit', () {
      // Four days lifts the light movements to 2; five takes the heavy one
      // past 5.
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.fullBody,
          3,
          [3.75, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5],
          frequencies: [4],
        )),
        'Your Full Body split fits 4 training days a week.',
      );
      // Six days brings the heavy movement to 5; five takes the others
      // under 2.
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.fullBody,
          7,
          [5.8, 2.3, 2.3, 2.3, 2.3, 2.3, 2.3],
          frequencies: [6],
          splits: [TrainingProgramType.pushPull],
        )),
        'Your Full Body split fits 6 training days a week. To keep training '
        '7 days a week, try Push / Pull.',
      );
    });

    test(
        'fewer days on their own carry their reason, and one day is '
        'singular', () {
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.fullBody,
          3,
          [6, 6, 6, 6, 6, 6, 6],
          frequencies: [2, 1],
        )),
        'Your Full Body split works best with up to 2 training days a week '
        'to avoid training some movements too often.',
      );
      expect(
        programBalanceSuggestionSentence(week(
          TrainingProgramType.pushPull,
          1,
          [1, 1, 1, 1, 1, 1, 1],
          frequencies: [2, 3],
          splits: [TrainingProgramType.fullBody],
        )),
        'Your Push / Pull split needs at least 2 training days a week. To '
        'keep training 1 day a week, try Full Body.',
      );
    });
  });
}
