import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/weekly_quota.dart';
import 'package:forma_app/features/home/widgets/week_widgets.dart';

void main() {
  WeeklyQuota quota({required int done, int target = 3}) => WeeklyQuota(
        target: target,
        done: done,
        weekStart: DateTime(2026, 11, 9),
        daysLeft: 4,
      );

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Center(child: child))),
    );
  }

  testWidgets('the header counts training days and opens the schedule',
      (tester) async {
    var opened = 0;
    await pump(
      tester,
      WeekHeader(quota: quota(done: 1), onOpenSchedule: () => opened++),
    );

    expect(find.text('THIS WEEK'), findsNothing);
    // The count is a sentence, and says what it counts.
    final count = find.text('1 of 3 workouts this week', findRichText: true);
    expect(count, findsOneWidget);
    // It shares one line with the way into the schedule.
    final button = find.text('Edit schedule');
    expect(
      tester.getRect(button).center.dy,
      moreOrLessEquals(tester.getRect(count).center.dy, epsilon: 2),
    );
    await tester.tap(button);
    expect(opened, 1);
  });

  Future<void> openSchedule(
    WidgetTester tester, {
    ValueChanged<List<int>>? onReorder,
    ValueChanged<int>? onOpen,
  }) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showScheduleSheet(
            context,
            days: const [
              ScheduleSheetDay(label: 'TODAY', name: 'Push Day'),
              ScheduleSheetDay(
                label: 'TOMORROW',
                name: 'Rest day',
                isRest: true,
              ),
              ScheduleSheetDay(label: 'FRIDAY', name: 'Pull Day'),
            ],
            onReorder: onReorder ?? (_) {},
            onOpen: onOpen ?? (_) {},
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the schedule opens to be read: workouts lead to a preview',
      (tester) async {
    await openSchedule(tester);

    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('The next 7 days'), findsOneWidget);
    expect(find.text('Reorder'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('Rest day'), findsOneWidget);
    // A day off wears the moon; a workout ends in a chevron, not a handle.
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    // No second section, no footnote.
    expect(find.text('NEXT WEEK'), findsNothing);
    expect(find.textContaining('apply'), findsNothing);
  });

  testWidgets('read, a tap on a workout opens it; a day off does not',
      (tester) async {
    int? opened;
    await openSchedule(tester, onOpen: (position) => opened = position);

    await tester.tap(find.text('Rest day'));
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(find.text('Schedule'), findsOneWidget);

    await tester.tap(find.text('Pull Day'));
    await tester.pumpAndSettle();
    expect(opened, 2);
    expect(find.text('The next 7 days'), findsNothing);
  });

  testWidgets('read, a drag moves nothing', (tester) async {
    List<int>? order;
    await openSchedule(tester, onReorder: (value) => order = value);

    await tester.timedDrag(
      find.text('Push Day'),
      const Offset(0, 58),
      const Duration(milliseconds: 800),
    );
    await tester.pumpAndSettle();
    expect(order, isNull);
  });

  testWidgets('Reorder gives every item a handle, and Done takes them back',
      (tester) async {
    await openSchedule(tester);

    await tester.tap(find.text('Reorder'));
    await tester.pump();
    expect(find.text('Drag to reorder.'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Reorder'), findsNothing);
    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(3));
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(find.text('The next 7 days'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
  });

  testWidgets('reordering, a drag rearranges the list under the fixed days',
      (tester) async {
    List<int>? order;
    int? opened;
    await openSchedule(
      tester,
      onReorder: (value) => order = value,
      onOpen: (position) => opened = position,
    );
    await tester.tap(find.text('Reorder'));
    await tester.pump();

    // A tap leads nowhere while the list is being rearranged.
    await tester.tap(find.text('Pull Day'));
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(find.text('Schedule'), findsOneWidget);

    // Today's workout, dragged down past tomorrow's day off — by its
    // name, not the handle: the whole item drags.
    await tester.timedDrag(
      find.text('Push Day'),
      const Offset(0, 58),
      const Duration(milliseconds: 800),
    );
    await tester.pumpAndSettle();

    // The day off is today's now, and the workout tomorrow's.
    expect(order, [1, 0, 2]);
    final today = tester.getRect(find.text('TODAY'));
    final tomorrow = tester.getRect(find.text('TOMORROW'));
    expect(
      tester.getCenter(find.text('Rest day')).dy,
      moreOrLessEquals(today.center.dy, epsilon: 2),
    );
    expect(
      tester.getCenter(find.text('Push Day')).dy,
      moreOrLessEquals(tomorrow.center.dy, epsilon: 2),
    );

    // Back to reading, the new arrangement stays and opens by its day.
    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.tap(find.text('Push Day'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
