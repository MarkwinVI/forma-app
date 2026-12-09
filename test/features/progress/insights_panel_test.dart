import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/core/theme/app_colors.dart';
import 'package:forma_app/data/models/workout_history_model.dart';
import 'package:forma_app/features/progress/insights_metrics.dart';
import 'package:forma_app/features/progress/performance_overview.dart';
import 'package:forma_app/features/progress/widgets/insights_panel.dart';
import 'package:forma_app/features/progress/widgets/muscle_body_map.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Tuesday. Weeks start Monday: Dec 7 (this week), Nov 30, Nov 23.
final _now = DateTime(2026, 12, 8, 18);

const _overview = PerformanceOverview(
  rows: [
    PerformanceRowData(
      exerciseId: 'pullup',
      exerciseName: 'Assisted Pull-up',
      isTimed: false,
      bestValue: 21,
      delta: 4,
      daysTrained: 2,
    ),
    PerformanceRowData(
      exerciseId: 'handstand',
      exerciseName: 'Handstand',
      isTimed: true,
      bestValue: 0,
      daysTrained: 0,
    ),
  ],
);

/// A workout of pull-ups from the catalogue, so Muscles worked has sets to
/// count.
PastWorkout _workout(DateTime day, {int sets = 4}) {
  return PastWorkout(
    id: 'w-${day.toIso8601String()}',
    title: 'Pull day',
    sessionType: 'full_body',
    startedAt: day,
    loggedAt: day.add(const Duration(minutes: 40)),
    exercises: [
      PastWorkoutExercise(
        exerciseId: 'pullups_pull_up',
        exerciseName: 'Pull Up',
        setCount: sets,
        totalReps: sets * 6,
        totalTimedSeconds: 0,
        sets: const [],
      ),
    ],
  );
}

/// Two sessions in each of the last three weeks: a three-week streak.
List<PastWorkout> _threeWeeks() => [
      for (final day in [24, 26]) _workout(DateTime(2026, 11, day, 17)),
      _workout(DateTime(2026, 11, 30, 17)),
      for (final day in [2, 7, 8]) _workout(DateTime(2026, 12, day, 17)),
    ];

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

/// The same exercises before any session can be compared with another.
final _noTrends = PerformanceOverview(
  rows: [
    for (final row in _overview.rows)
      PerformanceRowData(
        exerciseId: row.exerciseId,
        exerciseName: row.exerciseName,
        isTimed: row.isTimed,
        bestValue: 0,
        daysTrained: 0,
      ),
  ],
);

