import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/exercise_catalog.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/program_balance.dart';
import 'package:forma_app/features/home/program_balance_view.dart';
import 'package:forma_app/features/home/program_overview_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

BalanceExerciseInput _exercise(
  ExerciseCategory category,
  String name, {
  BalanceExerciseSource source = BalanceExerciseSource.skillTree,
}) =>
    BalanceExerciseInput(name: name, category: category, source: source);

/// Push/pull on four days. Horizontal push has three exercises (6×, too
/// much) unless [fixed], hinge has nothing (too little) unless [hinge].
ProgramBalance _balance({bool fixed = false, bool hinge = false}) =>
    ProgramBalance.compute(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: 4,
      workouts: [
        BalanceWorkoutInput(
          sessionType: TrainingSessionType.push,
          exercises: [
            _exercise(ExerciseCategory.horizontalPush, 'Push-up'),
            _exercise(ExerciseCategory.horizontalPush, 'Ring push-up'),
            if (!fixed)
              _exercise(
                ExerciseCategory.horizontalPush,
                'Bench press',
                source: BalanceExerciseSource.accessory,
              ),
            _exercise(ExerciseCategory.verticalPush, 'Pike push-up'),
            _exercise(ExerciseCategory.squat, 'Pistol squat'),
            _exercise(ExerciseCategory.core, 'Plank'),
          ],
        ),
        BalanceWorkoutInput(
          sessionType: TrainingSessionType.pull,
          exercises: [
            _exercise(ExerciseCategory.horizontalPull, 'Ring row'),
            _exercise(ExerciseCategory.verticalPull, 'Pull-up'),
            if (hinge) _exercise(ExerciseCategory.hinge, 'Nordic curl'),
          ],
        ),
      ],
    );

/// Full Body on seven days: one exercise per movement, so six movements
/// read 7× and the program itself is what to change.
ProgramBalance _everyDay() => ProgramBalance.compute(
      programType: TrainingProgramType.fullBody,
      frequencyPerWeek: 7,
      workouts: [
        BalanceWorkoutInput(
          sessionType: TrainingSessionType.fullBody,
          exercises: [
            for (final category in kBalanceMovements)
              _exercise(category, category.name),
          ],
        ),
      ],
    );

const _hingeOffer = BalanceTreeOffer(
  skillCategoryId: 'hinge',
  branchId: 'nordic_curls',
  title: 'Hinge',
  startsAt: 'Nordic curl negatives',
  workouts: 'Pull day',
  minPerWeek: 2,
  maxPerWeek: 2,
);

/// What the page asked for, and the balance it reads back.
class _Fake {
  ProgramBalance current;
  final log = <String>[];

  _Fake(this.current);

  ProgramBalanceActions actions({ProgramBalance? afterAction}) {
    final before = current;
    BalanceChange change(String message) {
      if (afterAction != null) current = afterAction;
      return BalanceChange(
        message: message,
        undo: () async {
          log.add('undo');
          current = before;
        },
      );
    }

    return ProgramBalanceActions(
      read: () => current,
      treeOffer: (category) =>
          category == ExerciseCategory.hinge ? _hingeOffer : null,
      addTree: (offer) async {
        log.add('tree ${offer.skillCategoryId}');
        return change('Hinge skill tree added to Pull day');
      },
      addAccessory: (category) async {
        log.add('accessory ${category.name}');
        return change('Romanian deadlift added to Pull day');
      },
      removeExercise: (category, exercise) async {
        log.add('remove ${category.name} ${exercise.name}');
        return change('${exercise.name} removed from Push day');
      },
      changeSplit: (split) async => log.add('split ${split.name}'),
      changeFrequency: (days) async => log.add('days $days'),
    );
  }
}

Future<void> _pumpPage(
  WidgetTester tester,
  ProgramBalance balance, {
  ProgramBalanceActions? actions,
}) async {
  tester.view.physicalSize = const Size(393 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: ProgramBalanceView(balance: balance, actions: actions),
    ),
  );
}

/// Unfolds a movement's row. Every row starts folded.
Future<void> _unfold(WidgetTester tester, String movement) async {
  await tester.ensureVisible(find.text(movement));
  await tester.tap(find.text(movement));
  await tester.pump();
}

Map<String, dynamic> _day(List<String> exerciseIds) => {
      'strength': [
        for (final id in exerciseIds)
          {
            'id': 'item-$id',
            'kind': 'exercise',
            'name': ExerciseCatalog.findById(id)!.name,
            'exercise_id': id,
          },
      ],
    };

TrainingProgramLogicSnapshot _snapshot(
  Map<String, dynamic> sessionItems, {
  int frequencyPerWeek = 3,
}) =>
    TrainingProgramLogicSnapshot(
      program: UserTrainingProgram(
        id: 'p1',
        userId: 'u1',
        programType: TrainingProgramType.fullBody,
        scheduleVariant: 'full_body_${frequencyPerWeek}x',
        frequencyPerWeek: frequencyPerWeek,
        variationRules: {'session_items_v1': sessionItems},
        isActive: true,
      ),
      state: const UserTrainingProgramState(
        id: 's1',
        programId: 'p1',
        userId: 'u1',
        nextStepIndex: 0,
        nextSessionType: TrainingSessionType.fullBody,
      ),
      branchSelections: const {},
      repGoalProfile: RepGoalProfile.balanced,
      masteryTargets: MasteryTargetSettings.defaults,
    );

