import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/progress/widgets/skill_tree_figure.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel_panels.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel_screen.dart';

List<WheelNode> _steps(String prefix, List<WheelNodeState> states) => [
      for (var i = 0; i < states.length; i++)
        WheelNode(
          exerciseId: '$prefix-$i',
          name: '$prefix step $i',
          state: states[i],
        ),
    ];

const _locked = WheelNodeState.locked;
const _mastered = WheelNodeState.mastered;
const _active = WheelNodeState.active;

/// A tree shaped like Pull-ups: four foundation steps, four branches.
WheelFamily _pullups({
  List<WheelNodeState> trunk = const [_mastered, _mastered, _mastered, _active],
  List<WheelNodeState> weighted = const [
    _locked,
    _locked,
    _locked,
    _locked,
    _locked,
    _locked,
    _locked,
  ],
}) =>
    WheelFamily(
      categoryId: 'pullups',
      title: 'Pullups',
      trunk: _steps('Trunk', trunk),
      branches: [
        WheelBranch(
            id: 'l_sit',
            label: 'L-Sit',
            steps: _steps('Lsit', const [_locked, _locked])),
        WheelBranch(
            id: 'close_grip',
            label: 'Close Grip',
            steps: _steps('Grip', List.filled(6, _locked))),
        WheelBranch(
            id: 'weighted',
            label: 'Weighted',
            steps: _steps('Weighted', weighted)),
        WheelBranch(
            id: 'one_arm',
            label: 'One Arm',
            steps: _steps('Arm', List.filled(4, _locked))),
      ],
    );

/// The real Pull-ups tree's chart levels, step by step.
WheelFamily _levelledPullups({bool training = true}) {
  List<WheelNode> steps(String prefix, List<int> levels,
          {List<WheelNodeState>? states}) =>
      [
        for (var i = 0; i < levels.length; i++)
          WheelNode(
            exerciseId: '$prefix-$i',
            name: '$prefix step $i',
            state: states?[i] ?? _locked,
            chartLevel: levels[i],
          ),
      ];
  return WheelFamily(
    categoryId: 'pullups',
    title: 'Pullups',
    trunk: steps('Trunk', const [
      1,
      2,
      2,
      3
    ], states: [
      _mastered,
      _mastered,
      _mastered,
      training ? _active : _mastered,
    ]),
    branches: [
      WheelBranch(
          id: 'l_sit', label: 'L-Sit', steps: steps('Lsit', const [4, 5])),
      WheelBranch(
          id: 'close_grip',
          label: 'Close Grip',
          steps: steps('Grip', const [3, 4, 6, 7, 7, 8])),
      WheelBranch(
          id: 'weighted',
          label: 'Weighted',
          steps: steps('Weighted', const [4, 5, 6, 7, 8, 9, 10])),
      WheelBranch(
          id: 'one_arm',
          label: 'One Arm',
          steps: steps('Arm', const [6, 8, 8, 9])),
    ],
  );
}

