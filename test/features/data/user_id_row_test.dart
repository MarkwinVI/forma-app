import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/data/user_id_row.dart';

const _id = '8f3c2a1e-5b7d-4c90-a2e6-1d4f9b6c7e03';

void main() {
  testWidgets('shows the whole id and copies it on tap', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    // A narrow phone: the id has to fit beside the Copy action, uncut.
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: EdgeInsets.symmetric(horizontal: 22),
          child: UserIdRow(userId: _id),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('User ID'), findsOneWidget);
    expect(find.text(_id), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);

    await tester.tap(find.text('User ID'));
    await tester.pump();

    expect(copied, _id);
    expect(find.text('Copied'), findsOneWidget);

    // The label goes back, ready for another copy.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Copy'), findsOneWidget);
  });
}
