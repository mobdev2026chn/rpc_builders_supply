import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light / dark mode for the staff workspace and the sign-in and splash
/// screens (the panel's and the sign-in card's theme buttons share it, as
/// `rpc_theme` does on the web). The customer experience always uses the
/// light website theme.
class ThemeController extends ChangeNotifier {
  static const _key = 'rpc_theme';

  bool _dark = false;
  bool get isDark => _dark;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _dark = prefs.getString(_key) == 'dark';
  }

  Future<void> toggle() => setDark(!_dark);

  Future<void> setDark(bool value) async {
    if (_dark == value) return;
    _dark = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value ? 'dark' : 'light');
  }
}
