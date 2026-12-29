import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../core/utils/json.dart';
import '../data/models/app_user.dart';
import '../features/staff/permissions.dart';
import 'auth_controller.dart';

/// Server-backed configuration from `GET /settings/crm/idle-logout`.
class IdleLogoutConfig {
  const IdleLogoutConfig({
    this.enabled = false,
    this.timeoutMinutes = 15,
    this.warningSeconds = 30,
    this.dailyLimit = 5,
  });

  factory IdleLogoutConfig.fromJson(Json raw) {
    final mins = (numOrNull(raw, const ['idleTimeoutMinutes']) ?? 15).toInt();
    final secs = (numOrNull(raw, const ['idleWarningSeconds']) ?? 30).toInt();
    final limit = (numOrNull(raw, const ['idleLogoutLimit']) ?? 5).toInt();
    return IdleLogoutConfig(
      enabled: raw['idleLogoutEnabled'] == true,
      timeoutMinutes: mins.clamp(1, 1440),
      warningSeconds: secs.clamp(5, 600),
      dailyLimit: limit.clamp(1, 100),
    );
  }

  final bool enabled;
  final int timeoutMinutes;
  final int warningSeconds;
  final int dailyLimit;

  Json toJson() => {
        'idleLogoutEnabled': enabled,
        'idleTimeoutMinutes': timeoutMinutes,
        'idleWarningSeconds': warningSeconds,
        'idleLogoutLimit': dailyLimit,
      };
}

/// Callback signature for local push notifications emitted on idle warning / logout.
typedef IdlePushAlert = Future<void> Function({
  required int id,
  required String title,
  required String body,
  Map<String, dynamic>? data,
});

/// Callback signature to cancel a pending local push notification by [id].
typedef IdlePushCancel = Future<void> Function(int id);

/// Matches the backend `isSalesOrPurchaseUser` + Web `AdminLayout.jsx` check:
/// non-SuperAdmin staff whose designation or role contains "sales" or "purchase".
bool isSalesOrPurchaseStaff(AppUser? user) {
  if (user == null || user.isCustomer) return false;
  if (Permissions.of(user).isSuperAdmin) return false;
  final joined = [
    user.designation,
    user.roleName,
    str(user.raw, const ['role.name']),
    str(user.raw, const ['role.designation']),
  ].where((v) => v.trim().isNotEmpty).join(' ');
  return RegExp(r'\b(sales|purchase)\b', caseSensitive: false).hasMatch(joined);
}

/// Tracks foreground inactivity for eligible Sales & Purchase staff, fires
/// local push notifications on warning & auto-logout, shows the self-timer
/// modal, and calls `POST /auth/panel/idle-lock` when the countdown hits 0.
class IdleLogoutController extends ChangeNotifier {
  IdleLogoutController(
    this._auth,
    this._api, {
    this.showPushAlert,
    this.cancelPushAlert,
    this.pollConfigInterval = const Duration(seconds: 60),
    this.tickInterval = const Duration(seconds: 1),
  }) {
    _auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  static const int warningNotificationId = 7801;
  static const int loggedOutNotificationId = 7802;

  final AuthController _auth;
  final ApiClient _api;
  final IdlePushAlert? showPushAlert;
  final IdlePushCancel? cancelPushAlert;
  final Duration pollConfigInterval;
  final Duration tickInterval;

  Timer? _configPollTimer;
  Timer? _inactivityTimer;
  Timer? _countdownTimer;

  String? _activeUserId;
  IdleLogoutConfig _config = const IdleLogoutConfig();
  DateTime _lastActivity = DateTime.now();
  DateTime _lastThrottle = DateTime.fromMillisecondsSinceEpoch(0);
  bool _warningOpen = false;
  int _remainingSeconds = 30;
  bool _locking = false;

  IdleLogoutConfig get config => _config;
  bool get isActive => _config.enabled && isSalesOrPurchaseStaff(_auth.user);
  bool get warningOpen => _warningOpen;
  int get remainingSeconds => _remainingSeconds;
  bool get locking => _locking;

  void _onAuthChanged() {
    final user = _auth.isAuthenticated && isSalesOrPurchaseStaff(_auth.user) ? _auth.user : null;
    if (user?.id == _activeUserId) return;
    _stopAll();
    if (user == null) return;
    _activeUserId = user.id;
    _lastActivity = DateTime.now();
    unawaited(refreshConfig());
    _configPollTimer = Timer.periodic(pollConfigInterval, (_) => unawaited(refreshConfig()));
  }

  /// Fetches the current idle auto-logout rules from `/settings/crm/idle-logout`.
  Future<void> refreshConfig() async {
    if (_activeUserId == null) return;
    try {
      final res = asJson(await _api.get('/settings/crm/idle-logout'));
      final raw = asJson(res['data']).isNotEmpty ? asJson(res['data']) : res;
      applyConfig(IdleLogoutConfig.fromJson(raw));
    } catch (_) {
      // Keep the last known config if offline or endpoint missing.
    }
  }

  /// Applies [next] directly (used by [refreshConfig], settings save, and tests).
  void applyConfig(IdleLogoutConfig next) {
    final wasActive = isActive;
    _config = next;
    if (!isActive) {
      _stopWatchers();
      if (wasActive || _warningOpen) {
        _warningOpen = false;
        notifyListeners();
      }
      return;
    }
    if (!wasActive) {
      _lastActivity = DateTime.now();
    }
    _ensureInactivityTimer();
    notifyListeners();
  }

  void _ensureInactivityTimer() {
    _inactivityTimer ??= Timer.periodic(tickInterval, (_) => checkInactivity());
  }

  /// Records pointer / scroll / navigation activity (ignored while the countdown
  /// modal is open so the user must explicitly tap "I'm Back (Keep Working)").
  void recordActivity([DateTime? now]) {
    if (!isActive || _warningOpen || _locking) return;
    final t = now ?? DateTime.now();
    if (t.difference(_lastThrottle).inMilliseconds < 500) return;
    _lastThrottle = t;
    _lastActivity = t;
  }

  /// Checks whether inactivity duration has elapsed (also called on app resume).
  void checkInactivity([DateTime? now]) {
    if (!isActive || _warningOpen || _locking) return;
    final t = now ?? DateTime.now();
    if (t.difference(_lastActivity) >= Duration(minutes: _config.timeoutMinutes)) {
      _openWarning();
    }
  }

  void _openWarning() {
    if (_warningOpen || _locking) return;
    _warningOpen = true;
    _remainingSeconds = _config.warningSeconds;
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(tickInterval, (_) => _tickCountdown());
    notifyListeners();
    final show = showPushAlert;
    if (show != null) {
      unawaited(
        show(
          id: warningNotificationId,
          title: 'Inactivity Detected — Auto Logout Timer',
          body: 'You will be logged out in ${_remainingSeconds}s. Open RPC and tap "I\'m Back (Keep Working)" to cancel.',
          data: const {'category': 'auth', 'idleAlert': 'warning'},
        ),
      );
    }
  }

  void _tickCountdown() {
    if (!_warningOpen || !isActive || _locking) return;
    if (_remainingSeconds <= 1) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      _remainingSeconds = 0;
      _warningOpen = false;
      notifyListeners();
      unawaited(_performIdleLock());
      return;
    }
    _remainingSeconds -= 1;
    notifyListeners();
  }

