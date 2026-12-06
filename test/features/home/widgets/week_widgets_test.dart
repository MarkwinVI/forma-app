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

    expect(find.text('YOUR PROGRAM'), findsOneWidget);
    // The count is a sentence, and says what it counts.
    expect(
      find.text('Trained 1 of 3 days this week', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Schedule'));
    expect(opened, 1);
  });

  testWidgets('the schedule lists workouts, days off, and where the week ends',
      (tester) async {
    var openedNext = 0;
    var openedLater = 0;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showScheduleSheet(
            context,
            rows: [
              WeekSessionRow(
                label: 'TODAY',
                name: 'Push Day',
                state: WeekSessionState.next,
                number: 3,
                onTap: () => openedNext++,
              ),
              const WeekSessionRow(
                label: 'TOMORROW',
                name: 'Rest day',
                state: WeekSessionState.rest,
              ),
              WeekSessionRow(
                label: 'MONDAY',
                name: 'Pull Day',
                state: WeekSessionState.upcoming,
                number: 1,
                heading: 'NEXT WEEK',
                onTap: () => openedLater++,
              ),
            ],
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('The next 7 days'), findsOneWidget);
    expect(find.text('Rest day'), findsOneWidget);
    // A day off wears the moon, not a workout number.
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
    // The week's end is marked, and the count starts over after it.
    expect(find.text('NEXT WEEK'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    // No footnote under the list.
    expect(find.textContaining('A suggested rhythm'), findsNothing);

    // A later workout is a way out of the sheet too, into its preview.
    await tester.tap(find.text('Pull Day'));
    await tester.pumpAndSettle();
    expect(openedLater, 1);
    expect(openedNext, 0);
    expect(find.text('The next 7 days'), findsNothing);
  });
}
