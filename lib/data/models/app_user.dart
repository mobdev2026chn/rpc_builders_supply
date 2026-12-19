import 'dart:convert';

import '../../core/utils/json.dart';

enum SessionType { customer, staff }

/// The signed-in account — either a website customer or a panel (staff /
/// admin / vendor) user. Built from the `user` object returned by
/// /auth/customer/login, /auth/user/login, /auth/me and /auth/panel/me.
class AppUser {
  AppUser(this.raw, this.type);

  final Json raw;
  final SessionType type;

  bool get isCustomer => type == SessionType.customer;
  bool get isStaff => type == SessionType.staff;

  String get id => str(raw, const ['_id', 'id']);
  String get fullName => str(raw, const ['fullName', 'name'], 'User');
  String get email => str(raw, const ['email']);
  String get phone => str(raw, const ['phone', 'mobile']);
  String get district =>
      str(raw, const ['district', 'deliveryDistrict', 'location']);
  String get pincode => str(raw, const ['pincode']);
  String get address => str(raw, const ['address']);
  String get profileImage => str(raw, const ['profileImage']);
  String get designation =>
      str(raw, const ['designation', 'role.designation']);

  String get roleName {
    final explicit = str(raw, const ['roleName']);
    if (explicit.isNotEmpty) return explicit;
    final role = raw['role'];
    if (role is Map) return str(asJson(role), const ['name']);
    if (role is String && role.length != 24) return role;
    return isCustomer ? 'Customer' : 'Staff';
  }

  /// Normalised role key: "Super Admin" → "superadmin".
  String get roleKey => roleName.toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');

  bool get isVendor =>
      boolOr(raw, const ['isVendor']) ||
      str(raw, const ['userType']) == 'vendor' ||
      roleKey == 'vendor';

  /// Role permissions: `[{module, name, actions:{view,create,update,delete},
  /// submodules:[{key, name, actions, pages:[...]}]}]`.
  List<Json> get permissions {
    final direct = raw['permissions'];
    if (direct is List && direct.isNotEmpty) return asJsonList(direct);
    final role = raw['role'];
    if (role is Map) return asJsonList(asJson(role)['permissions']);
    return const [];
  }

  /// Placeholder used for the one frame between sign-out and the redirect.
  factory AppUser.signedOut(SessionType type) => AppUser(const {}, type);

  AppUser merge(Json patch) => AppUser({...raw, ...patch}, type);

  String encode() => jsonEncode({'type': type.name, 'user': raw});

  static AppUser? decode(String? source) {
    if (source == null || source.isEmpty) return null;
    try {
      final json = asJson(jsonDecode(source));
      final type = json['type'] == 'staff' ? SessionType.staff : SessionType.customer;
      return AppUser(asJson(json['user']), type);
    } catch (_) {
      return null;
    }
  }
}