  /// Cancels the countdown when the employee taps "I'm Back (Keep Working)".
  void acknowledgeBack([DateTime? now]) {
    if (!_warningOpen && !_locking) return;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _warningOpen = false;
    _lastActivity = now ?? DateTime.now();
    _lastThrottle = _lastActivity;
    notifyListeners();
    final cancel = cancelPushAlert;
    if (cancel != null) unawaited(cancel(warningNotificationId));
  }

  Future<void> _performIdleLock() async {
    if (_locking || _activeUserId == null) return;
    _locking = true;
    notifyListeners();
    final cancel = cancelPushAlert;
    if (cancel != null) unawaited(cancel(warningNotificationId));
    try {
      var res = asJson(await _api.post('/auth/panel/idle-lock'));
      if (res['loggedOut'] == true) {
        var limitReached = res['limitReached'] == true || res['requiresSuperAdminOtp'] == true;
        var limit = (numOrNull(res, const ['idleLogoutLimit']) ?? _config.dailyLimit).toInt();
        var count = (numOrNull(res, const ['idleLogoutCount']) ?? 1).toInt();
        // The backend checks `currentCount >= idleLogoutLimit` *before*
        // incrementing `idleLogoutCount`, so reaching N/N (e.g. 1/1) leaves
        // `limitReached: false` until a subsequent `/auth/panel/idle-lock`
        // call. Trigger that lock call immediately while the token is still
        // valid so reaching N/N activates the SuperAdmin unlock OTP right away
        // without needing any backend change.
        if (!limitReached && count >= limit) {
          try {
            final lockRes = asJson(await _api.post('/auth/panel/idle-lock'));
            if (lockRes['loggedOut'] == true) {
              res = lockRes;
              limitReached = res['limitReached'] == true || res['requiresSuperAdminOtp'] == true;
              limit = (numOrNull(res, const ['idleLogoutLimit']) ?? _config.dailyLimit).toInt();
              count = (numOrNull(res, const ['idleLogoutCount']) ?? count).toInt();
            }
          } catch (_) {}
        }
        final msg = limitReached
            ? 'Daily idle logout limit ($limit) reached. An unlock OTP has been sent to SuperAdmin.'
            : 'Logged out due to inactivity ($count/$limit today).';
        final show = showPushAlert;
        if (show != null) {
          await show(
            id: loggedOutNotificationId,
            title: limitReached ? 'Daily Idle Logout Limit Reached' : 'Logged Out Due to Inactivity',
            body: msg,
            data: {'category': 'auth', 'idleAlert': limitReached ? 'otp_required' : 'locked'},
          );
        }
        final lockEmail = limitReached
            ? str(_auth.user?.raw ?? const {}, const ['email', 'phone', 'mobileNumber'], _auth.user?.email ?? '')
            : null;
        await _auth.completeIdleLogout(
          message: msg,
          requiresOtp: limitReached,
          email: (lockEmail != null && lockEmail.isNotEmpty) ? lockEmail : null,
        );
        return;
      }
      _lastActivity = DateTime.now();
    } catch (_) {
      // On network / missing-route failure, recover cleanly without crashing.
      _lastActivity = DateTime.now();
    } finally {
      _locking = false;
      notifyListeners();
    }
  }

  void _stopWatchers() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _warningOpen = false;
    _locking = false;
  }

  void _stopAll() {
    _activeUserId = null;
    _configPollTimer?.cancel();
    _configPollTimer = null;
    _config = const IdleLogoutConfig();
    _stopWatchers();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _stopAll();
    super.dispose();
  }
}
