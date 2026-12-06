import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/widgets/program_workout_sheet.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    VoidCallback? onStart,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showProgramWorkoutSheet(
                context,
                kicker: 'YOUR PROGRAM · FRIDAY',
                title: 'Pull Day',
                meta: '2 exercises',
                rows: const [
                  ProgramSheetRow(name: 'Scapular Pull Ups'),
                  ProgramSheetRow(name: 'Inverted Row'),
                ],
                onStart: onStart,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a scheduled workout previews its exercises and can be started',
      (tester) async {
    var started = 0;
    await open(tester, onStart: () => started++);

    expect(find.text('YOUR PROGRAM · FRIDAY'), findsOneWidget);
    expect(find.text('Pull Day'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('Scapular Pull Ups'), findsOneWidget);
    expect(find.text('Inverted Row'), findsOneWidget);

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(started, 1);
    // Start leaves the sheet behind.
    expect(find.text('Pull Day'), findsNothing);
  });

  testWidgets('with nothing to start, the sheet is the list alone',
      (tester) async {
    await open(tester);

    expect(find.text('Inverted Row'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
  });
}
