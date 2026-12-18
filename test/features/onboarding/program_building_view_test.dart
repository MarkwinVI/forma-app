import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/models/equipment_model.dart';
import 'package:forma_app/features/onboarding/program_building_scenes.dart';
import 'package:forma_app/features/onboarding/program_building_view.dart';
import 'package:forma_app/features/onboarding/program_decisions.dart';
import 'package:forma_app/features/onboarding/program_setup_steps.dart';
import 'package:forma_app/features/progress/skill_wheel_bundle.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel.dart';

ProgramSetupResult _result({
  int days = 3,
  EquipmentAnswer equipment = EquipmentAnswer.fullGym,
}) =>
    ProgramSetupResult(
      daysPerWeek: days,
      split: splitForDays(days),
      equipment: equipment,
      bodyweightKg: 80,
      startingStrength: const {},
    );

SkillWheelBundle _bundle() => SkillWheelBundle(
      progressMap: const {},
      progressEntries: const {},
      skillTracks: const [],
      logicSnapshot: null,
      now: DateTime(2026, 9, 7),
      pastWorkouts: const [],
      families: [
        WheelFamily(
          categoryId: 'a',
          title: 'Pullups',
          trunk: const [
            WheelNode(
              exerciseId: 'a-0',
              name: 'Dead hang',
              state: WheelNodeState.active,
            ),
          ],
          branches: const [],
        ),
      ],
      journeyByCategory: const {},
      performance: null,
    );

void main() {
  group('the words', () {
    ProgramDecision split(int days) => programDecisions(_result(days: days))[0];
    ProgramDecision gear(EquipmentAnswer answer) =>
        programDecisions(_result(equipment: answer))[1];

    test('the split follows the number of days', () {
      expect(split(1).done, 'Full-body training, 1 day a week');
      expect(split(1).why, startsWith('With 1 workout a week,'));
      expect(split(3).done, 'Full-body training, 3 days a week');
      expect(split(5).done, 'Push/pull training, 5 days a week');
      expect(
        split(5).why,
        'With 5 workouts a week, a push/pull split lets one half recover '
        'while you train the other.',
      );
    });

    test('the equipment line only promises what is true', () {
      expect(gear(EquipmentAnswer.fullGym).done, 'Built for your gym');
      expect(
        gear(EquipmentAnswer.some(
          {EquipmentItem.pullUpBar, EquipmentItem.dipBars},
        )).why,
        'All you need is your pull-up bar, dip bars and bodyweight.',
      );
      expect(
        gear(EquipmentAnswer.some({EquipmentItem.pullUpBar})).why,
        'All you need is your pull-up bar, bodyweight and two chairs for '
        'dips.',
      );
      // Nothing to hang from: it says so rather than "all you need".
      final kettlebell = gear(EquipmentAnswer.some({EquipmentItem.kettlebell}));
      expect(kettlebell.why, contains('You will need a bar'));
      expect(kettlebell.why, isNot(contains('All you need')));
      expect(gear(EquipmentAnswer.none).done, 'Mostly bodyweight');
      // A barbell at home is not "no gym required" bodyweight work.
      expect(
        gear(EquipmentAnswer.some({EquipmentItem.barbell})).why,
        contains('barbell'),
      );
    });

    test('a tile never drops something the user has', () {
      for (final items in [
        for (final item in EquipmentItem.values) {item},
        EquipmentItem.values.toSet(),
      ]) {
        final tiles = equipmentTiles(EquipmentAnswer.some(items));
        expect(tiles, hasLength(4));
        expect(tiles.where((tile) => tile.kept), isNotEmpty);
        expect(tiles.map((tile) => tile.label).toSet(), hasLength(4));
        for (final tile in tiles.where((tile) => !tile.kept)) {
          expect(items.map((item) => item.label), isNot(contains(tile.label)));
        }
      }
      expect(
        equipmentTiles(EquipmentAnswer.fullGym).every((tile) => tile.kept),
        isTrue,
      );
    });
  });

  group('the screen', () {
    late StateSetter update;
    late bool saved;
    late SkillWheelBundle? bundle;
    late int continued;

    Future<void> pump(
      WidgetTester tester, {
      bool isSaved = true,
      bool withWheel = true,
      bool still = false,
      double textScale = 1,
      Size size = const Size(393, 852),
      EquipmentAnswer equipment = EquipmentAnswer.fullGym,
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      saved = isSaved;
      bundle = isSaved && withWheel ? _bundle() : null;
      continued = 0;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(textScale),
            ),
            child: StatefulBuilder(builder: (context, setState) {
              update = setState;
              return ProgramBuildingView(
                result: _result(equipment: equipment),
                saved: saved,
                bundle: bundle,
                onContinue: () => continued++,
              );
            }),
          ),
        ),
      ));
    }

    Future<void> run(WidgetTester tester, int milliseconds) async {
      for (var t = 0; t < milliseconds; t += 100) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('plays the four decisions, then lists what they became',
        (tester) async {
      await pump(tester);
      await run(tester, 3500);
      expect(find.text('Choosing your training split'), findsOneWidget);
      expect(find.text('Push / pull'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      await run(tester, 1500);
      expect(find.text('Adapting to your equipment'), findsOneWidget);
      await run(tester, 3400);
      expect(find.text('Balancing your training'), findsOneWidget);
      await run(tester, 3200);
      expect(find.text('Finding your starting level'), findsOneWidget);
      expect(find.byType(SkillWheel), findsOneWidget);
      await run(tester, 4600);

      expect(find.text('Building your program'), findsNothing);
      expect(find.text('Your program is ready'), findsOneWidget);
      for (final heading in [
        'Full-body training, 3 days a week',
        'Built for your gym',
        'Balanced strength development',
        'Matched to your strength',
      ]) {
        expect(find.text(heading), findsOneWidget);
      }
      await tester.tap(find.text('Continue'));
      expect(continued, 1);
    });

    testWidgets('waits for a slow save before drawing the wheel',
        (tester) async {
      await pump(tester, isSaved: false);
      await run(tester, 20000);
      expect(find.text('Balancing your training'), findsOneWidget);
      // Impatient taps do not skip past the save.
      await tester.tapAt(const Offset(200, 400));
      await run(tester, 500);
      expect(find.text('Balancing your training'), findsOneWidget);

      update(() {
        saved = true;
        bundle = _bundle();
      });
      await run(tester, 1000);
      expect(find.byType(SkillWheel), findsOneWidget);
    });

    testWidgets('without a wheel it goes from the balance to the summary',
        (tester) async {
      await pump(tester, withWheel: false);
      await run(tester, 12000);
      expect(find.text('Your program is ready'), findsOneWidget);
    });

    testWidgets('Reduce Motion waits for the save and shows no scenes',
        (tester) async {
      await pump(tester, isSaved: false, still: true);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Building your program'), findsOneWidget);
      expect(find.byType(SplitScene), findsNothing);
      update(() => saved = true);
      await tester.pumpAndSettle();
      expect(find.text('Your program is ready'), findsOneWidget);
    });

    testWidgets('fits a small phone at the largest text', (tester) async {
      await pump(tester, size: const Size(320, 568), textScale: 2);
      await run(tester, 17000);
      expect(tester.takeException(), isNull);
      expect(find.text('Continue').hitTestable(), findsOneWidget);
    });
  });
}
