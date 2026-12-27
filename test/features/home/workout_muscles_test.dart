import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/exercise_catalog.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/live_workout_view.dart';
import 'package:forma_app/features/home/workout_muscles.dart';
import 'package:forma_app/features/progress/insights_metrics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Muscles worked inside a live workout: the count behind the map, the band
/// under the header, and the sheet the band opens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ExerciseMuscles? muscles(String id) => switch (id) {
        'pull_up' => (
            primary: ['Lats'],
            secondary: ['Biceps', 'Upper Back', 'Forearms'],
          ),
        'row' => (
            primary: ['Upper Back'],
            secondary: ['Biceps', 'Shoulders', 'Forearms'],
          ),
        _ => null,
      };

  group('one workout\'s muscle sets', () {
    test('the level is read off fixed steps, not the top muscle', () {
      expect(workoutMuscleLevel(0), 0);
      expect(workoutMuscleLevel(0.5), 1);
      expect(workoutMuscleLevel(1), 2);
      expect(workoutMuscleLevel(2.5), 2);
      expect(workoutMuscleLevel(3), 3);
      expect(workoutMuscleLevel(9), 3);
    });

    test('ticked sets count once for a primary muscle, half for a helper',
        () {
      final rows = buildWorkoutMuscleSets(
        doneSets: {'pull_up': 3, 'row': 1, 'mystery': 4},
        musclesOf: muscles,
      );
      MuscleSets of(InsightMuscle muscle) =>
          rows.firstWhere((row) => row.muscle == muscle);

      expect(rows, hasLength(InsightMuscle.values.length));
      expect(rows.first.muscle, InsightMuscle.lats);
      expect(of(InsightMuscle.lats).sets, 3);
      expect(of(InsightMuscle.lats).level, 3);
      expect(of(InsightMuscle.upperBack).sets, 2.5);
      expect(of(InsightMuscle.upperBack).level, 2);
      expect(of(InsightMuscle.shoulders).sets, 0.5);
      expect(of(InsightMuscle.shoulders).level, 1);
      expect(of(InsightMuscle.chest).level, 0);
    });

    test('the table keeps halves, so it agrees with the colour', () {
      MuscleSets row(double sets) => MuscleSets(
            muscle: InsightMuscle.lats,
            sets: sets,
            level: workoutMuscleLevel(sets),
          );

      expect(row(0).exactSetsLabel, '0 sets');
      expect(row(0.5).exactSetsLabel, '0.5 sets');
      expect(row(1).exactSetsLabel, '1 set');
      expect(row(2.5).exactSetsLabel, '2.5 sets');
      expect(row(3).exactSetsLabel, '3 sets');
    });
  });

  group('in the live workout', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey:
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwicm9sZSI6ImFub24iLCJpYXQiOjE1MTYyMzkwMjJ9.c2lnbmVk',
      );
    });

    setUp(() => SharedPreferences.setMockInitialValues({}));

    TrainingRecommendationItem itemFor(String id, TrainingTrack track) {
      final exercise = ExerciseCatalog.findById(id)!;
      return TrainingRecommendationItem(
        track: track,
        exercise: exercise,
        status: ExerciseStatus.active,
        sourceCategory: exercise.category,
        sourceSkillCategoryId: exercise.skillCategoryId,
      );
    }

    Future<void> pumpWorkout(WidgetTester tester) async {
      tester.view.physicalSize = const Size(393 * 3, 852 * 3);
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
              items: [
                itemFor('pullups_pull_up', TrainingTrack.verticalPull),
                itemFor('rows_vertical_rows', TrainingTrack.horizontalPull),
                itemFor('core_foot_supported_l_sit', TrainingTrack.core),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('the band sits under the header and its cross hides it',
        (tester) async {
      await pumpWorkout(tester);

      expect(find.byType(WorkoutStatusStrip), findsOneWidget);
      expect(find.text('DURATION'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Hide duration and muscles'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(WorkoutStatusStrip), findsNothing);
    });

    testWidgets('a hidden band returns when the list is back at its top',
        (tester) async {
      await pumpWorkout(tester);

      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
      // Scrolling alone leaves it pinned.
      expect(find.byType(WorkoutStatusStrip), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Hide duration and muscles'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(WorkoutStatusStrip), findsNothing);

      await tester.drag(list, const Offset(0, 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(WorkoutStatusStrip), findsOneWidget);
    });

    testWidgets('the figures open Muscles worked, every group listed',
        (tester) async {
      await pumpWorkout(tester);

      await tester.tap(find.bySemanticsLabel('Muscles worked'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(WorkoutMusclesSheet), findsOneWidget);
      for (final muscle in InsightMuscle.values) {
        expect(find.text(muscle.label), findsOneWidget);
      }
      // Nothing ticked yet.
      expect(find.text('0 sets'), findsNWidgets(InsightMuscle.values.length));
    });
  });
}
