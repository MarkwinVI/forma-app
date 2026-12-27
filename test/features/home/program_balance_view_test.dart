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

/// Push/pull on four days: hinge has nothing, horizontal push has three
/// exercises (6×), everything else sits at 2×.
ProgramBalance _mixedBalance() => ProgramBalance.compute(
      programType: TrainingProgramType.pushPull,
      frequencyPerWeek: 4,
      workouts: [
        BalanceWorkoutInput(
          sessionType: TrainingSessionType.push,
          exercises: [
            _exercise(ExerciseCategory.horizontalPush, 'Push-up'),
            _exercise(ExerciseCategory.horizontalPush, 'Ring push-up'),
            _exercise(
              ExerciseCategory.horizontalPush,
              'Bench press',
              source: BalanceExerciseSource.accessory,
            ),
            _exercise(ExerciseCategory.verticalPush, 'Pike push-up'),
            _exercise(ExerciseCategory.squat, 'Pistol squat'),
          ],
        ),
        BalanceWorkoutInput(
          sessionType: TrainingSessionType.pull,
          exercises: [
            _exercise(ExerciseCategory.horizontalPull, 'Ring row'),
            _exercise(ExerciseCategory.verticalPull, 'Pull-up'),
            _exercise(
              ExerciseCategory.core,
              'Plank',
              source: BalanceExerciseSource.accessory,
            ),
          ],
        ),
      ],
    );

const _movementNames = [
  'Horizontal push',
  'Vertical push',
  'Horizontal pull',
  'Vertical pull',
  'Squat',
  'Hinge',
  'Core',
];

Future<void> _pumpPage(
  WidgetTester tester,
  ProgramBalance balance, {
  Size size = const Size(393, 852),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: ProgramBalanceView(balance: balance),
      ),
    ),
  );
}

/// Unfolds a movement's row. Every row starts folded.
Future<void> _unfold(WidgetTester tester, String movement) async {
  await tester.ensureVisible(find.text(movement));
  await tester.tap(find.text(movement));
  await tester.pump();
}

/// A saved day holding one accessory per id, the way the editor stores it.
Map<String, dynamic> _day(List<String> exerciseIds) => {
      'strength': [
        for (final id in exerciseIds)
          {'id': 'item-$id', 'kind': 'exercise', 'name': id, 'exercise_id': id},
      ],
    };

