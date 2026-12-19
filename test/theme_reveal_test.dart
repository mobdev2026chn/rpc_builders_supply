import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/widgets/staff_widgets.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';
import 'package:rpc_builders_supply/widgets/theme_reveal.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final overlay = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter.runtimeType.toString() == '_RevealPainter',
  );

  Future<ThemeController> pumpApp(WidgetTester tester, {bool reduceMotion = false}) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeController>.value(
        value: theme,
        child: Builder(
          builder: (context) => MaterialApp(
            theme: AppTheme.panel(dark: context.watch<ThemeController>().isDark),
            themeAnimationDuration: Duration.zero,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
              child: ThemeReveal(child: child!),
            ),
            home: Scaffold(appBar: AppBar(actions: const [ThemeToggleButton()])),
          ),
        ),
      ),
    );
    return theme;
  }

  testWidgets('switching theme reveals the new look from the button', (tester) async {
    final theme = await pumpApp(tester);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);

    await tester.tap(find.byType(ThemeToggleButton));
    // Taking the snapshot of the old look is real asynchronous work.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(theme.isDark, isTrue);

    await tester.pump(const Duration(milliseconds: 300));
    expect(overlay, findsOneWidget, reason: 'the old look is still covering part of the screen');

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(overlay, findsNothing);
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion the theme simply changes', (tester) async {
    final theme = await pumpApp(tester, reduceMotion: true);
    await tester.tap(find.byType(ThemeToggleButton));
    await tester.pump();
    expect(theme.isDark, isTrue);
    expect(overlay, findsNothing);
  });
}
