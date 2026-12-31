import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/config/app_config.dart';
import 'package:rpc_builders_supply/features/auth/server_settings_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Run plain for production (`https://rpc.askeva.io/api`), and with
/// `--dart-define=ENV=dev` for dev (`https://rcpdev.askeva.io/api`).
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppConfig.reset();
  });

  test('the build defaults to the production server (https://rpc.askeva.io/api)', () {
    expect(AppConfig.defaultApiBaseUrl, AppConfig.productionApiBaseUrl);
    expect(AppConfig.apiBaseUrl, 'https://rpc.askeva.io/api');
    expect(AppConfig.serverLabel, 'Production');
    expect(AppConfig.isProduction, isTrue);
  });

  test('server addresses', () {
    expect(AppConfig.productionApiBaseUrl, 'https://rpc.askeva.io/api');
    expect(AppConfig.devApiBaseUrl, 'https://rcpdev.askeva.io/api');
    expect(AppConfig.localApiBaseUrl, 'http://localhost:5006/api');
    expect(AppConfig.normalize('https://rpc.askeva.io/'), AppConfig.productionApiBaseUrl);
  });

  test('migrates stale saved URL from older builds back to current default', () async {
    // Legacy SharedPreferences entry from a prior build where Dev was saved
    // without `rpc_api_base_default`.
    SharedPreferences.setMockInitialValues({
      'rpc_api_base_url': 'https://rcpdev.askeva.io/api',
    });
    await AppConfig.load();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
    expect(AppConfig.serverLabel, 'Production');

    // A saved URL synced to a different build default also migrates cleanly.
    SharedPreferences.setMockInitialValues({
      'rpc_api_base_url': 'https://rcpdev.askeva.io/api',
      'rpc_api_base_default': 'https://rcpdev.askeva.io/api',
    });
    await AppConfig.load();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
  });

  test('explicit save persists across load() and reset() restores default', () async {
    await AppConfig.save(AppConfig.devApiBaseUrl);
    await AppConfig.load();
    expect(AppConfig.apiBaseUrl, AppConfig.devApiBaseUrl);
    expect(AppConfig.serverLabel, 'Dev');
    expect(AppConfig.isProduction, isFalse);

    await AppConfig.save(AppConfig.localApiBaseUrl);
    await AppConfig.load();
    expect(AppConfig.apiBaseUrl, AppConfig.localApiBaseUrl);
    expect(AppConfig.serverLabel, 'Local');
    expect(AppConfig.isLocal, isTrue);
    expect(AppConfig.isProduction, isFalse);

    await AppConfig.save(AppConfig.productionApiBaseUrl);
    await AppConfig.load();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
    expect(AppConfig.serverLabel, 'Production');
    expect(AppConfig.isLocal, isFalse);

    await AppConfig.reset();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
  });

  testWidgets('Server settings sheet switches to Local/Dev/Production and Reset', (tester) async {
    await AppConfig.save(AppConfig.devApiBaseUrl);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showServerSettingsSheet(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Server settings'), findsOneWidget);

    await tester.tap(find.text('Local (5006) · localhost'));
    await tester.pumpAndSettle();
    expect(find.textContaining('adb reverse tcp:5006 tcp:5006'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(AppConfig.apiBaseUrl, AppConfig.localApiBaseUrl);
    expect(AppConfig.serverLabel, 'Local');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Production · rpc.askeva.io'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dev · rcpdev.askeva.io'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(AppConfig.apiBaseUrl, AppConfig.devApiBaseUrl);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
  });
}