Widget _panel(
  List<PastWorkout> workouts, {
  PerformanceOverview? overview,
  DateTime? now,
}) =>
    _host(InsightsPanel(
      overview: overview ?? _overview,
      workouts: workouts,
      now: now ?? _now,
      bottomInset: 0,
    ));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// A phone tall enough that the whole sheet is built without scrolling.
  void tallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('with nothing logged every section shows its zero state',
      (tester) async {
    tallPhone(tester);
    await tester.pumpWidget(_panel(const [], overview: _noTrends));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Trends'), findsOneWidget);
    expect(
      find.text('No trends yet. They show up after your first few workouts.'),
      findsOneWidget,
    );
    expect(find.text('LAST SESSION VS PREVIOUS'), findsOneWidget);

    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('0 sessions in the last 12 months'), findsOneWidget);
    expect(find.text('week streak'), findsOneWidget);
    // No rule and no record under the streak while there is neither.
    expect(find.textContaining('Starts with'), findsNothing);
    expect(find.textContaining('Best '), findsNothing);
    // A day is trained or not: one green, so no legend.
    expect(find.text('LESS'), findsNothing);
    // The period is said once, in the line under the title.
    expect(find.text('LAST 12 MONTHS'), findsNothing);
    // Every other row of the grid is named.
    for (final letter in ['M', 'W', 'F']) {
      expect(find.text(letter), findsOneWidget);
    }

    expect(find.text('Muscles worked'), findsOneWidget);
    expect(find.text('FEWER SETS'), findsOneWidget);
    // Every muscle group is listed, each at zero.
    expect(find.text('0 sets'), findsNWidgets(InsightMuscle.values.length));
    expect(find.text('Hamstrings'), findsOneWidget);
  });

  testWidgets('with history it shows the streak, the year and the sets',
      (tester) async {
    tallPhone(tester);
    await tester.pumpWidget(_panel(_threeWeeks()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // The summary line is the empty state's alone.
    expect(find.textContaining('No trends yet'), findsNothing);
    expect(find.text('6 sessions in the last 12 months'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Best 3 weeks'), findsOneWidget);

    // Last 7 days is Dec 2–8: three sessions of four sets of pull-ups.
    expect(find.text('Lats'), findsOneWidget);
    expect(find.text('12 sets'), findsOneWidget);
    // Legs were not trained and are still in the table.
    expect(find.text('Calves'), findsOneWidget);
    expect(find.text('0 sets'), findsWidgets);
  });

  testWidgets('a first workout with nothing to compare keeps the empty line',
      (tester) async {
    tallPhone(tester);
    await tester.pumpWidget(_panel(
      [_workout(DateTime(2026, 12, 7, 17))],
      overview: _noTrends,
    ));
    await tester.pumpAndSettle();

    expect(
      find.text('No trends yet. They show up after your first few workouts.'),
      findsOneWidget,
    );
    expect(find.text('1 session in the last 12 months'), findsOneWidget);
  });

  testWidgets('a new year keeps the sessions and the streak on the grid',
      (tester) async {
    tallPhone(tester);
    await tester
        .pumpWidget(_panel(_threeWeeks(), now: DateTime(2027, 1, 2, 9)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('6 sessions in the last 12 months'), findsOneWidget);
  });

  testWidgets('a longer period counts more sets and is remembered',
      (tester) async {
    tallPhone(tester);
    await tester.pumpWidget(_panel(_threeWeeks()));
    await tester.pumpAndSettle();
    expect(find.text('12 sets'), findsOneWidget);

    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();

    // All six sessions fall inside the last 30 days.
    expect(find.text('24 sets'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('insights_muscle_range'), 'last30Days');
  });

  testWidgets('More opens the sheet; a pick there names the fourth segment',
      (tester) async {
    tallPhone(tester);
    await tester.pumpWidget(_panel(_threeWeeks()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Time range'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('CUSTOM DATES'), findsOneWidget);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();

    expect(find.text('Time range'), findsNothing);
    expect(find.text('More'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);
    // Dec 7 alone: one session of four sets.
    expect(find.text('4 sets'), findsOneWidget);
  });

  testWidgets('the header chevron asks the host to move the sheet',
      (tester) async {
    var toggles = 0;
    await tester.pumpWidget(_host(InsightsPanel(
      overview: _overview,
      workouts: const [],
      now: _now,
      bottomInset: 0,
      onToggle: () => toggles++,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Show all insights'));
    expect(toggles, 1);
  });

  group('InsightsStreakBar', () {
    testWidgets('names the running streak and opens on tap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(InsightsStreakBar(
        workouts: _threeWeeks(),
        now: _now,
        onTap: () => taps++,
      )));

      expect(find.text('3-week streak'), findsOneWidget);
      expect(find.textContaining('Best'), findsNothing);
      await tester.tap(find.text('3-week streak'));
      expect(taps, 1);
    });

    testWidgets('says so when there is no streak', (tester) async {
      await tester.pumpWidget(_host(InsightsStreakBar(
        workouts: const [],
        now: _now,
        onTap: () {},
      )));

      expect(find.text('No streak yet'), findsOneWidget);
    });
  });

  group('colorMuscleSvg', () {
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
        '<g id="lats"><path d="M0 0h1v1z" fill="currentColor"/></g>'
        '<g id="gastrocnemius"><path d="M2 2h1v1z" fill="currentColor"/></g>'
        '<g id="hands"><path d="M4 4h1v1z" fill="currentColor"/></g>'
        '<g id="body"><path d="M6 6h1v1z" fill="none" stroke="#484a68"/></g>'
        '</svg>';

    test('fills each region for its level and outlines the body', () {
      final colored = colorMuscleSvg(
        svg,
        levels: const {InsightMuscle.lats: 4},
        background: AppColors.surface,
      );

      // Lats at the top level take the accent.
      expect(colored, contains('id="lats"><path d="M0 0h1v1z" fill="#3d7bff"'));
      // Calves were not trained, hands are no muscle group: both grey.
      expect(
        colored,
        contains('id="gastrocnemius"><path d="M2 2h1v1z" fill="#2a2a2f"'),
      );
      expect(
          colored, contains('id="hands"><path d="M4 4h1v1z" fill="#2a2a2f"'));
      // The outline keeps no fill and a hairline of its own.
      expect(
        colored,
        contains('id="body"><path d="M6 6h1v1z" fill="none" stroke="#3a3a40"'),
      );
      // The gaps between muscles are the panel's colour.
      expect(colored, contains('stroke="#1c1c20"'));
    });
  });
}
