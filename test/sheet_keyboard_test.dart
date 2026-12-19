import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/auth/server_settings_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // Samsung's keyboard with its suggestion bar takes almost half the screen;
  // the sheet must scroll above it instead of overflowing.
  testWidgets('server settings sheet fits above a tall keyboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.panel(dark: false),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showServerSettingsSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    for (final h in [400.0, 900.0, 1400.0, 1400.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: h);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Save'), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    expect(tester.takeException(), isNull);
  });
}
