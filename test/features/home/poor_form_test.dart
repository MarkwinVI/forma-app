import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/exercise_catalog.dart';
import 'package:forma_app/data/catalog/skill_category_catalog.dart';
import 'package:forma_app/data/models/exercise_log_model.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/data/services/exercise_progression_service.dart';
import 'package:forma_app/features/exercises/exercise_summary_metrics.dart';
import 'package:forma_app/features/home/completed_workout_model.dart';
import 'package:forma_app/features/home/live_workout_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A logged set can be marked as done with poor form. It is saved like any
/// other set, and progression is judged on the good-form sets alone.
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

  setUp(() => SharedPreferences.setMockInitialValues({}));

  TrainingRecommendationItem itemFor(Exercise exercise) =>
      TrainingRecommendationItem(
        track: TrainingTrack.verticalPull,
        exercise: exercise,
        status: ExerciseStatus.active,
        sourceCategory: exercise.category,
        sourceSkillCategoryId: exercise.skillCategoryId,
      );

  group('progression', () {
    // A reps exercise that starts its paths, so reaching the starting volume
    // cannot settle an earlier step as a side effect.
    late Exercise repExercise;

    setUpAll(() {
      repExercise = ExerciseCatalog.all().firstWhere((exercise) {
        if (ExerciseProgressionService.isTimedExercise(exercise)) return false;
        final category =
            SkillCategoryCatalog.findById(exercise.skillCategoryId);
        if (category == null) return true;
        return category.trainingPaths.values.every(
          (path) => !path.contains(exercise.id) || path.first == exercise.id,
        );
      });
    });

    /// What the finish screen hands the progression rules for [reps], where
    /// the 1-based set numbers in [poor] were marked as poor form.
    SessionProgressionOutcome outcomeFor(List<int> reps, {Set<int> poor = const {}}) {
      final entry = CompletedWorkoutExercise(
        item: itemFor(repExercise),
        sets: [
          for (var i = 0; i < reps.length; i++)
            CompletedWorkoutSet(
              number: i + 1,
              value: reps[i],
              isTimed: false,
              poorForm: poor.contains(i + 1),
            ),
        ],
      );
      return ExerciseProgressionService.computeSessionOutcome(
        results: [
          SessionExerciseResult(
            exercise: repExercise,
            volume: entry.progressionVolume,
            sets: [
              for (final set in entry.progressionSets)
                SessionSetResult(value: set.value, weightKg: set.weightKg),
            ],
          ),
        ],
        progressRows: const {},
      );
    }

    test('a target reached only with a poor-form set does not move', () {
      final outcome = outcomeFor([6, 6, 6], poor: {2});
      expect(outcome.targetChanges, isEmpty);
      expect(outcome.statusChanges, isEmpty);
    });

    test('the same sets with good form raise the target', () {
      final outcome = outcomeFor([6, 6, 6]);
      expect(outcome.targetChanges[repExercise.id]?.value, 7);
    });

    test('3 × 8 with good form still masters when a poor fourth set follows',
        () {
      final clean = outcomeFor([8, 8, 8]);
      final withRoughExtra = outcomeFor([8, 8, 8, 8], poor: {4});
      expect(clean.statusChanges[repExercise.id], ExerciseStatus.mastered);
      expect(
        withRoughExtra.statusChanges[repExercise.id],
        ExerciseStatus.mastered,
      );
    });

    test('mastery reps reached only with a poor-form set do not master', () {
      final outcome = outcomeFor([8, 8, 8], poor: {3});
      expect(outcome.statusChanges, isEmpty);
    });
  });

  group('bests', () {
    test('a workout\'s best set is its best good-form set', () {
      final exercise = ExerciseCatalog.findById('rows_vertical_rows')!;
      CompletedWorkoutExercise entry(List<(int, bool)> sets) =>
          CompletedWorkoutExercise(
            item: itemFor(exercise),
            sets: [
              for (final (i, (value, poor)) in sets.indexed)
                CompletedWorkoutSet(
                  number: i + 1,
                  value: value,
                  isTimed: false,
                  poorForm: poor,
                ),
            ],
          );

      expect(entry([(8, false), (12, true), (9, false)]).bestSetValue, 9);
      // Nothing done well: no best to put forward.
      expect(entry([(12, true)]).bestSetValue, 0);
    });

    test('best set, top weight and best time skip poor-form sets', () {
      const reps = [
        ExerciseSet(reps: 8, weightKg: 60),
        ExerciseSet(reps: 12, weightKg: 70, poorForm: true),
      ];
      expect(summaryMetricValue(ExerciseSummaryMetric.bestSet, reps), 8);
      expect(
        summaryMetricValue(ExerciseSummaryMetric.heaviestWeight, reps),
        60,
      );
      // Totals keep every set.
      expect(summaryMetricValue(ExerciseSummaryMetric.totalReps, reps), 20);

      const holds = [
        ExerciseSet(durationSeconds: 20),
        ExerciseSet(durationSeconds: 35, poorForm: true),
      ];
      expect(summaryMetricValue(ExerciseSummaryMetric.bestTime, holds), 20);
      expect(summaryMetricValue(ExerciseSummaryMetric.totalTime, holds), 55);
    });
  });

  test('the mark is stored with the set, and absent when form was good', () {
    expect(const ExerciseSet(reps: 8).toJson().containsKey('poor_form'), false);
    final json = const ExerciseSet(reps: 8, poorForm: true).toJson();
    expect(json['poor_form'], true);
    expect(ExerciseSet.fromJson(json).poorForm, true);
    expect(ExerciseSet.fromJson(const {'reps': 8}).poorForm, false);
  });

  group('workout screen', () {
    const id = 'rows_vertical_rows';

    Future<void> pumpWorkout(WidgetTester tester) async {
      tester.view.physicalSize = const Size(393 * 3, 852 * 4);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: LiveWorkoutView(
            recommendation: DailyTrainingRecommendation(
              programType: TrainingProgramType.pushPull,
              sessionType: TrainingSessionType.pull,
              sessionLabel: 'Pull Day',
              isRestDay: false,
              items: [itemFor(ExerciseCatalog.findById(id)!)],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// The header's pulsing dot never rests, so the menu's route is given
    /// its frames by hand rather than by waiting for the screen to settle.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Press and hold on a tick, then pick [option] from the menu it opens.
    Future<void> holdAndPick(
      WidgetTester tester,
      Finder tick,
      String option,
    ) async {
      await tester.longPress(tick);
      await settle(tester);
      await tester.tap(find.text(option));
      await settle(tester);
    }

    const hint = 'Press and hold the log button to rate your form.';
    final mark = find.byKey(const ValueKey('poor-form-mark'));

    testWidgets('holding the tick of a set logs it with the form picked',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpWorkout(tester);
      expect(find.text(hint), findsOneWidget);

      await holdAndPick(
        tester,
        find.bySemanticsLabel('Mark set 1 done'),
        'Poor form',
      );
      expect(mark, findsOneWidget);
      expect(find.bySemanticsLabel('Set 1 done, poor form'), findsOneWidget);
      // The menu has been used once: the line that teaches it is gone.
      expect(find.text(hint), findsNothing);

      await holdAndPick(
        tester,
        find.bySemanticsLabel('Set 1 done, poor form'),
        'Good form',
      );
      expect(mark, findsNothing);
      expect(find.bySemanticsLabel('Set 1 done'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a plain tap still logs with good form', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpWorkout(tester);
      await tester.tap(find.bySemanticsLabel('Mark set 1 done'));
      await tester.pump();
      expect(mark, findsNothing);
      expect(find.bySemanticsLabel('Set 1 done'), findsOneWidget);
      expect(find.text('Poor form'), findsNothing);
      semantics.dispose();
    });

    testWidgets('closing the menu without picking changes nothing',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpWorkout(tester);
      await tester.longPress(find.bySemanticsLabel('Mark set 1 done'));
      await settle(tester);
      expect(find.text('Good form'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(find.text('Good form'), findsNothing);
      expect(find.bySemanticsLabel('Mark set 1 done'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('un-logging a set drops its mark', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpWorkout(tester);
      await holdAndPick(
        tester,
        find.bySemanticsLabel('Mark set 1 done'),
        'Poor form',
      );
      expect(mark, findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Set 1 done, poor form'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Mark set 1 done'));
      await tester.pump();
      expect(mark, findsNothing);
      expect(find.bySemanticsLabel('Set 1 done'), findsOneWidget);
      semantics.dispose();
    });
  });
}
