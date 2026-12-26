import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../core/storage/session_store.dart';
import '../core/utils/json.dart';
import '../data/models/app_user.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// The credentials are valid but belong to the other kind of account
/// ([actual]): a customer signing in as staff, or staff signing in as a
/// customer.
class WrongAccountTypeException implements Exception {
  const WrongAccountTypeException(this.actual);

  final SessionType actual;

  String get message => actual == SessionType.customer
      ? 'This is a customer account. We switched you to customer sign-in: tap Sign in to continue.'
      : 'This is an RPC team account. We switched you to RPC Login: tap Sign in to continue.';

  @override
  String toString() => message;
}

/// Panel sign-in rejected because the daily idle auto-logout limit was reached
/// and a 6-digit SuperAdmin unlock OTP is required.
class IdleOtpRequiredException implements Exception {
  const IdleOtpRequiredException(this.message, {this.email = '', this.expired = false});

  final String message;
  final String email;
  final bool expired;

  @override
  String toString() => message;
}

/// Owns the signed-in session. The login screen asks for the account type:
/// customers go to the shopping experience, panel users to the role-based
/// ERP workspace.
class AuthController extends ChangeNotifier {
  AuthController(this._api, this._store) {
    _api.onUnauthorized = _handleUnauthorized;
  }

  final ApiClient _api;
  final SessionStore _store;

  AuthStatus _status = AuthStatus.unknown;
  AppUser? _user;
  String? _sessionMessage;
  bool _idleLockRequiresOtp = false;
  String? _idleLockEmail;

  AuthStatus get status => _status;
  AppUser? get user => _user;
  bool get isAuthenticated => _status == AuthStatus.authenticated && _user != null;
  bool get isCustomer => _user?.isCustomer ?? false;
  bool get isStaff => _user?.isStaff ?? false;

  /// "Remember this device" on the sign-in screen. When false the next
  /// sign-in is kept in memory only: nothing is saved on the phone, so the
  /// app asks to sign in again after it is closed.
  bool rememberSession = true;

  /// Whether the current session is saved on the phone.
  bool _persist = true;

  /// One-shot message shown on the login screen (e.g. "session expired").
  String? takeSessionMessage() {
    final m = _sessionMessage;
    _sessionMessage = null;
    return m;
  }

  /// One-shot idle-lock OTP prompt state for the login screen.
  ({bool requiresOtp, String? email}) takeIdleLockState() {
    final out = (requiresOtp: _idleLockRequiresOtp, email: _idleLockEmail);
    _idleLockRequiresOtp = false;
    _idleLockEmail = null;
    return out;
  }

  // ─── Session restore ──────────────────────────────────────────────────────

  /// Reads the saved session. The result waits for [hold], if given, which
  /// keeps the splash screen up until its opening has played out.
  Future<void> restore({Future<void>? hold}) async {
    final token = await _store.readToken();
    final cached = AppUser.decode(await _store.readUser());
    if (hold != null) await hold;
    if (token == null || token.isEmpty || cached == null) {
      _setSignedOut();
      return;
    }
    _api.token = token;
    _user = cached;
    _persist = true;
    _status = AuthStatus.authenticated;
    notifyListeners();
    // Re-validate in the background so permissions / profile stay fresh.
    await refreshProfile(silent: true);
  }

  /// Re-reads the profile from /auth/panel/me (staff) or /auth/me (customer).
  Future<void> refreshProfile({bool silent = false}) async {
    final current = _user;
    if (current == null) return;
    try {
      final res = await _api.get(current.isStaff ? '/auth/panel/me' : '/auth/me');
      final fresh = asJson(asJson(res)['user']);
      if (fresh.isNotEmpty) {
        _user = AppUser(fresh, current.type);
        if (_persist) await _store.saveUser(_user!.encode());
        notifyListeners();
      }
    } on ApiException catch (e) {
      if (e.isUnauthorized || e.isForbidden) {
        await _clear(message: e.message);
      } else if (!silent) {
        rethrow;
      }
      // Offline: keep the cached profile.
    }
  }

  // ─── Sign in / register ───────────────────────────────────────────────────

  /// Signs in with an email or mobile number as the chosen kind of account.
  ///
  /// Customers use the website login (`/auth/customer/login`); staff use the
  /// panel login (`/auth/user/login`), which also records the sign-in in the
  /// panel's activity log like the web admin login.
  ///
  /// Throws [WrongAccountTypeException] when the credentials are valid but
  /// belong to the other kind of account, so the screen can switch modes.
  Future<AppUser> signIn(String identifier, String password, {required SessionType as, String? otp}) async {
    final id = identifier.trim();
    final trimmedOtp = otp?.trim() ?? '';
    final body = {
      'email': id,
      'identifier': id,
      'password': password,
      if (as == SessionType.staff && trimmedOtp.isNotEmpty) 'otp': trimmedOtp,
    };

    if (as == SessionType.staff) {
      try {
        final res = asJson(await _api.post('/auth/user/login', body: body));
        return await _startSession(res, SessionType.staff);
      } on ApiException catch (e) {
        final data = asJson(e.data);
        final details = asJson(data['details']);
        if (data['code'] == 'IDLE_OTP_REQUIRED' || details['requiresOtp'] == true) {
          throw IdleOtpRequiredException(
            e.message,
            email: str(details, const ['email'], id),
            expired: details['expired'] == true,
          );
        }
        // The panel answers 403 "Customer accounts do not have access…".
        if (e.isForbidden && e.message.toLowerCase().contains('customer')) {
          throw const WrongAccountTypeException(SessionType.customer);
        }
        rethrow;
      }
    }

    final res = asJson(await _api.post('/auth/customer/login', body: body));
    final role = str(asJson(res['user']), const [
      'roleName',
    ]).toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
    if (res['isCustomer'] == false || (role.isNotEmpty && role != 'customer')) {
      // A staff account: the token is discarded, nothing is stored.
      throw const WrongAccountTypeException(SessionType.staff);
    }
    return _startSession(res, SessionType.customer);
  }

