import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// Answers the customer login and profile calls like the server.
class _Api extends ApiClient {
  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) async => <String, dynamic>{
    'token': 'jwt-1',
    'isCustomer': true,
    'user': <String, dynamic>{'_id': 'c1', 'fullName': 'Ravi Kumar', 'roleName': 'Customer'},
  };

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => <String, dynamic>{};
}

/// Signs in with [remember], then "restarts the app": a new controller
/// restores from the phone's secure storage.
Future<AuthStatus> _statusAfterRestart({required bool remember}) async {
  FlutterSecureStorage.setMockInitialValues({});
  final first = AuthController(_Api(), SessionStore())..rememberSession = remember;
  await first.signIn('9080032501', 'secret123', as: SessionType.customer);
  expect(first.isAuthenticated, isTrue);

  final restarted = AuthController(_Api(), SessionStore());
  await restarted.restore();
  return restarted.status;
}

void main() {
  test('a remembered sign-in survives an app restart', () async {
    expect(await _statusAfterRestart(remember: true), AuthStatus.authenticated);
  });

  test('without "Remember this device" the app asks to sign in again', () async {
    expect(await _statusAfterRestart(remember: false), AuthStatus.unauthenticated);
  });
}
