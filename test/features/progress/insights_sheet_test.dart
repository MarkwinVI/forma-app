import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/progress/performance_overview.dart';
import 'package:forma_app/features/progress/widgets/insights_panel.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<WheelFamily> _families() => [
      for (final id in ['a', 'b', 'c'])
        WheelFamily(
          categoryId: id,
          title: 'Tree $id',
          trunk: [
            WheelNode(
              exerciseId: '$id-0',
              name: 'Tree $id step 0',
              state: WheelNodeState.active,
            ),
          ],
          branches: const [],
        ),
    ];

Widget _screen() => MaterialApp(
      home: Scaffold(
        body: SkillWheelScreen(
          families: _families(),
          onOpenExercise: (_) {},
          performance: const PerformanceOverview(
            rows: [
              PerformanceRowData(
                exerciseId: 'pullup',
                exerciseName: 'Assisted Pull-up',
                isTimed: false,
                bestValue: 21,
                delta: 4,
                daysTrained: 2,
              ),
            ],
          ),
          now: DateTime(2026, 12, 8, 18),
        ),
      ),
    );

/// How far up the screen the sheet's Insights title sits.
double _titleTop(WidgetTester tester) =>
    tester.getTopLeft(find.text('Trends')).dy;

/// The bar's opacity: 1 at rest, 0 once the sheet is up.
double _barOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(
        of: find.byType(InsightsStreakBar),
        matching: find.byType(Opacity),
      ),
    )
    .opacity;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('at rest the sheet sits under the wheel with the streak bar',
      (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('Trends'), findsOneWidget);
    expect(find.text('No streak yet'), findsOneWidget);
    expect(_barOpacity(tester), 1);
    // Below the header and the wheel band, not over them.
    expect(_titleTop(tester), greaterThan(300));
  });

  testWidgets('tapping the streak bar raises the sheet to Activity',
      (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('No streak yet'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    // The bar has faded out and no longer takes taps.
    expect(_barOpacity(tester), 0);
    // The sheet covers the wheel with Activity at its top: unscrolled it
    // would sit about 190 down, under the trends.
    final activityTop = tester.getTopLeft(find.text('Activity')).dy;
    expect(activityTop, lessThan(60));
    expect(find.bySemanticsLabel('Collapse insights'), findsOneWidget);
  });

  testWidgets('Activity arrives with the sheet, not after it', (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('No streak yet'));
    await tester.pump();
    // Halfway up the list is already on its way.
    await tester.pump(const Duration(milliseconds: 170));
    final list = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.text('Activity'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(list.position.pixels, greaterThan(0));

    // One frame past the sheet's own 340 ms, Activity is in place.
    await tester.pump(const Duration(milliseconds: 190));
    expect(tester.getTopLeft(find.text('Activity')).dy, lessThan(60));
    expect(tester.takeException(), isNull);
    await _settle(tester);
  });

  testWidgets('the chevron raises the sheet with trends first, then lowers it',
      (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));
    final resting = _titleTop(tester);

    await tester.tap(find.bySemanticsLabel('Show all insights'));
    await _settle(tester);
    expect(_titleTop(tester), lessThan(100));
    expect(_barOpacity(tester), 0);

    await tester.tap(find.bySemanticsLabel('Collapse insights'));
    await _settle(tester);
    expect(_titleTop(tester), closeTo(resting, 1));
    expect(_barOpacity(tester), 1);
  });

  testWidgets('Android back lowers a raised sheet before leaving',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));
    final resting = _titleTop(tester);

    await tester.tap(find.bySemanticsLabel('Show all insights'));
    await _settle(tester);
    expect(_titleTop(tester), lessThan(100));

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(_titleTop(tester), closeTo(resting, 1));

    debugDefaultTargetPlatformOverride = null;
  });
}
