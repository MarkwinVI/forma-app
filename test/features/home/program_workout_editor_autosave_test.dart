import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/catalog/skill_category_catalog.dart';
import 'package:forma_app/data/models/skill_track_model.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/program_workout_editor_view.dart';

/// Every edit to a workout saves itself: there is no Save to press, and
/// leaving asks nothing unless a save failed, which is the one time a
/// change is unsaved.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpEditor(
    WidgetTester tester, {
    required Future<void> Function(Map<String, dynamic>) onSave,
  }) async {
    tester.view.physicalSize = const Size(900 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ProgramWorkoutEditorView(
                      sessionType: TrainingSessionType.pull,
                      programType: TrainingProgramType.pushPull,
                      branchSelections: const {},
                      progressMap: const {},
                      sessionItemsConfig: const {},
                      skillTracks: [
                        SkillTrack(
                          skillCategoryId: SkillCategoryCatalog.pullupsId,
                          branchId: 'weighted',
                          included: true,
                          updatedAt: DateTime(2026, 8, 17),
                        ),
                      ],
                      onSave: onSave,
                    ),
                  ),
                ),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    // The route transition, then the editor's own first frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> removeRow(WidgetTester tester, String name) async {
    await tester.tap(find.bySemanticsLabel('Options for $name').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
  }

  Future<void> tapBack(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
  }

  testWidgets('an untouched editor saves nothing and pops straight back',
      (tester) async {
    var saves = 0;
    await pumpEditor(tester, onSave: (_) async => saves++);

    expect(find.text('Save Pull'), findsNothing);
    await tapBack(tester);
    expect(find.text('Open editor'), findsOneWidget);
    expect(saves, 0);
  });

  testWidgets('removing a row saves the list without it, with no button',
      (tester) async {
    final saved = <Map<String, dynamic>>[];
    await pumpEditor(tester, onSave: (config) async => saved.add(config));

    await removeRow(tester, 'Bicep Curl (Dumbbell)');
    expect(find.text('Bicep Curl (Dumbbell)'), findsNothing);
    expect(find.text('Save Pull'), findsNothing);

    expect(saved, hasLength(1));
    final day = programDayConfig(saved.single, TrainingSessionType.pull)!;
    final names = [
      for (final item in day['strength'] as List) (item as Map)['name'],
    ];
    expect(names, isNot(contains('Bicep Curl (Dumbbell)')));
    expect(names, isNotEmpty);
  });

  testWidgets('leaving after an edit asks nothing', (tester) async {
    await pumpEditor(tester, onSave: (_) async {});

    await removeRow(tester, 'Bicep Curl (Dumbbell)');
    await tapBack(tester);

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Open editor'), findsOneWidget);
  });

  testWidgets('a save that fails says so and offers a retry', (tester) async {
    var attempts = 0;
    await pumpEditor(
      tester,
      onSave: (_) async {
        attempts++;
        if (attempts == 1) throw Exception('offline');
      },
    );

    await removeRow(tester, 'Bicep Curl (Dumbbell)');
    expect(find.textContaining("Couldn't save Pull"), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

  testWidgets('a failed save cannot be left behind without being told',
      (tester) async {
    var attempts = 0;
    await pumpEditor(
      tester,
      onSave: (_) async {
        attempts++;
        if (attempts < 3) throw Exception('offline');
      },
    );
    await removeRow(tester, 'Bicep Curl (Dumbbell)');

    // Back holds the page and says the edit is not kept.
    await tapBack(tester);
    expect(find.text('Open editor'), findsNothing);
    expect(find.text('Your changes to Pull aren’t saved'), findsOneWidget);

    // Trying again and failing asks again; succeeding leaves.
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Your changes to Pull aren’t saved'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 3);
    expect(find.text('Open editor'), findsOneWidget);
  });

  testWidgets('Leave goes without the failed save', (tester) async {
    var attempts = 0;
    await pumpEditor(
      tester,
      onSave: (_) async {
        attempts++;
        throw Exception('offline');
      },
    );
    await removeRow(tester, 'Bicep Curl (Dumbbell)');
    await tapBack(tester);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();

    expect(find.text('Open editor'), findsOneWidget);
    expect(attempts, 1);
  });

  testWidgets('Back during a save that then fails does not leave',
      (tester) async {
    await pumpEditor(
      tester,
      onSave: (_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        throw Exception('offline');
      },
    );
    await tester.tap(
      find.bySemanticsLabel('Options for Bicep Curl (Dumbbell)').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('Open editor'), findsNothing);
    expect(find.text('Your changes to Pull aren’t saved'), findsOneWidget);
  });

  testWidgets('Back during a slow save says Saving, then leaves',
      (tester) async {
    await pumpEditor(
      tester,
      onSave: (_) => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.tap(
      find.bySemanticsLabel('Options for Bicep Curl (Dumbbell)').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump();
    // Nothing for a save that is about to land.
    expect(find.text('Saving…'), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Saving…'), findsOneWidget);
    expect(find.text('Open editor'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open editor'), findsOneWidget);
  });

  testWidgets('a save that hangs counts as failed after ten seconds',
      (tester) async {
    await pumpEditor(
      tester,
      onSave: (_) => Future<void>.delayed(const Duration(minutes: 5)),
    );
    await tester.tap(
      find.bySemanticsLabel('Options for Bicep Curl (Dumbbell)').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Your changes to Pull aren’t saved'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Your changes to Pull aren’t saved'), findsOneWidget);
    expect(find.text('Saving…'), findsNothing);

    // Let the abandoned request's timer run out before the test ends.
    await tester.pump(const Duration(minutes: 5));
  });
}
