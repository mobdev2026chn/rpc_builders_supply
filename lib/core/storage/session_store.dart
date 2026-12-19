import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the JWT and the cached user profile in the platform keystore
/// (Android Keystore / iOS Keychain). The web app keeps the same data in the
/// `webcustomertoken` / `panelusertoken` cookies and `web_user` / `panel_user`.
class SessionStore {
  static const _tokenKey = 'rpc_token';
  static const _userKey = 'rpc_user';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<String?> readToken() => _safeRead(_tokenKey);
  Future<String?> readUser() => _safeRead(_userKey);

  Future<void> save({required String token, required String user}) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _userKey, value: user);
  }

  Future<void> saveUser(String user) => _storage.write(key: _userKey, value: user);

  Future<void> clear() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _userKey);
    } catch (_) {
      // Keystore errors must never block sign-out.
    }
  }

  Future<String?> _safeRead(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }
}