/// The Program tab over a store that keeps what is saved. Returns the list
/// every saved plan is added to.
Future<List<Map<String, dynamic>>> _pumpProgramTab(
  WidgetTester tester,
  Map<String, dynamic> sessionItems, {
  int frequencyPerWeek = 3,
}) async {
  tester.view.physicalSize = const Size(393 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final saved = <Map<String, dynamic>>[];
  await tester.pumpWidget(
    MaterialApp(
      home: ProgramOverviewView(
        initialLogic: _snapshot(
          sessionItems,
          frequencyPerWeek: frequencyPerWeek,
        ),
        progressMap: const {},
        onSave: ({
          required programType,
          required branchSelections,
          required repGoalProfile,
          required sessionItemsConfig,
          frequencyPerWeek,
          setupAnswers,
        }) async {
          saved.add(sessionItemsConfig);
          return _snapshot(sessionItemsConfig);
        },
      ),
    ),
  );
  await tester.pump();
  return saved;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey:
          'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwicm9sZSI6ImFub24iLCJpYXQiOjE1MTYyMzkwMjJ9.c2lnbmVk',
    );
  });

  group('the balance page, read-only', () {
    testWidgets('offers nothing to do', (tester) async {
      await _pumpPage(tester, _balance());

      expect(find.bySemanticsLabel(RegExp(r'^Remove ')), findsNothing);
      expect(find.text('Add an accessory'), findsNothing);
    });
  });

  group('a movement trained too much', () {
    testWidgets('offers to remove each of its exercises, and nothing else',
        (tester) async {
      final fake = _Fake(_balance());
      await _pumpPage(tester, fake.current, actions: fake.actions());
      // Nothing is offered until the row is opened.
      expect(find.bySemanticsLabel(RegExp(r'^Remove ')), findsNothing);
      await _unfold(tester, 'Horizontal push');

      expect(find.bySemanticsLabel('Remove Push-up'), findsOneWidget);
      expect(find.bySemanticsLabel('Remove Ring push-up'), findsOneWidget);
      expect(find.bySemanticsLabel('Remove Bench press'), findsOneWidget);
      // One button to an exercise, each on that exercise's row.
      final tops = {
        for (final name in ['Push-up', 'Ring push-up', 'Bench press'])
          tester.getTopLeft(find.bySemanticsLabel('Remove $name')).dy,
      };
      expect(tops, hasLength(3));
      // A movement in range has nothing to remove.
      await tester.tap(find.text('Squat'));
      await tester.pump();
      expect(find.bySemanticsLabel('Remove Pistol squat'), findsNothing);
    });

    testWidgets('removing re-reads the week and can be undone', (tester) async {
      final fake = _Fake(_balance());
      await _pumpPage(
        tester,
        fake.current,
        actions: fake.actions(afterAction: _balance(fixed: true)),
      );
      await _unfold(tester, 'Horizontal push');
      expect(find.text('6×'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Remove Bench press'));
      await tester.pumpAndSettle();

      expect(fake.log, ['remove horizontalPush Bench press']);
      expect(find.text('6×'), findsNothing);
      expect(find.text('Bench press removed from Push day'), findsOneWidget);
      // In range now, so the links are gone with the problem.
      expect(find.bySemanticsLabel('Remove Push-up'), findsNothing);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(fake.log.last, 'undo');
      expect(find.text('6×'), findsOneWidget);
      expect(find.bySemanticsLabel('Remove Bench press'), findsOneWidget);
    });
  });

  group('a movement trained too little', () {
    testWidgets('offers its skill tree and an accessory, on separate lines',
        (tester) async {
      final fake = _Fake(_balance());
      await _pumpPage(tester, fake.current, actions: fake.actions());
      await _unfold(tester, 'Hinge');

      final tree = find.text('Add Hinge skill tree');
      final accessory = find.text('Add an accessory');
      expect(tree, findsOneWidget);
      expect(accessory, findsOneWidget);
      expect(
        tester.getTopLeft(accessory).dy,
        greaterThan(tester.getTopLeft(tree).dy),
      );
    });

    testWidgets('adding the tree says what it does first', (tester) async {
      final fake = _Fake(_balance());
      await _pumpPage(
        tester,
        fake.current,
        actions: fake.actions(afterAction: _balance(hinge: true)),
      );
      await _unfold(tester, 'Hinge');

      await tester.tap(find.text('Add Hinge skill tree'));
      await tester.pumpAndSettle();

      expect(find.text('Starts at'), findsOneWidget);
      expect(find.text('Nordic curl negatives'), findsOneWidget);
      expect(find.text('Goes on'), findsOneWidget);
      expect(find.text('Pull day'), findsOneWidget);
      expect(find.text('Comes up'), findsOneWidget);
      expect(find.text('2× a week'), findsOneWidget);
      // Nothing is written until it is confirmed.
      expect(fake.log, isEmpty);

      await tester.tap(find.text('Add to Pull day'));
      await tester.pumpAndSettle();

      expect(fake.log, ['tree hinge']);
      expect(find.text('Hinge skill tree added to Pull day'), findsOneWidget);
      expect(find.text('Too little'), findsNothing);
      expect(find.text('Add an accessory'), findsNothing);
    });

    testWidgets('adding an accessory asks for the movement', (tester) async {
      final fake = _Fake(_balance());
      await _pumpPage(
        tester,
        fake.current,
        actions: fake.actions(afterAction: _balance(hinge: true)),
      );
      await _unfold(tester, 'Hinge');

      await tester.tap(find.text('Add an accessory'));
      await tester.pumpAndSettle();

      expect(fake.log, ['accessory hinge']);
      expect(find.text('Romanian deadlift added to Pull day'), findsOneWidget);
      expect(find.text('Too little'), findsNothing);
    });
  });

  group('the suggestion card', () {
    testWidgets('links to the split and the frequency settings',
        (tester) async {
      final fake = _Fake(_everyDay());
      final suggestion = fake.current.suggestion!;
      await _pumpPage(tester, fake.current, actions: fake.actions());

      await tester.tap(find.text('Update frequency'));
      await tester.pumpAndSettle();
      expect(fake.log, ['days ${suggestion.frequencies.first}']);

      await tester.tap(find.text('Update split'));
      await tester.pumpAndSettle();
      expect(fake.log.last, 'split ${suggestion.splits.first.name}');
      // Frequency first, as the sentence mentions it, and split under it.
      expect(
        tester.getTopLeft(find.text('Update split')).dy,
        greaterThan(tester.getTopLeft(find.text('Update frequency')).dy),
      );
    });
  });

  group('from the Program tab', () {
    // One catalog exercise for each of the seven movements, horizontal
    // push first, and a second horizontal push.
    final everyMovement = [
      for (final category in kBalanceMovements)
        ExerciseCatalog.all()
            .firstWhere((exercise) => exercise.category == category)
            .id,
    ];
    final secondPush = ExerciseCatalog.all()
        .where((exercise) =>
            exercise.category == ExerciseCategory.horizontalPush &&
            exercise.id != everyMovement.first)
        .first;

    testWidgets('Remove takes the exercise out of the saved workout',
        (tester) async {
      // Full Body on three days with two horizontal pushes: 6×.
      final saved = await _pumpProgramTab(tester, {
        'full_body': _day([...everyMovement, secondPush.id]),
      });
      expect(find.text('Unbalanced'), findsOneWidget);

      await tester.tap(find.text('Program balance'));
      await tester.pumpAndSettle();
      await _unfold(tester, 'Horizontal push');
      expect(find.text('6×'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Remove ${secondPush.name}'));
      await tester.pumpAndSettle();

      expect(saved, hasLength(1));
      final ids = [
        for (final item in (saved.single['full_body'] as Map)['strength'])
          (item as Map)['exercise_id'],
      ];
      expect(ids, everyMovement);
      expect(find.text('6×'), findsNothing);
      expect(
        find.text('${secondPush.name} removed from Full Body'),
        findsOneWidget,
      );

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(saved, hasLength(2));
      expect(
        ((saved.last['full_body'] as Map)['strength'] as List),
        hasLength(everyMovement.length + 1),
      );
      expect(find.text('6×'), findsOneWidget);

      // Back on the tab, the row reads what the page left.
      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Unbalanced'), findsOneWidget);
    });

    testWidgets('Update split and Update frequency open on today\'s settings',
        (tester) async {
      // Full Body on six days: six movements at 6×, so the card suggests
      // fewer days or a split routine.
      final saved = await _pumpProgramTab(
        tester,
        {'full_body': _day(everyMovement)},
        frequencyPerWeek: 6,
      );
      await tester.tap(find.text('Program balance'));
      await tester.pumpAndSettle();

      // Nothing is picked for the user: with today's value selected the
      // sheet has nothing to save.
      await tester.tap(find.text('Update frequency'));
      await tester.pumpAndSettle();
      expect(find.text('No changes yet'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update split'));
      await tester.pumpAndSettle();
      expect(find.text('No changes yet'), findsOneWidget);
      expect(find.text('Save & rebuild sessions'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(saved, isEmpty);
    });

    testWidgets('Add an accessory opens the search on that movement',
        (tester) async {
      // No horizontal push in the week.
      await _pumpProgramTab(tester, {
        'full_body': _day(everyMovement.sublist(1)),
      });
      await tester.tap(find.text('Program balance'));
      await tester.pumpAndSettle();
      await _unfold(tester, 'Horizontal push');

      expect(find.textContaining(' skill tree'), findsOneWidget);
      await tester.tap(find.text('Add an accessory'));
      await tester.pumpAndSettle();

      expect(find.text('Add exercise'), findsOneWidget);
      expect(find.text('1 pattern'), findsOneWidget);
    });
  });
}
