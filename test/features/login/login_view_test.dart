import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/features/login/login_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  testWidgets('the sign-in screen cycles its headline without overflowing',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: LoginView()));

    expect(find.text('FORMA'), findsOneWidget);
    expect(find.text('From your first'), findsOneWidget);
    expect(find.text('pull-up'), findsOneWidget);
    expect(find.textContaining('Calisthenics decoded'), findsNothing);
    // A Sign in with Apple button to the HIG's proportions: the logo, one
    // of the sanctioned labels, 44pt tall.
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('Continue with Apple'), findsOneWidget);
    expect(
      tester.getSize(find.bySemanticsLabel('Continue with Apple')).height,
      44,
    );
    expect(find.text('Track progress'), findsNothing);

    // The headline's words cycle forever, so drive it through a full round:
    // a frame that throws or overflows fails here rather than on a device.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    // No node graph above the pitch any more.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_ConstellationPainter',
      ),
      findsNothing,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android gets Continue with Google in the Apple button\'s place',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: LoginView()));

    expect(find.text('Continue with Apple'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(
      tester.getSize(find.bySemanticsLabel('Continue with Google')).height,
      44,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('ten taps on the mark open the email sign-in, nine do not',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: LoginView()));

    for (var i = 0; i < 9; i++) {
      await tester.tap(find.text('FORMA'));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sign in with email'), findsNothing);

    await tester.tap(find.text('FORMA'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sign in with email'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    // It signs in an account that exists; there is no way to register.
    expect(find.textContaining('Create'), findsNothing);
    expect(find.textContaining('Sign up'), findsNothing);

    // A tap too many lands outside the sheet and must not close it.
    await tester.tapAt(const Offset(40, 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sign in with email'), findsOneWidget);

    // Cancel is the way out.
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sign in with email'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