TrainingProgramLogicSnapshot _snapshot({
  required int frequency,
  required Map<String, dynamic> sessionItems,
}) =>
    TrainingProgramLogicSnapshot(
      program: UserTrainingProgram(
        id: 'p1',
        userId: 'u1',
        programType: TrainingProgramType.fullBody,
        scheduleVariant: 'full_body_3x',
        frequencyPerWeek: frequency,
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

Future<void> _pumpProgramTab(
  WidgetTester tester,
  TrainingProgramLogicSnapshot logic,
) async {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: ProgramOverviewView(
        initialLogic: logic,
        progressMap: const {},
        onSave: ({
          required programType,
          required branchSelections,
          required repGoalProfile,
          required sessionItemsConfig,
          frequencyPerWeek,
          setupAnswers,
        }) async =>
            logic,
      ),
    ),
  );
  await tester.pump();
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

  group('the Program tab row', () {
    // One catalog exercise for each of the seven movements, horizontal
    // push first.
    final everyMovement = [
      for (final category in kBalanceMovements)
        ExerciseCatalog.all()
            .firstWhere((exercise) => exercise.category == category)
            .id,
    ];

    testWidgets('says Balanced when every movement is in range',
        (tester) async {
      await _pumpProgramTab(
        tester,
        _snapshot(
          frequency: 3,
          sessionItems: {'full_body': _day(everyMovement)},
        ),
      );

      expect(find.text('Program balance'), findsOneWidget);
      expect(find.text('Balanced'), findsOneWidget);
      expect(find.text('Unbalanced'), findsNothing);
      // The row sits between the title and the workouts.
      final rowTop = tester.getTopLeft(find.text('Program balance')).dy;
      expect(rowTop, greaterThan(tester.getTopLeft(find.text('Program')).dy));
      expect(rowTop, lessThan(tester.getTopLeft(find.text('WORKOUTS')).dy));
    });

    testWidgets('says Unbalanced when a movement is off, and opens the page',
        (tester) async {
      await _pumpProgramTab(
        tester,
        _snapshot(
          frequency: 3,
          sessionItems: {'full_body': _day(everyMovement.sublist(1))},
        ),
      );

      expect(find.text('Program balance'), findsOneWidget);
      expect(find.text('Unbalanced'), findsOneWidget);
      expect(find.text('Balanced'), findsNothing);

      await tester.tap(find.text('Program balance'));
      await tester.pumpAndSettle();

      expect(
        find.text('Aim for each movement 2 to 5 times a week.'),
        findsOneWidget,
      );
      expect(find.text('OK'), findsNWidgets(6));
      // The row that is off is folded like the rest until it is tapped.
      expect(find.text('Nothing in your week trains this.'), findsNothing);
      await _unfold(tester, 'Horizontal push');
      expect(find.text('Nothing in your week trains this.'), findsOneWidget);
      expect(find.text('Too little'), findsOneWidget);
      // Counts stay folded away with the rows that are fine.
      expect(find.text('3×'), findsNothing);
    });
  });

  group('the balance page', () {
    testWidgets('lists seven movements folded, the ones that are off first',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());

      for (final name in _movementNames) {
        expect(find.text(name), findsOneWidget);
      }
      final order = [..._movementNames]..sort(
          (a, b) => tester
              .getTopLeft(find.text(a))
              .dy
              .compareTo(tester.getTopLeft(find.text(b)).dy),
        );
      expect(order, const [
        'Horizontal push',
        'Hinge',
        'Vertical push',
        'Horizontal pull',
        'Vertical pull',
        'Squat',
        'Core',
      ]);

      // Every row starts folded, the two that are off included.
      expect(find.text('Push-up'), findsNothing);
      expect(find.text('Total'), findsNothing);
      expect(find.text('Nothing in your week trains this.'), findsNothing);
      await _unfold(tester, 'Horizontal push');
      await _unfold(tester, 'Hinge');
      expect(
        find.text('Pushing away from your chest, like push-ups.'),
        findsOneWidget,
      );
      expect(
        find.text('Bending at the hips, like bridges and deadlifts.'),
        findsOneWidget,
      );
      expect(find.text('Nothing in your week trains this.'), findsOneWidget);
      expect(find.text('Push-up'), findsOneWidget);
      // Closed: the rest.
      expect(find.text('Pulling from overhead, like pull-ups.'), findsNothing);
      expect(find.text('Pull-up'), findsNothing);

      // The verdict leads; the number behind it is the open row's total.
      expect(find.text('Too much'), findsOneWidget);
      expect(find.text('Too little'), findsOneWidget);
      expect(find.text('OK'), findsNWidgets(5));
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('6×'), findsOneWidget);
      expect(find.text('MOVEMENTS'), findsOneWidget);
      expect(find.text('Frequency'), findsOneWidget);
    });

    testWidgets('an opened row is a table: column names, exercises, total',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());
      expect(find.text('Exercise'), findsNothing);
      await _unfold(tester, 'Horizontal push');

      final exercise = find.text('Exercise');
      final times = find.text('Times per week');
      expect(exercise, findsOneWidget);
      expect(times, findsOneWidget);
      // Names over the names, counts under "times per week", total last.
      final headerTop = tester.getTopLeft(exercise).dy;
      expect(
          tester.getTopLeft(find.text('Push-up')).dy, greaterThan(headerTop));
      expect(
        tester.getTopLeft(find.text('Total')).dy,
        greaterThan(tester.getTopLeft(find.text('Bench press')).dy),
      );
      expect(
        tester.getTopRight(times).dx,
        closeTo(tester.getTopRight(find.text('6×')).dx, 0.5),
      );
      expect(
        tester.getTopLeft(exercise).dx,
        closeTo(tester.getTopLeft(find.text('Push-up')).dx, 0.5),
      );

      // A movement with nothing in it has no table to head.
      await tester.tap(find.text('Horizontal push'));
      await tester.pump();
      await _unfold(tester, 'Hinge');
      expect(find.text('Exercise'), findsNothing);
    });

    testWidgets('verdicts sit against the chevron, under the column label',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());

      // 22pt page margin and the 26pt the chevron takes.
      const edge = 393 - 22 - 26;
      for (final verdict in const ['OK', 'Too little', 'Too much']) {
        for (final element in find.text(verdict).evaluate()) {
          final box = element.renderObject! as RenderBox;
          final right = box.localToGlobal(box.size.topRight(Offset.zero)).dx;
          expect(right, closeTo(edge, 0.5), reason: verdict);
        }
      }
      expect(
        tester.getTopRight(find.text('Frequency')).dx,
        closeTo(393 - 22, 0.5),
      );
    });

    testWidgets('verdicts and totals that are off are amber, the rest are not',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());
      await _unfold(tester, 'Horizontal push');

      Color? colorOf(String text) =>
          tester.widget<Text>(find.text(text)).style?.color;
      expect(colorOf('6×'), const Color(0xFFE9B43D));
      expect(colorOf('Too much'), const Color(0xFFE9B43D));
      expect(colorOf('Too little'), const Color(0xFFE9B43D));
      final okColors = tester
          .widgetList<Text>(find.text('OK'))
          .map((text) => text.style?.color)
          .toSet();
      expect(okColors, {const Color(0xFFF7F7F8)});
      // A movement in range has a plain total too. Horizontal push's own
      // exercises also read 2×, so fold it first.
      await tester.tap(find.text('Horizontal push'));
      await tester.pump();
      await tester.tap(find.text('Squat'));
      await tester.pump();
      final squatCounts = tester
          .widgetList<Text>(find.text('2×'))
          .map((text) => text.style?.color)
          .toSet();
      // The exercise's count and the total: both plain white.
      expect(squatCounts, {const Color(0xFFF7F7F8)});
      expect(squatCounts, isNot(contains(const Color(0xFFE9B43D))));
      expect(squatCounts, isNot(contains(const Color(0xFF3FD07E))));
    });

    testWidgets('a row unfolds on tap and folds again, several at once',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());

      await tester.ensureVisible(find.text('Vertical pull'));
      await tester.tap(find.text('Vertical pull'));
      await tester.pump();
      expect(
          find.text('Pulling from overhead, like pull-ups.'), findsOneWidget);
      expect(find.text('Pull-up'), findsOneWidget);

      await tester.ensureVisible(find.text('Core'));
      await tester.tap(find.text('Core'));
      await tester.pump();
      expect(find.text('Plank'), findsOneWidget);
      // The first one stays open.
      expect(find.text('Pull-up'), findsOneWidget);

      await tester.tap(find.text('Vertical pull'));
      await tester.pump();
      expect(find.text('Pull-up'), findsNothing);
    });

    testWidgets('tags each exercise as a skill tree or an accessory',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());
      await _unfold(tester, 'Horizontal push');

      // Horizontal push: two tree steps and one accessory.
      // On a split each also names the workout it is in.
      expect(find.text('Skill tree · Push day'), findsNWidgets(2));
      expect(find.text('Accessory · Push day'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Bench press, Accessory, Push day, 2 times a week',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Horizontal push, Too much'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Total, 6 times a week'), findsOneWidget);
    });

    testWidgets('leaves the split footnote off a Full Body program',
        (tester) async {
      await _pumpPage(
        tester,
        ProgramBalance.compute(
          programType: TrainingProgramType.fullBody,
          frequencyPerWeek: 3,
          workouts: [
            BalanceWorkoutInput(
              sessionType: TrainingSessionType.fullBody,
              exercises: [
                _exercise(ExerciseCategory.horizontalPush, 'Push-up'),
              ],
            ),
          ],
        ),
      );

      expect(find.textContaining('On a split routine'), findsNothing);
      // One workout needs no naming either.
      await tester.ensureVisible(find.text('Horizontal push'));
      await tester.tap(find.text('Horizontal push'));
      await tester.pump();
      expect(find.text('Skill tree'), findsOneWidget);
    });

    testWidgets(
        'carries the footnote on a split, and no suggestion without one',
        (tester) async {
      await _pumpPage(tester, _mixedBalance());

      expect(
        find.text(
          'On a split routine the days take turns, so frequency is '
          'averaged over two weeks.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('training days a week'), findsNothing);
    });

    testWidgets('shows the program-level suggestion as one sentence',
        (tester) async {
      final balance = ProgramBalance.compute(
        programType: TrainingProgramType.pushPull,
        frequencyPerWeek: 2,
        workouts: [
          BalanceWorkoutInput(
            sessionType: TrainingSessionType.push,
            exercises: [
              _exercise(ExerciseCategory.horizontalPush, 'Push-up'),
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
              _exercise(ExerciseCategory.hinge, 'Bridge'),
            ],
          ),
        ],
      );
      await _pumpPage(tester, balance);

      expect(
        find.text(
          'With Push / Pull and 2 training days a week, some movements are '
          'trained fewer than 2 times a week. Increase to 4 days a week or '
          'switch to Full Body.',
        ),
        findsOneWidget,
      );
      // All seven are off, so all seven are open.
      expect(find.text('Too little'), findsNWidgets(7));
      // Folded, all seven; an open one shows its exercise and its total.
      expect(find.text('1×'), findsNothing);
      await _unfold(tester, 'Squat');
      expect(find.text('1×'), findsNWidgets(2));
    });

    testWidgets('Undo still runs once the page has been left', (tester) async {
      tester.view.physicalSize = const Size(393, 852) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      var undone = 0;
      final balance = _mixedBalance();
      final actions = ProgramBalanceActions(
        read: () => balance,
        treeOffer: (_) => null,
        addTree: (_) async => null,
        addAccessory: (_) async => BalanceChange(
          message: 'Added',
          undo: () async => undone++,
        ),
        removeExercise: (_, __) async => null,
        changeSplit: (_) async {},
        changeFrequency: (_) async {},
      );
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: SizedBox.expand()),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ProgramBalanceView(balance: balance, actions: actions),
        ),
      );
      await tester.pumpAndSettle();

      await _unfold(tester, 'Hinge');
      await tester.ensureVisible(find.text('Add an accessory'));
      await tester.tap(find.text('Add an accessory'));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);

      // The snackbar belongs to the app's messenger and outlives the page.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.byType(ProgramBalanceView), findsNothing);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(undone, 1);
    });

    testWidgets('the Undo toast leaves on its own', (tester) async {
      tester.view.physicalSize = const Size(393, 852) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final balance = _mixedBalance();
      final actions = ProgramBalanceActions(
        read: () => balance,
        treeOffer: (_) => null,
        addTree: (_) async => null,
        addAccessory: (_) async => BalanceChange(
          message: 'Added',
          undo: () async {},
        ),
        removeExercise: (_, __) async => null,
        changeSplit: (_) async {},
        changeFrequency: (_) async {},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ProgramBalanceView(balance: balance, actions: actions),
        ),
      );
      await tester.pumpAndSettle();

      await _unfold(tester, 'Hinge');
      await tester.ensureVisible(find.text('Add an accessory'));
      await tester.tap(find.text('Add an accessory'));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('fits a 320pt screen with large text', (tester) async {
      final balance = ProgramBalance.compute(
        programType: TrainingProgramType.pushPull,
        frequencyPerWeek: 5,
        workouts: [
          BalanceWorkoutInput(
            sessionType: TrainingSessionType.push,
            exercises: [
              _exercise(
                ExerciseCategory.horizontalPush,
                'Archer ring push-up with feet elevated',
              ),
              _exercise(
                ExerciseCategory.verticalPush,
                'Wall handstand push-up negatives',
                source: BalanceExerciseSource.accessory,
              ),
            ],
          ),
        ],
      );
      await _pumpPage(
        tester,
        balance,
        size: const Size(320, 568),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      // The two in range are folded; open them so their exercises lay out.
      for (final name in const ['Horizontal push', 'Vertical push']) {
        await tester.ensureVisible(find.text(name));
        await tester.tap(find.text(name));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      // Five days of push/pull: three pushes one week, two the next.
      expect(find.text('2–3×'), findsNWidgets(4));
      expect(find.text('Accessory · Push day'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('On a split routine'),
        200,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
