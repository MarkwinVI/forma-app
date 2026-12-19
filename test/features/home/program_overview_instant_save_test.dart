import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/training_program_model.dart';
import 'package:forma_app/features/home/program_overview_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

TrainingProgramLogicSnapshot _snapshot({int frequencyPerWeek = 3}) =>
    TrainingProgramLogicSnapshot(
      program: UserTrainingProgram(
        id: 'p1',
        userId: 'u1',
        programType: TrainingProgramType.fullBody,
        scheduleVariant: 'full_body_3x',
        frequencyPerWeek: frequencyPerWeek,
        variationRules: const {'session_items_v1': <String, dynamic>{}},
        isActive: true,
      ),
      state: const UserTrainingProgramState(
        id: 's1',
        programId: 'p1',
        userId: 'u1',
        nextStepIndex: 0,
        nextSessionType: TrainingSessionType.fullBody,
      ),
      branchSelections: const {},
      repGoalProfile: RepGoalProfile.balanced,
      masteryTargets: MasteryTargetSettings.defaults,
    );

/// A setting picked on the Program tab shows at once; its save follows.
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

  /// Every save the page asked for: the frequency it carried, and the
  /// completer the test settles it with.
  late List<(int?, Completer<void>)> saves;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    saves = [];
    await tester.pumpWidget(
      MaterialApp(
        home: ProgramOverviewView(
          initialLogic: _snapshot(),
          progressMap: const {},
          onSave: ({
            required programType,
            required branchSelections,
            required repGoalProfile,
            required sessionItemsConfig,
            frequencyPerWeek,
            setupAnswers,
          }) async {
            final done = Completer<void>();
            saves.add((frequencyPerWeek, done));
            await done.future;
            return _snapshot(frequencyPerWeek: frequencyPerWeek ?? 3);
          },
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pickFrequency(WidgetTester tester, int days) async {
    await tester.tap(find.text('Frequency'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$days').last);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('a new frequency shows before its save has landed',
      (tester) async {
    await pump(tester);
    expect(find.text('3× a week'), findsOneWidget);

    await pickFrequency(tester, 5);
    expect(saves, hasLength(1));
    expect(saves.single.$2.isCompleted, isFalse);
    expect(find.text('5× a week'), findsOneWidget);

    saves.single.$2.complete();
    await tester.pumpAndSettle();
    expect(find.text('5× a week'), findsOneWidget);
  });

  testWidgets('a save that fails puts the old value back, with Retry',
      (tester) async {
    await pump(tester);
    await pickFrequency(tester, 5);
    expect(find.text('5× a week'), findsOneWidget);

    saves.single.$2.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('3× a week'), findsOneWidget);
    expect(find.textContaining("Couldn't save that"), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('5× a week'), findsOneWidget);
    expect(saves, hasLength(2));
    saves.last.$2.complete();
    await tester.pumpAndSettle();
    expect(find.text('5× a week'), findsOneWidget);
  });

  testWidgets('two quick changes save in order and the last one stays',
      (tester) async {
    await pump(tester);
    await pickFrequency(tester, 5);
    await pickFrequency(tester, 2);
    expect(find.text('2× a week'), findsOneWidget);
    // The second waits its turn.
    expect(saves, hasLength(1));

    // The first save's answer must not put 5 back on the page.
    saves[0].$2.complete();
    await tester.pumpAndSettle();
    expect(saves, hasLength(2));
    expect(saves[1].$1, 2);
    expect(find.text('2× a week'), findsOneWidget);

    saves[1].$2.complete();
    await tester.pumpAndSettle();
    expect(find.text('2× a week'), findsOneWidget);
  });
}
