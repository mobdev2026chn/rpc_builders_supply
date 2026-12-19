import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/config/app_config.dart';

/// Run plain for production, and with `--dart-define=ENV=dev` for dev.
void main() {
  test('the build picks production unless ENV=dev', () {
    expect(
      AppConfig.defaultApiBaseUrl,
      AppConfig.environment == 'dev' ? AppConfig.devApiBaseUrl : AppConfig.productionApiBaseUrl,
    );
    expect(AppConfig.apiBaseUrl, AppConfig.defaultApiBaseUrl);
    expect(AppConfig.serverLabel, AppConfig.environment == 'dev' ? 'Dev' : 'Production');
    expect(AppConfig.isProduction, AppConfig.environment != 'dev');
  });

  test('server addresses', () {
    expect(AppConfig.productionApiBaseUrl, 'https://rpc.askeva.io/api');
    expect(AppConfig.devApiBaseUrl, 'https://rcpdev.askeva.io/api');
    expect(AppConfig.normalize('https://rpc.askeva.io/'), AppConfig.productionApiBaseUrl);
  });
}
