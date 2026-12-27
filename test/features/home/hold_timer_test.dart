import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/exercise_catalog.dart';
import 'package:forma_app/data/models/exercise_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/hold_timer_view.dart';
import 'package:forma_app/features/home/live_workout_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A timed set is a hold waiting to happen: until something is logged for
/// it, its value cell is a play pill into the full-screen stopwatch — which
/// counts three seconds of get-ready, sounds the start, then holds — and
/// logging from there records the seconds and ticks the set. From then on the cell is an mm:ss field, so
/// the time can be corrected the way reps are.
/// The timer's own close — the workout header carries a cross too, and it
/// is not the one these tests mean.
final _timerClose = find.descendant(
  of: find.byType(HoldTimerView),
  matching: find.byIcon(Icons.close_rounded),
);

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

  // The live workout keeps a local draft of its sets between openings; each
  // test starts from a clean store so one test's sets do not come back in
  // the next.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  DailyTrainingRecommendation timedRecommendation() {
    // A hold in the rows tree — timed, so its sets are seconds.
    final exercise =
        ExerciseCatalog.findById('rows_tuck_front_lever_rows_hold')!;
    expect(exercise.isTimed, isTrue);
    return DailyTrainingRecommendation(
      programType: TrainingProgramType.pushPull,
      sessionType: TrainingSessionType.pull,
      sessionLabel: 'Pull Day',
      isRestDay: false,
      items: [
        TrainingRecommendationItem(
          track: TrainingTrack.horizontalPull,
          exercise: exercise,
          status: ExerciseStatus.active,
          sourceCategory: exercise.category,
          sourceSkillCategoryId: exercise.skillCategoryId,
        ),
      ],
    );
  }

  Future<void> pumpWorkout(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: LiveWorkoutView(recommendation: timedRecommendation())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('an unlogged timed set shows a play pill, not a number field',
      (tester) async {
    await pumpWorkout(tester);

    // Every set is a hold waiting: one pill per set, no editable field, and
    // the goal on the pill and in the GOAL column reads mm:ss.
    final pills = find.byIcon(Icons.play_arrow_rounded);
    expect(pills, findsWidgets);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsWidgets);
    expect(find.textContaining(RegExp(r'^\d+s$')), findsNothing);
  });

  testWidgets(
      'the pill opens the hold timer at once, logging ticks the set and '
      'turns the cell into the number field', (tester) async {
    await pumpWorkout(tester);
    final pillCount = find.byIcon(Icons.play_arrow_rounded).evaluate().length;

    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    // Fixed pumps: the timer redraws every frame, so nothing ever settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // The count-in comes first; the hold starts when it ends.
    expect(find.byType(HoldTimerView), findsOneWidget);
    expect(find.text('Get ready…'), findsOneWidget);
    expect(find.textContaining('Set 1 of'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Get ready…'), findsNothing);
    expect(find.text('Holding…'), findsOneWidget);

    // Nothing to log at zero seconds; three seconds later there is.
    expect(find.text('Log set'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Log set · 3s'), findsOneWidget);

    await tester.tap(find.text('Log set · 3s'));
    // Not pumpAndSettle: the workout clock behind never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(HoldTimerView), findsNothing);

    // The set carries the held time as mm:ss in an editable field, ticked —
    // and is no longer a pill. The others still are.
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '00:03');
    expect(
      find.byIcon(Icons.play_arrow_rounded),
      findsNWidgets(pillCount - 1),
    );

    // Editing fills in from the right, microwave-style: the first digit
    // replaces the time, the next ones shift it left.
    await tester.tap(field);
    await tester.pump();
    await tester.enterText(field, '1');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '00:01');
    // enterText replaces the whole text; type on as a keyboard would.
    await tester.enterText(field, '00:013');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '00:13');
    await tester.enterText(field, '00:130');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '01:30');
    // Backspace shifts back right.
    await tester.enterText(field, '01:3');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '00:13');
  });

  testWidgets('closing the timer mid-hold logs what was on the clock',
      (tester) async {
    await pumpWorkout(tester);
    final pillCount = find.byIcon(Icons.play_arrow_rounded).evaluate().length;

    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    // Fixed pumps: the timer redraws every frame, so nothing ever settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(HoldTimerView.defaultGetReady);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(_timerClose);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Two seconds were held, so two seconds are logged and the set ticked.
    expect(find.byType(HoldTimerView), findsNothing);
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '00:02');
    expect(
      find.byIcon(Icons.play_arrow_rounded),
      findsNWidgets(pillCount - 1),
    );
  });

  testWidgets('closing the timer during get-ready changes nothing',
      (tester) async {
    await pumpWorkout(tester);
    final pillCount = find.byIcon(Icons.play_arrow_rounded).evaluate().length;

    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_timerClose);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(HoldTimerView), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(pillCount));
  });

  testWidgets('closing a paused timer logs the seconds', (tester) async {
    await pumpWorkout(tester);
    final pillCount = find.byIcon(Icons.play_arrow_rounded).evaluate().length;

    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    // Fixed pumps: the timer redraws every frame, so nothing ever settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(HoldTimerView.defaultGetReady);
    await tester.pump(const Duration(seconds: 7));
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(_timerClose);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(HoldTimerView), findsNothing);
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '00:07');
    expect(
      find.byIcon(Icons.play_arrow_rounded),
      findsNWidgets(pillCount - 1),
    );
  });

  testWidgets('pausing exposes fine adjustment, and it cannot go below zero',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HoldTimerView(
          exerciseName: 'Tuck Front Lever Hold',
          setNumber: 2,
          totalSets: 3,
          goalSeconds: 10,
          getReady: Duration.zero,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('4'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Paused'), findsOneWidget);

    await tester.tap(find.text('+5s'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('9'), findsOneWidget);
    // Past the goal reads green and says so.
    await tester.tap(find.text('+1s'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Goal reached'), findsOneWidget);
    expect(find.text('Goal hit — keep going or log it'), findsNothing);

    // Take back more than was counted: it stops at zero.
    await tester.tap(find.text('-5s'));
    await tester.tap(find.text('-5s'));
    await tester.tap(find.text('-5s'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Log set'), findsOneWidget);
  });

  testWidgets(
      'a tap anywhere off the controls pauses the hold, another resumes',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HoldTimerView(
          exerciseName: 'Tuck Front Lever Hold',
          setNumber: 1,
          totalSets: 3,
          goalSeconds: 20,
          getReady: Duration.zero,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Holding…'), findsOneWidget);

    // Bare background, well away from any button.
    await tester.tapAt(const Offset(40, 300));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    // Frozen: time passes, the count does not.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('3'), findsOneWidget);

    // Another background tap resumes, and the count runs on from where it
    // stopped.
    await tester.tapAt(const Offset(40, 300));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Holding…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('5'), findsOneWidget);
  });

  group('get ready and the sounds', () {
    const channel = MethodChannel('forma/rest_chime');
    late List<String> cues;

    setUp(() {
      cues = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'playCue') {
          cues.add((call.arguments as Map)['name'] as String);
          return true;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<void> pumpTimer(WidgetTester tester) => tester.pumpWidget(
          const MaterialApp(
            home: HoldTimerView(
              exerciseName: 'Tuck Front Lever Hold',
              setNumber: 1,
              totalSets: 3,
              goalSeconds: 5,
            ),
          ),
        );

    testWidgets('three seconds count down, then the start sounds once',
        (tester) async {
      await pumpTimer(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Get ready…'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(cues, ['hold_tick']);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('2'), findsOneWidget);
      expect(cues, ['hold_tick', 'hold_tick']);
      // Nothing is held yet, so there is nothing to log.
      expect(find.text('Log set'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('1'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Holding…'), findsOneWidget);
      // A tick on 3, 2 and 1, then the start.
      expect(cues, ['hold_tick', 'hold_tick', 'hold_tick', 'hold_start']);

      // The hold counts from the end of the count-in, not from the open.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Log set · 2s'), findsOneWidget);
      expect(cues.last, 'hold_start');
      expect(cues, hasLength(4));
    });

    testWidgets('the goal sounds once, when the count reaches it',
        (tester) async {
      await pumpTimer(tester);
      await tester.pump(HoldTimerView.defaultGetReady);
      await tester.pump(const Duration(milliseconds: 50));
      cues.clear();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 50));
      expect(cues, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Goal reached'), findsOneWidget);
      expect(cues, ['hold_goal']);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 50));
      expect(cues, ['hold_goal']);
    });

    testWidgets('a tap during get-ready does not pause or start anything',
        (tester) async {
      await pumpTimer(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(40, 300));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Get ready…'), findsOneWidget);
      expect(find.text('Paused'), findsNothing);

      await tester.pump(HoldTimerView.defaultGetReady);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Holding…'), findsOneWidget);
    });
  });
}
