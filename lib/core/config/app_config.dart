import 'package:shared_preferences/shared_preferences.dart';

/// Runtime configuration for the backend connection.
///
/// Three server presets: production (the default), dev, and local.
///
///   flutter run                            → production, https://rpc.askeva.io/api
///   flutter run --dart-define=ENV=local    → local (USB adb reverse), http://localhost:5006/api
///   flutter run --dart-define=ENV=dev      → dev, https://rcpdev.askeva.io/api
///
/// The API base URL resolves in this order:
///   1. A value saved from the in-app "Server settings" sheet (long-press the
///      logo on the sign-in screen), which has one-tap Local / Production / Dev
///      choices, when saved for the current build default.
///   2. `--dart-define=API_BASE_URL=https://your-host/api` at build time, for
///      any other backend (e.g. from the emulator: http://10.0.2.2:5006/api).
///   3. The server picked by `--dart-define=ENV=prod|local|dev` (prod if unset).
class AppConfig {
  AppConfig._();

  static const String _prefsKey = 'rpc_api_base_url';
  static const String _defaultSyncedKey = 'rpc_api_base_default';

  static const String productionApiBaseUrl = 'https://rpc.askeva.io/api';
  static const String devApiBaseUrl = 'https://rcpdev.askeva.io/api';
  static const String localApiBaseUrl = 'http://localhost:5006/api';

  /// `prod`, `local`, or `dev`, from `--dart-define=ENV=...`.
  static const String environment = String.fromEnvironment('ENV', defaultValue: 'prod');

  static const String defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: environment == 'local'
        ? localApiBaseUrl
        : (environment == 'dev' ? devApiBaseUrl : productionApiBaseUrl),
  );

  /// Short name of the server in use: Production, Local, Dev, or its host.
  static String get serverLabel => switch (_apiBaseUrl) {
    productionApiBaseUrl => 'Production',
    localApiBaseUrl => 'Local',
    devApiBaseUrl => 'Dev',
    _ => Uri.tryParse(_apiBaseUrl)?.host ?? _apiBaseUrl,
  };

  static bool get isProduction => _apiBaseUrl == productionApiBaseUrl;
  static bool get isLocal => _apiBaseUrl == localApiBaseUrl;

  static String _apiBaseUrl = defaultApiBaseUrl;

  /// Base URL every REST call is made against, always ending in `/api`.
  static String get apiBaseUrl => _apiBaseUrl;

  /// Origin of the backend (no `/api` suffix) — used for Socket.IO and for
  /// resolving relative upload paths into absolute image URLs.
  static String get serverOrigin => _apiBaseUrl.replaceFirst(RegExp(r'/api/?$'), '');

  static Future<void> load() async {
    _apiBaseUrl = defaultApiBaseUrl;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefsKey);
    final syncedDefault = prefs.getString(_defaultSyncedKey);
    if (saved != null && saved.trim().isNotEmpty) {
      if (syncedDefault != defaultApiBaseUrl) {
        // Stale URL from a build with a different default (or before default
        // tracking): migrate to the current default so it doesn't override.
        await prefs.remove(_prefsKey);
        await prefs.setString(_defaultSyncedKey, defaultApiBaseUrl);
        return;
      }
      _apiBaseUrl = normalize(saved);
    } else if (syncedDefault != defaultApiBaseUrl) {
      await prefs.setString(_defaultSyncedKey, defaultApiBaseUrl);
    }
  }

  static Future<void> save(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final value = normalize(url);
    _apiBaseUrl = value;
    await prefs.setString(_prefsKey, value);
    await prefs.setString(_defaultSyncedKey, defaultApiBaseUrl);
  }

  static Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    await prefs.setString(_defaultSyncedKey, defaultApiBaseUrl);
    _apiBaseUrl = defaultApiBaseUrl;
  }

  /// Trims whitespace / trailing slashes and appends `/api` when missing.
  static String normalize(String url) {
    var value = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (!value.endsWith('/api')) value = '$value/api';
    return value;
  }

  /// Turns a path stored by the backend into a loadable URL. Absolute URLs
  /// (S3 / CDN) and data URIs pass through unchanged.
  static String? resolveMediaUrl(String? path) {
    if (path == null) return null;
    final value = path.trim();
    if (value.isEmpty) return null;
    if (value.startsWith('http://') || value.startsWith('https://') || value.startsWith('data:')) {
      return value;
    }
    final origin = serverOrigin;
    return value.startsWith('/') ? '$origin$value' : '$origin/$value';
  }
}
