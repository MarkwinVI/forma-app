import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/widgets/rest_day_view.dart';
import 'package:forma_app/features/home/widgets/today_workout_card.dart';
import 'package:forma_app/features/home/widgets/train_day_page.dart';
import 'package:forma_app/features/home/widgets/workout_done_burst.dart';

/// The Train tab's day with the page to itself: no card, the content
/// taking the room, the one action on the bottom edge.
void main() {
  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(393 * 3, 700 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(20), child: page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
  }

  const rows = [
    TodayWorkoutRow(
      exerciseId: 'scap',
      name: 'Scapular Pull Ups',
      previousLabel: '',
      changeLabel: '',
      changeDir: 0,
    ),
    TodayWorkoutRow(
      exerciseId: 'row',
      name: 'Inverted Row',
      previousLabel: '',
      changeLabel: '',
      changeDir: 0,
    ),
  ];

  testWidgets('a workout lists every exercise and starts from the bottom',
      (tester) async {
    var started = 0;
    TodayWorkoutRow? opened;
    await pump(
      tester,
      TrainDayPage(
        kicker: 'TODAY',
        body: TrainDayWorkout(
          title: 'Full Body',
          meta: '2 exercises',
          rows: rows,
          onRowTap: (row) => opened = row,
        ),
        action: TrainDayButton(label: 'Start', onTap: () => started++),
      ),
    );

    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('Full Body'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('Scapular Pull Ups'), findsOneWidget);
    expect(find.text('Inverted Row'), findsOneWidget);
    // The whole list is here: no count of the rest, no button to show it.
    expect(find.textContaining('more'), findsNothing);
    expect(find.bySemanticsLabel('Show the full workout'), findsNothing);

    // A row opens its exercise.
    await tester.tap(find.text('Inverted Row'));
    expect(opened?.exerciseId, 'row');

    // Start sits under the list, on the page's bottom edge.
    final start = tester.getRect(find.text('Start'));
    final last = tester.getRect(find.text('Inverted Row'));
    expect(start.top, greaterThan(last.bottom));
    await tester.tap(find.text('Start'));
    expect(started, 1);
  });

  testWidgets('a finished day reads like the rest day: label, then title',
      (tester) async {
    var viewed = 0;
    await pump(
      tester,
      TrainDayPage(
        kicker: 'TODAY',
        body: const TrainDayDone(
          label: 'WORKOUT FINISHED',
          title: 'Done for today',
        ),
        action: TrainDayButton(
          label: 'View workout',
          quiet: true,
          onTap: () => viewed++,
        ),
      ),
    );

    expect(find.byType(WorkoutDoneBurst), findsOneWidget);
    final label = tester.getRect(find.text('WORKOUT FINISHED'));
    final title = tester.getRect(find.text('Done for today'));
    expect(label.bottom, lessThanOrEqualTo(title.top));
    // Both are centred on the page.
    expect(label.center.dx, moreOrLessEquals(title.center.dx, epsilon: 1));

    await tester.tap(find.text('View workout'));
    expect(viewed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a complete week wears the still check', (tester) async {
    await pump(
      tester,
      const TrainDayPage(
        kicker: 'THIS WEEK',
        body: TrainDayDone(
          label: 'WEEK COMPLETE',
          title: 'All 3 training days done',
          celebrate: false,
        ),
      ),
    );

    expect(find.byType(WorkoutDoneBurst), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('All 3 training days done'), findsOneWidget);
  });

  testWidgets('a rest day fills the page and keeps Start today',
      (tester) async {
    var started = 0;
    await pump(
      tester,
      TrainDayPage(
        kicker: 'TODAY',
        kickerRight: 'REST DAY',
        body: RestDayView(
          contained: true,
          fill: true,
          nextTitle: 'Full Body',
          nextWhen: 'tomorrow',
          onStartToday: () => started++,
        ),
      ),
    );

    expect(find.text('REST DAY'), findsOneWidget);
    expect(find.text('RECOVERY'), findsOneWidget);
    expect(find.text('TOMORROW'), findsOneWidget);
    await tester.tap(find.text('Start today'));
    expect(started, 1);
    expect(tester.takeException(), isNull);
  });
}
