import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/home/add_progression_view.dart';
import 'package:forma_app/features/progress/widgets/skill_wheel.dart';

WheelFamily _family(String id, String title) => WheelFamily(
      categoryId: id,
      title: title,
      trunk: [
        WheelNode(
          exerciseId: '$id-0',
          name: '$title step 0',
          state: WheelNodeState.available,
        ),
      ],
      branches: const [],
    );

/// Add progression lists the trees that are not being trained, and only
/// those: a running tree is edited from its row in the workout, not here.
void main() {
  Widget list({
    Set<String> active = const {'b'},
    void Function(WheelFamily)? onOpen,
  }) =>
      MaterialApp(
        home: Scaffold(
          body: AddProgressionList(
            families: [
              _family('a', 'Pullups'),
              _family('b', 'Pushups'),
              _family('c', 'Planche'),
            ],
            activeCategoryIds: active,
            lockedCategoryIds: const {'c'},
            onBack: () {},
            onOpen: onOpen ?? (_) {},
          ),
        ),
      );

  testWidgets('lists idle and locked trees with their state, not active ones',
      (tester) async {
    await tester.pumpWidget(list());

    expect(find.text('Add progression'), findsOneWidget);
    expect(find.text('Pullups'), findsOneWidget);
    expect(find.text('Not training'), findsOneWidget);
    expect(find.text('Planche'), findsOneWidget);
    expect(find.text('Locked'), findsOneWidget);
    // The tree being trained is not on offer.
    expect(find.text('Pushups'), findsNothing);
  });

  testWidgets('trees that can start are listed above the locked ones',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddProgressionList(
            families: [
              _family('c', 'Planche'),
              _family('a', 'Pullups'),
              _family('d', 'Muscle-up'),
              _family('e', 'Squat'),
            ],
            activeCategoryIds: const {},
            lockedCategoryIds: const {'c', 'd'},
            onBack: () {},
            onOpen: (_) {},
          ),
        ),
      ),
    );

    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Pullups'), lessThan(top('Squat')));
    expect(top('Squat'), lessThan(top('Planche')));
    expect(top('Planche'), lessThan(top('Muscle-up')));
  });

  testWidgets('a tap opens that tree', (tester) async {
    WheelFamily? opened;
    await tester.pumpWidget(list(onOpen: (family) => opened = family));

    await tester.tap(find.text('Planche'));
    expect(opened?.categoryId, 'c');
  });

  testWidgets('with every tree in training, it says so', (tester) async {
    await tester.pumpWidget(list(active: const {'a', 'b', 'c'}));

    expect(
      find.text('You’re already training every skill tree.'),
      findsOneWidget,
    );
  });
}
