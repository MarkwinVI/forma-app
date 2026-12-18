import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/services/train_tips_service.dart';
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
      targetLabel: '3 × 8',
      tag: TodayRowTag.levelUp,
      previousLabel: '',
      changeLabel: '',
      changeDir: 0,
    ),
    TodayWorkoutRow(
      exerciseId: 'row',
      name: 'Inverted Row',
      targetLabel: '3 × 10',
      previousLabel: '',
      changeLabel: '',
      changeDir: 0,
    ),
  ];

  testWidgets('Edit sits by the name; the tips come one after the other',
      (tester) async {
    var edits = 0;
    TrainTip? tip = TrainTip.why;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => TrainDayPage(
          body: TrainDayWorkout(
            title: 'Full Body',
            meta: 'Tuesday, 2 exercises',
            rows: rows,
            onEdit: () => edits++,
            tip: tip,
            onTipRead: (read) =>
                setState(() => tip = TrainTipsService.after(read)),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Edit'));
    expect(edits, 1);
    expect(find.text('Why these exercises?'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Why these exercises?'), findsNothing);
    expect(find.textContaining('Want something different?'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(TrainTipCard), findsNothing);
  });

  testWidgets('a workout lists every exercise and starts from the bottom',
      (tester) async {
    var started = 0;
    TodayWorkoutRow? opened;
    await pump(
      tester,
      TrainDayPage(
        body: TrainDayWorkout(
          title: 'Full Body',
          meta: 'Tuesday, 2 exercises',
          rows: rows,
          onRowTap: (row) => opened = row,
        ),
        action: TrainDayButton(label: 'Start', onTap: () => started++),
      ),
    );

    // Nothing on the page is set in capitals to say which day it is.
    expect(find.text('TODAY'), findsNothing);
    expect(find.text('Full Body'), findsOneWidget);
    expect(find.text('Tuesday, 2 exercises'), findsOneWidget);
    // A row moved onto by the program carries its tag inside its name.
    expect(
      find.textContaining('Scapular Pull Ups', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Level up'), findsOneWidget);
    expect(find.text('Inverted Row'), findsOneWidget);
    // Each row says what today asks of it, on the name's own line.
    expect(find.text('3 × 8'), findsOneWidget);
    final name = tester.getRect(find.text('Inverted Row'));
    final target = tester.getRect(find.text('3 × 10'));
    expect(target.left, greaterThan(name.left));
    expect(target.center.dy, moreOrLessEquals(name.center.dy, epsilon: 2));
    // Rows no longer end in a chevron.
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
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

  testWidgets('a finished day reads like the rest day: title, then a line',
      (tester) async {
    var viewed = 0;
    await pump(
      tester,
      TrainDayPage(
        body: const TrainDayDone(
          title: 'Done for today',
          line: 'Pull Day, 6 exercises',
        ),
        action: TrainDayButton(
          label: 'View workout',
          quiet: true,
          onTap: () => viewed++,
        ),
      ),
    );

    expect(find.byType(WorkoutDoneBurst), findsOneWidget);
    expect(find.text('WORKOUT FINISHED'), findsNothing);
    final title = tester.getRect(find.text('Done for today'));
    final line = tester.getRect(find.text('Pull Day, 6 exercises'));
    expect(title.bottom, lessThanOrEqualTo(line.top));
    // Both are centred on the page.
    expect(line.center.dx, moreOrLessEquals(title.center.dx, epsilon: 1));

    await tester.tap(find.text('View workout'));
    expect(viewed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rest day fills the page and keeps Start today',
      (tester) async {
    var started = 0;
    await pump(
      tester,
      TrainDayPage(
        body: const RestDayView(
          contained: true,
          fill: true,
          title: 'Rest day',
          line: 'Full Body is tomorrow',
        ),
        action: TrainDayButton(
          label: 'Start today',
          quiet: true,
          onTap: () => started++,
        ),
      ),
    );

    // The rings stay; the capitals around them do not.
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('Full Body is tomorrow'), findsOneWidget);
    expect(find.text('RECOVERY'), findsNothing);
    expect(find.text('TOMORROW'), findsNothing);
    final line = tester.getRect(find.text('Full Body is tomorrow'));
    expect(
        tester.getRect(find.text('Start today')).top, greaterThan(line.bottom));
    await tester.tap(find.text('Start today'));
    expect(started, 1);
    expect(tester.takeException(), isNull);
  });
}