  Future<AppUser> registerCustomer({
    required String fullName,
    required String email,
    required String phone,
    required String district,
    required String pincode,
    required String password,
  }) async {
    final res = asJson(
      await _api.post(
        '/auth/customer/register',
        body: {
          'fullName': fullName.trim(),
          'email': email.trim(),
          'phone': phone.trim(),
          'location': district,
          'district': district,
          'deliveryDistrict': district,
          'pincode': pincode.trim(),
          'password': password,
        },
      ),
    );
    // A new account is always remembered (sign-up has no "remember" box).
    return _startSession(res, SessionType.customer, remember: true);
  }

  Future<AppUser> _startSession(Json res, SessionType type, {bool? remember}) async {
    final token = str(res, const ['token']);
    final userJson = asJson(res['user']);
    if (token.isEmpty || userJson.isEmpty) {
      throw ApiException('Unexpected response from the server. Please try again.');
    }
    _api.token = token;
    final user = AppUser(userJson, type);
    _persist = remember ?? rememberSession;
    if (_persist) {
      await _store.save(token: token, user: user.encode());
    } else {
      // Not remembered: also forget any session saved earlier.
      await _store.clear();
    }
    _user = user;
    _status = AuthStatus.authenticated;
    notifyListeners();
    if (type == SessionType.staff) {
      // Pull the fully-populated profile (assigned vendors, other-access users…).
      refreshProfile(silent: true);
    }
    return user;
  }

  // ─── Profile ──────────────────────────────────────────────────────────────

  /// PUT /auth/profile — fields per updateProfileSchema on the backend.
  Future<void> updateProfile(Map<String, dynamic> payload) async {
    final res = asJson(await _api.put('/auth/profile', body: payload));
    final updated = asJson(res['user']);
    if (_user != null) {
      _user = _user!.merge(updated.isNotEmpty ? updated : payload);
      if (_persist) await _store.saveUser(_user!.encode());
      notifyListeners();
    }
  }

  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    await _api.put(
      '/auth/change-password',
      body: {'currentPassword': currentPassword, 'newPassword': newPassword, 'confirmPassword': newPassword},
    );
  }

  /// Puts the controller in a signed-in staff state without touching the
  /// network or secure storage. Widget tests only.
  @visibleForTesting
  Future<void> debugSignInForTest(Json user, {SessionType type = SessionType.staff}) async {
    _user = AppUser(user, type);
    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  // ─── Sign out ─────────────────────────────────────────────────────────────

  final _signOutHooks = <Future<void> Function()>[];

  /// Runs [hook] at the start of every sign-out, while the session is still
  /// valid (e.g. removing this phone from push notifications).
  void addSignOutHook(Future<void> Function() hook) => _signOutHooks.add(hook);

  Future<Json> idleOtpStatus(String identifier) async => asJson(
    await _api.get('/auth/panel/idle-otp/status', query: {'identifier': identifier.trim()}),
  );

  Future<Json> resendIdleOtp(String identifier) async => asJson(
    await _api.post('/auth/panel/idle-otp/resend', body: {'identifier': identifier.trim()}),
  );

  /// Completes an automatic idle logout after `POST /auth/panel/idle-lock`,
  /// running sign-out hooks without calling `/auth/logout`.
  Future<void> completeIdleLogout({required String message, bool requiresOtp = false, String? email}) async {
    for (final hook in _signOutHooks) {
      try {
        await hook().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    _idleLockRequiresOtp = requiresOtp;
    _idleLockEmail = email;
    await _clear(message: message);
  }

  Future<void> signOut() async {
    for (final hook in _signOutHooks) {
      try {
        await hook().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    try {
      // Lets the backend record the panel logout; failures are ignored.
      await _api.post('/auth/logout');
    } catch (_) {}
    await _clear();
  }

  void _handleUnauthorized() {
    if (_status == AuthStatus.authenticated) {
      _clear(message: 'Your session has expired. Please sign in again.');
    }
  }

  Future<void> _clear({String? message}) async {
    _api.token = null;
    await _store.clear();
    _sessionMessage = message;
    _setSignedOut();
  }

  void _setSignedOut() {
    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
