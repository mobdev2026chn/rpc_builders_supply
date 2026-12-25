import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/config/app_config.dart';

/// Run plain for production, and with `--dart-define=ENV=dev` for dev.
void main() {
  test('the build currently defaults to the local port 5006 backend', () {
    expect(AppConfig.defaultApiBaseUrl, AppConfig.localApiBaseUrl);
    expect(AppConfig.apiBaseUrl, AppConfig.defaultApiBaseUrl);
    expect(AppConfig.serverLabel, 'localhost');
    expect(AppConfig.isProduction, isFalse);
  });

  test('server addresses', () {
    expect(AppConfig.productionApiBaseUrl, 'https://rpc.askeva.io/api');
    expect(AppConfig.devApiBaseUrl, 'https://rcpdev.askeva.io/api');
    expect(AppConfig.localApiBaseUrl, 'http://localhost:5006/api');
    expect(AppConfig.normalize('https://rpc.askeva.io/'), AppConfig.productionApiBaseUrl);
  });
}
