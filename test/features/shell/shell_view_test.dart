import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/core/widgets/app_nav_bar.dart';
import 'package:forma_app/core/widgets/tab_reset.dart';
import 'package:forma_app/data/services/membership_service.dart';
import 'package:forma_app/features/home/home_view.dart';
import 'package:forma_app/features/progress/progress_view.dart';
import 'package:forma_app/features/shell/shell_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_purchases_gateway.dart';

/// Each tab hosts its own navigator, so deeper pages keep the bottom bar
/// visible, the stack survives switching tabs, and tapping the tab you are
/// already on unwinds back to that tab's index page.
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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // A store with nothing bought, and no server override: locked.
    MembershipService.instance = MembershipService(
      gateway: FakePurchasesGateway(),
    );
  });

  Finder navItem(String label) => find.descendant(
        of: find.byType(AppNavBar),
        matching: find.text(label),
      );

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: ShellView()));
    // Landing-tab resolution (no signed-in user → Progress) plus a frame
    // for the tabs to appear.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pushDeepPage(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(ProgressView))).push(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Center(child: Text('deep page'))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a page pushed inside a tab keeps the bottom bar visible',
      (tester) async {
    await pumpShell(tester);
    expect(find.byType(ProgressView), findsOneWidget);

    await pushDeepPage(tester);

    expect(find.text('deep page'), findsOneWidget);
    expect(navItem('Progress'), findsOneWidget);
    expect(navItem('Train'), findsOneWidget);
  });

  testWidgets('tapping the active tab while deeper returns to its index page',
      (tester) async {
    await pumpShell(tester);
    await pushDeepPage(tester);
    expect(find.text('deep page'), findsOneWidget);

    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();

    expect(find.text('deep page'), findsNothing);
    expect(find.byType(ProgressView), findsOneWidget);
  });

  testWidgets('switching tabs keeps the deeper stack for the way back',
      (tester) async {
    await pumpShell(tester);
    await pushDeepPage(tester);

    await tester.tap(navItem('Train'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Hidden with its tab, not popped.
    expect(find.text('deep page'), findsNothing);

    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('deep page'), findsOneWidget);

    // And the re-tap still unwinds it.
    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('deep page'), findsNothing);
  });

  testWidgets(
      'with nothing to pop, a re-tap asks the index page to unwind its own '
      'in-widget depth (the focused skill tree)', (tester) async {
    await pumpShell(tester);

    // Stand in for the skill wheel: the Progress index page listens on the
    // tab's reset signal exactly the way SkillWheelScreen does.
    final notifier =
        TabReset.maybeOf(tester.element(find.byType(ProgressView)));
    expect(notifier, isNotNull);
    var resets = 0;
    notifier!.addListener(() {
      resets++;
      notifier.markHandled();
    });

    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();
    expect(resets, 1);

    // A pushed page still takes precedence: it pops, and the index page is
    // not asked to unwind until the next re-tap.
    await pushDeepPage(tester);
    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('deep page'), findsNothing);
    expect(resets, 1);

    await tester.tap(navItem('Progress'));
    await tester.pumpAndSettle();
    expect(resets, 2);
  });

  List<String> recordPlatformCalls(WidgetTester tester) {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return calls;
  }

  testWidgets("Android's back button pops a page pushed inside the tab",
      (tester) async {
    final platformCalls = recordPlatformCalls(tester);
    await pumpShell(tester);
    await pushDeepPage(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('deep page'), findsNothing);
    expect(find.byType(ProgressView), findsOneWidget);
    expect(platformCalls, isNot(contains('SystemNavigator.pop')));
  });

  testWidgets(
      "Android's back button on another tab returns to Progress, and only "
      'from there leaves the app', (tester) async {
    final platformCalls = recordPlatformCalls(tester);
    await pumpShell(tester);

    await tester.tap(navItem('Train'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeView), findsOneWidget);
    expect(find.byType(ProgressView), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ProgressView), findsOneWidget);
    expect(find.byType(HomeView), findsNothing);
    expect(platformCalls, isNot(contains('SystemNavigator.pop')));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(platformCalls, contains('SystemNavigator.pop'));
  });

  testWidgets(
      "Android's back button asks a tab's index page first when it holds "
      'a deeper state of its own (the focused skill tree)', (tester) async {
    final platformCalls = recordPlatformCalls(tester);
    await pumpShell(tester);

    // Stand in for the skill wheel with a tree in focus: the tab's only
    // page, holding the back button the way SkillWheelScreen does.
    final holding = ValueNotifier<bool>(true);
    addTearDown(holding.dispose);
    var asked = 0;
    Navigator.of(tester.element(find.byType(ProgressView))).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => ValueListenableBuilder<bool>(
          valueListenable: holding,
          builder: (_, held, __) => PopScope(
            canPop: !held,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              asked++;
              holding.value = false;
            },
            child: const Scaffold(body: Center(child: Text('index page'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // First press: the page undoes its own layer; nothing is popped.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(find.text('index page'), findsOneWidget);
    expect(platformCalls, isNot(contains('SystemNavigator.pop')));

    // Second press: nothing held any more, so the app is left.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(platformCalls, contains('SystemNavigator.pop'));
  });

  testWidgets(
      'with no membership the training tabs lock under the dock, and '
      'Profile stays open', (tester) async {
    await MembershipService.instance.load('user');
    await pumpShell(tester);
    await tester.pumpAndSettle();

    expect(find.byType(ProgressView), findsOneWidget);
    expect(find.text('Start free trial'), findsOneWidget);
    expect(find.textContaining('Your program is saved'), findsOneWidget);

    await tester.tap(navItem('Train'));
    await tester.pumpAndSettle();
    expect(find.text('Start free trial'), findsOneWidget);

    await tester.tap(navItem('Profile'));
    await tester.pumpAndSettle();
    // No dock and nothing dimmed: the tab is live (it asks for a sign-in
    // here only because the test has no session).
    expect(find.text('Profile'), findsWidgets);
    expect(find.textContaining('Your program is saved'), findsNothing);
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
  });
}
