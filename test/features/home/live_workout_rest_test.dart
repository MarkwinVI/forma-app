import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/exercise_catalog.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/live_workout_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A rest time picked for an exercise is still set the next time a workout
/// with that exercise opens.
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

  TrainingRecommendationItem itemFor(String exerciseId, TrainingTrack track) {
    final exercise = ExerciseCatalog.findById(exerciseId)!;
    return TrainingRecommendationItem(
      track: track,
      exercise: exercise,
      status: ExerciseStatus.active,
      sourceCategory: exercise.category,
      sourceSkillCategoryId: exercise.skillCategoryId,
    );
  }

  DailyTrainingRecommendation day() => DailyTrainingRecommendation(
        programType: TrainingProgramType.fullBody,
        sessionType: TrainingSessionType.fullBody,
        sessionLabel: 'Full Body',
        isRestDay: false,
        items: [
          itemFor('pullups_scapular_pull', TrainingTrack.verticalPull),
          itemFor('rows_vertical_rows', TrainingTrack.horizontalPull),
        ],
      );

  Future<void> pumpWorkout(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 4);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: LiveWorkoutView(recommendation: day())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> reopen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await pumpWorkout(tester);
  }

  /// Opens the first exercise's rest sheet and picks [option].
  Future<void> pickRest(WidgetTester tester, String option) async {
    await tester.tap(find.text('Rest timer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text(option).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('an exercise with no rest picked starts at 1:30',
      (tester) async {
    await pumpWorkout(tester);
    expect(find.text('1:30'), findsNWidgets(2));
    expect(find.text('OFF'), findsNothing);
  });

  testWidgets('a picked rest time is there on the next workout',
      (tester) async {
    await pumpWorkout(tester);
    await pickRest(tester, '2 min');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('workout_rest_intervals_v1'),
      '{"pullups_scapular_pull":120}',
    );

    await reopen(tester);
    expect(find.text('2 MIN'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('a timer turned off stays off on the next workout',
      (tester) async {
    await pumpWorkout(tester);
    await pickRest(tester, 'Off');

    await reopen(tester);
    expect(find.text('OFF'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
  });
}
