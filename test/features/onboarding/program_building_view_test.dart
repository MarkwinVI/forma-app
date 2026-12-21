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
      expect(split(1).why, startsWith('With 1 workout a week,'));
      expect(split(3).why, contains('full-body routine'));
      expect(
        split(5).why,
        'With 5 workouts a week, a push/pull split lets one half recover '
        'while you train the other.',
      );
    });

    test('the equipment line only promises what is true', () {
      expect(gear(EquipmentAnswer.fullGym).why, contains('dumbbell'));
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
      expect(gear(EquipmentAnswer.none).why, startsWith('Mostly bodyweight'));
      // A barbell at home is not "no gym required" bodyweight work.
      expect(
        gear(EquipmentAnswer.some({EquipmentItem.barbell})).why,
        contains('barbell'),
      );
    });

    String message({int days = 3, required EquipmentAnswer equipment}) =>
        programMessage(_result(days: days, equipment: equipment))
            .map((sentence) => sentence.map((part) => part.text).join())
            .join(' ');

    test('the finished message names the answers it was built from', () {
      expect(
        message(
          equipment: EquipmentAnswer.some(
            {EquipmentItem.dipBars, EquipmentItem.pullUpBar},
          ),
        ),
        'You train 3 days a week, so we chose a full-body split. Every '
        'exercise fits your pull-up bar and dip bars, starts at your current '
        'strength, and keeps push, pull, legs and core in balance.',
      );
      expect(
        message(days: 5, equipment: EquipmentAnswer.fullGym),
        allOf(contains('5 days a week'), contains('push/pull split'),
            contains('fits your gym')),
      );
      expect(
        message(days: 1, equipment: EquipmentAnswer.none),
        allOf(contains('1 day a week'), contains('uses your bodyweight')),
      );
      // Too many to name.
      expect(
        message(equipment: EquipmentAnswer.some(EquipmentItem.values.toSet())),
        contains('fits your equipment,'),
      );
      // The answers are what is picked out.
      final bright = programMessage(_result())
          .expand((sentence) => sentence)
          .where((part) => part.bright)
          .map((part) => part.text);
      expect(bright, [
        '3 days a week',
        'full-body split',
        'your gym',
        'your current strength',
        'in balance',
      ]);
    });

    test('only an answer with nothing to hang from is told to get a bar', () {
      expect(needsABar(EquipmentAnswer.none), isTrue);
      expect(
        needsABar(EquipmentAnswer.some({EquipmentItem.kettlebell})),
        isTrue,
      );
      expect(needsABar(EquipmentAnswer.some({EquipmentItem.rings})), isFalse);
      expect(
        needsABar(EquipmentAnswer.some({EquipmentItem.pullUpBar})),
        isFalse,
      );
      expect(needsABar(EquipmentAnswer.some({EquipmentItem.barbell})), isFalse);
      expect(needsABar(EquipmentAnswer.fullGym), isFalse);
    });

    test('the tiles keep everything the user has and drop nothing of theirs',
        () {
      for (final items in [
        for (final item in EquipmentItem.values) {item},
        EquipmentItem.values.take(5).toSet(),
        EquipmentItem.values.take(7).toSet(),
        EquipmentItem.values.toSet(),
      ]) {
        final tiles = equipmentTiles(EquipmentAnswer.some(items));
        // Four large tiles, or full rows of three small ones.
        expect(tiles.length, items.length <= 4 ? 4 : anyOf(6, 9));
        expect(tiles.where((tile) => tile.kept), hasLength(items.length));
        expect(
            tiles.map((tile) => tile.label).toSet(), hasLength(tiles.length));
        for (final tile in tiles.where((tile) => !tile.kept)) {
          expect(
            items.map((item) => item.asset),
            isNot(contains(tile.asset)),
          );
        }
      }
      expect(
        equipmentTiles(EquipmentAnswer.fullGym).map((tile) => tile.state),
        everyElement(EquipmentTileState.kept),
      );
    });

    test('with nothing, bodyweight is kept and the bar is asked for', () {
      final tiles = equipmentTiles(EquipmentAnswer.none);
      expect(tiles.map((tile) => (tile.label, tile.state)), [
        ('Bodyweight', EquipmentTileState.kept),
        ('Pull-up bar', EquipmentTileState.needed),
        ('Barbell', EquipmentTileState.dropped),
        ('Dumbbells', EquipmentTileState.dropped),
      ]);
      // A bar of their own is kept, not asked for.
      expect(
        equipmentTiles(EquipmentAnswer.some({EquipmentItem.pullUpBar}))
            .where((tile) => tile.state == EquipmentTileState.needed),
        isEmpty,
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
      expect(find.text('BUILDING YOUR PROGRAM'), findsOneWidget);
      // The three splits are named in turn; the one chosen is named again
      // where it lands.
      expect(find.text('Push / pull'), findsOneWidget);
      expect(find.text('Full body'), findsNWidgets(2));
      expect(find.text('Continue'), findsNothing);
      await run(tester, 1500);
      expect(find.text('Adapting to your equipment'), findsOneWidget);
      await run(tester, 3400);
      expect(find.text('Balancing your training'), findsOneWidget);
      await run(tester, 3200);
      expect(find.text('Finding your starting level'), findsOneWidget);
      expect(find.byType(SkillWheel), findsOneWidget);
      await run(tester, 4600);

      expect(find.text('BUILDING YOUR PROGRAM'), findsNothing);
      expect(find.text('Your program is ready'), findsOneWidget);
      expect(
        find.textContaining(
          'You train 3 days a week, so we chose a full-body split.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('fits your gym', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('You will need a bar for pull-ups and rows.'),
          findsNothing);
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

    testWidgets('the summary says so when the program still wants a bar',
        (tester) async {
      await pump(tester, still: true, equipment: EquipmentAnswer.none);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('uses your bodyweight', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('You will need a bar for pull-ups and rows.'),
          findsOneWidget);
    });

    testWidgets('many things at home fit as rows of small tiles',
        (tester) async {
      await pump(
        tester,
        equipment: EquipmentAnswer.some(EquipmentItem.values.toSet()),
      );
      await run(tester, 5500);
      expect(find.text('Adapting to your equipment'), findsOneWidget);
      expect(find.text('Weighted vest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a small phone at the largest text', (tester) async {
      await pump(tester, size: const Size(320, 568), textScale: 2);
      await run(tester, 17000);
      expect(tester.takeException(), isNull);
      expect(find.text('Continue').hitTestable(), findsOneWidget);
    });
  });
}
