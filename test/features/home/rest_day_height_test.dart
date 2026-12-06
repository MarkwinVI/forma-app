import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/widgets/program_day_card.dart';
import 'package:forma_app/features/home/widgets/train_day_page.dart';
import 'package:forma_app/features/home/widgets/week_widgets.dart';
import 'package:forma_app/features/home/widgets/workout_done_burst.dart';

void main() {
  testWidgets('a done card is as tall as the rest day card', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                RestDayCard(
                  key: const Key('rest'),
                  nextTitle: 'Pull Day',
                  nextWhen: 'tomorrow',
                  onStartToday: () {},
                ),
                RestDayHeight(
                  key: const Key('done'),
                  child: ProgramDayCard(
                    fillBody: true,
                    body: const WeekDoneBody(
                      fill: true,
                      title: 'Done for today',
                      line: 'Push Day is logged. One more session this week.',
                    ),
                    actions: ProgramCardActions(
                      label: 'View completed workout',
                      quiet: true,
                      onPrimary: () {},
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final rest = tester.getSize(find.byKey(const Key('rest')));
    final done = tester.getSize(find.byKey(const Key('done')));
    expect(done.height, rest.height);

    // The action sits on the card's bottom edge, the words above it.
    final card = tester.getRect(find.byKey(const Key('done')));
    final action = tester.getRect(find.text('View completed workout'));
    expect(card.bottom - action.bottom, lessThan(40));
    expect(tester.takeException(), isNull);
  });

  Widget doneCard({required bool reduceMotion}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  RestDayCard(
                    key: const Key('rest'),
                    nextTitle: 'Pull Day',
                    onStartToday: () {},
                  ),
                  RestDayHeight(
                    key: const Key('done'),
                    child: ProgramDayCard(
                      kicker: 'TODAY',
                      fillBody: true,
                      body: const TrainDayDone(
                        label: 'WORKOUT FINISHED',
                        title: 'Done for today',
                      ),
                      actions: ProgramCardActions(
                        label: 'View completed workout',
                        quiet: true,
                        onPrimary: () {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('a finished day celebrates inside the card, at the same height',
      (tester) async {
    await tester.pumpWidget(doneCard(reduceMotion: false));
    // Past the check's pop; the rings and sparks loop for good.
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(WorkoutDoneBurst), findsOneWidget);
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('WORKOUT FINISHED'), findsOneWidget);

    final rest = tester.getSize(find.byKey(const Key('rest')));
    final card = tester.getRect(find.byKey(const Key('done')));
    expect(card.height, rest.height);

    // The burst stays inside the card, above the words.
    final burst = tester.getRect(find.byType(WorkoutDoneBurst));
    final label = tester.getRect(find.text('WORKOUT FINISHED'));
    expect(burst.top, greaterThanOrEqualTo(card.top));
    expect(burst.bottom, lessThanOrEqualTo(label.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('under Reduce Motion the celebration holds still',
      (tester) async {
    await tester.pumpWidget(doneCard(reduceMotion: true));
    await tester.pump();

    expect(find.byType(WorkoutDoneBurst), findsOneWidget);
    // Nothing is left ticking: the frame settles.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