void main() {
  group('SkillTreeLayout with difficulty levels', () {
    const size = Size(390, 520);

    test('names the levels the tree passes through, lowest first', () {
      final layout = SkillTreeLayout(_levelledPullups(), size);
      expect(
        layout.bands.map((b) => b.level),
        SkillLevel.values,
      );
      // They stack from the foot with nothing between them.
      for (var i = 1; i < layout.bands.length; i++) {
        expect(layout.bands[i].bottom, layout.bands[i - 1].top);
        expect(layout.bands[i].top, lessThan(layout.bands[i].bottom));
      }
      // Pull-up, the step in training, is intermediate.
      expect(layout.bands.map((b) => b.current), [false, true, false, false]);
    });

    test('every step sits inside its own level', () {
      final family = _levelledPullups();
      final layout = SkillTreeLayout(family, size);
      for (var i = 0; i < family.flat.length; i++) {
        final y = layout.points[i].dy;
        final level = SkillLevel.of(family.flat[i].chartLevel!).index;
        final band = layout.bands[level];
        expect(y, inExclusiveRange(band.top, band.bottom));
      }
    });

    test('a branch that starts hard starts high', () {
      final family = _levelledPullups();
      final layout = SkillTreeLayout(family, size);
      // One Arm's first step is advanced; Weighted's is intermediate like
      // the fork, a row above it.
      final oneArmFirst = layout.points[layout.branchStarts[3]];
      final weightedFirst = layout.points[layout.branchStarts[2]];
      expect(layout.fork.dy - weightedFirst.dy, closeTo(layout.step, 0.01));
      expect(layout.fork.dy - oneArmFirst.dy, closeTo(layout.step * 3, 0.01));
    });

    test('the tree keeps the whole width, its trunk in the centre', () {
      final layout = SkillTreeLayout(_levelledPullups(), size);
      expect(layout.points.first.dx, 195);
      // The first branch's column is the page's first quarter, not pushed
      // right by the level names.
      final firstTip = layout.points[layout.branchStarts[1] - 1];
      expect(firstTip.dx, closeTo(390 / 8, 0.01));
      for (final p in layout.points) {
        expect(p.dy, inInclusiveRange(0, size.height));
      }
    });

    test('a step easier than the one before it is not drawn below it', () {
      WheelNode step(int i, int level) => WheelNode(
            exerciseId: 's$i',
            name: 'Step $i',
            state: _locked,
            chartLevel: level,
          );
      final family = WheelFamily(
        categoryId: 'core',
        title: 'Core',
        trunk: [step(0, 4), step(1, 1), step(2, 9)],
        branches: const [],
      );
      final layout = SkillTreeLayout(family, size);
      expect(layout.points[1].dy, lessThan(layout.points[0].dy));
      expect(layout.points[2].dy, lessThan(layout.points[1].dy));
      // Nothing is beginner or advanced here, so those are not named.
      expect(layout.bands.map((b) => b.level),
          [SkillLevel.intermediate, SkillLevel.elite]);
    });

    test('with no chart level known there are no levels', () {
      final layout = SkillTreeLayout(_pullups(), size);
      expect(layout.bands, isEmpty);
      expect(layout.points.first.dx, 195);
    });

    testWidgets('the figure paints with its levels', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 520,
            child: SkillTreeFigure(family: _levelledPullups(), focus: 3),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(find.byType(SkillTreeFigure), findsOneWidget);
    });
  });

  group('SkillTreeLayout', () {
    const size = Size(390, 420);

    test('the trunk rises straight up from the foot of the figure', () {
      final layout = SkillTreeLayout(_pullups(), size);
      for (var i = 0; i < 4; i++) {
        expect(layout.points[i].dx, 195);
      }
      expect(layout.points[0].dy, greaterThan(layout.points[3].dy));
      expect(layout.fork, layout.points[3]);
    });

    test('every branch ends in its own column, above the fork', () {
      final family = _pullups();
      final layout = SkillTreeLayout(family, size);
      final tips = [
        for (var j = 0; j < family.branches.length; j++)
          layout.points[
              layout.branchStarts[j] + family.branches[j].steps.length - 1],
      ];
      for (var j = 1; j < tips.length; j++) {
        expect(tips[j].dx - tips[j - 1].dx, greaterThan(80));
      }
      for (final tip in tips) {
        expect(tip.dy, lessThan(layout.fork.dy));
        expect(tip.dx, inInclusiveRange(0, size.width));
        expect(tip.dy, greaterThanOrEqualTo(28));
      }
    });

    test('the whole tree fits the height it is given', () {
      final layout = SkillTreeLayout(_pullups(), const Size(390, 260));
      for (final point in layout.points) {
        expect(point.dy, inInclusiveRange(0, 260));
      }
    });

    test('no branch is chosen while the tree is still on its trunk', () {
      expect(SkillTreeLayout(_pullups(), size).chosenBranch, isNull);
    });

    test('the branch holding the step in training is the chosen one', () {
      final family = _pullups(
        trunk: const [_mastered, _mastered, _mastered, _mastered],
        weighted: const [
          _mastered,
          _active,
          _locked,
          _locked,
          _locked,
          _locked,
          _locked,
        ],
      );
      expect(SkillTreeLayout(family, size).chosenBranch, 2);
    });

    test('a tree with no branches is a single line of steps', () {
      final family = WheelFamily(
        categoryId: 'planche',
        title: 'Planche',
        trunk: _steps('Planche', List.filled(10, _locked)),
        branches: const [],
      );
      final layout = SkillTreeLayout(family, size);
      expect(layout.points, hasLength(10));
      expect(layout.branchStarts, isEmpty);
      expect(layout.points.last.dy, greaterThanOrEqualTo(0));
    });

    test('a tap finds the step under it and nothing far from any step', () {
      final layout = SkillTreeLayout(_pullups(), size);
      expect(layout.stepAt(layout.points[5] + const Offset(6, -6)), 5);
      expect(layout.stepAt(const Offset(4, 400)), isNull);
    });
  });

  group('the way between the wheel and a tree', () {
    Widget screen() => MaterialApp(
          home: Scaffold(
            body: SkillWheelScreen(
              families: [
                _pullups(),
                WheelFamily(
                  categoryId: 'rows',
                  title: 'Rows',
                  trunk: _steps('Rows', const [_active, _locked]),
                  branches: const [],
                ),
              ],
              activeCategoryIds: const {'pullups', 'rows'},
              initialCategoryId: 'pullups',
              onOpenExercise: (_) {},
            ),
          ),
        );

    double opacityOver(WidgetTester tester, Finder finder) => tester
        .widgetList<Opacity>(
            find.ancestor(of: finder, matching: find.byType(Opacity)))
        .fold(1.0, (all, o) => all * o.opacity);

    testWidgets('opening fades the wheel out as the tree comes in',
        (tester) async {
      await tester.pumpWidget(screen());
      await tester.pump();
      // Midway both are on the page, each partly there.
      await tester.pump(const Duration(milliseconds: 230));
      expect(find.byType(SkillWheel), findsOneWidget);
      expect(find.byType(SkillTreeFigure), findsOneWidget);
      expect(opacityOver(tester, find.byType(SkillWheel)), lessThan(1));
      expect(
        opacityOver(tester, find.byType(SkillTreeFigure)),
        inExclusiveRange(0, 1),
      );
      // At the end only the tree is.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(opacityOver(tester, find.byType(SkillTreeFigure)), 1);
      expect(find.byType(SkillWheel).hitTestable(), findsNothing);
    });

    testWidgets('back plays it in reverse and leaves the wheel standing',
        (tester) async {
      await tester.pumpWidget(screen());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 230));
      // On the way out the tree is still drawn, fading.
      expect(find.byType(SkillTreeFigure), findsOneWidget);
      expect(find.text('Skill Trees'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump();
      expect(find.byType(SkillTreeFigure), findsNothing);
      expect(opacityOver(tester, find.byType(SkillWheel)), 1);
    });

    testWidgets('with Reduce Motion the tree is simply there', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: screen(),
      ));
      await tester.pump();
      await tester.pump();
      expect(opacityOver(tester, find.byType(SkillTreeFigure)), 1);
      expect(find.byType(SkillWheel).hitTestable(), findsNothing);
    });
  });

  group('a focused tree on the screen', () {
    Future<void> open(WidgetTester tester, {int? pickedStep}) async {
      tester.view.physicalSize = const Size(393 * 3, 852 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SkillWheelScreen(
            families: [_pullups()],
            activeCategoryIds: const {'pullups'},
            initialCategoryId: 'pullups',
            isolatedTree: true,
            exitOnTreeBack: true,
            onBack: () {},
            onOpenExercise: (_) {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('shows the tree figure with the list resting under it',
        (tester) async {
      await open(tester);
      final figure = tester.getRect(find.byType(SkillTreeFigure));
      final list = tester.getRect(find.byType(WheelExerciseCard));
      // The figure has most of the page; the list starts below it.
      expect(figure.height, greaterThan(350));
      expect(list.top, greaterThanOrEqualTo(figure.bottom));
      // The wheel is out of the layout while a tree is open.
      expect(find.byType(SkillWheel).hitTestable(), findsNothing);
    });

    testWidgets('scrolling the list raises it over the figure', (tester) async {
      await open(tester);
      final before = tester.getRect(find.byType(WheelExerciseCard));
      final gesture = await tester.startGesture(before.center);
      for (var i = 0; i < 15; i++) {
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Under the finger the sheet follows the scroll.
      expect(
        tester.getRect(find.byType(WheelExerciseCard)).top,
        lessThan(before.top - 250),
      );
      await gesture.up();
      // Let go past halfway, it carries on to the top.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final after = tester.getRect(find.byType(WheelExerciseCard));
      // Fully raised: just under the header, the figure covered.
      expect(after.top, lessThan(120));
    });

    testWidgets('a tap on the handle raises the list, and another lowers it',
        (tester) async {
      await open(tester);
      final rest = tester.getRect(find.byType(WheelExerciseCard)).top;
      await tester.tap(find.bySemanticsLabel('Exercise list'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getRect(find.byType(WheelExerciseCard)).top, lessThan(120));
      await tester.tap(find.bySemanticsLabel('Exercise list'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.getRect(find.byType(WheelExerciseCard)).top,
        moreOrLessEquals(rest, epsilon: 1),
      );
    });

    testWidgets('a tap on a step of the figure opens that step',
        (tester) async {
      await open(tester);
      final figure = tester.getRect(find.byType(SkillTreeFigure));
      final layout = SkillTreeLayout(_pullups(), figure.size);
      // The first foundation step, at the foot of the trunk.
      await tester.tapAt(figure.topLeft + layout.points[0]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Full details'), findsOneWidget);
    });
  });
}
