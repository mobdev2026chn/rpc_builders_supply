import 'package:flutter/material.dart';

import '../../../core/utils/json.dart';
import '../../../data/models/app_user.dart';
import '../permissions.dart';
import '../staff_nav.dart';

// Light wrappers over the /api/vendors documents (Backend vendor.model.js).
// Every getter is defensive: records come from the panel, the public
// registration form and bulk imports, so field names vary.

/// Vendor lifecycle statuses (VENDOR_STATUSES in vendor.model.js) with the
/// labels / colours of Frontend/src/utils/vendorStatus.js.
class VendorStatuses {
  VendorStatuses._();

  static const all = [
    'active',
    'inactive',
    'pending',
    'warning',
    'review_required',
    'block_recommended',
    'blocked',
    'accepted',
    'declined',
  ];

  static String label(String s) => switch (s) {
    'active' || 'accepted' => 'Active',
    'inactive' => 'Inactive',
    'pending' => 'Pending',
    'warning' => 'Warning',
    'review_required' => 'Review Required',
    'block_recommended' => 'Block Recommended',
    'blocked' => 'Blocked',
    'declined' => 'Declined',
    // Web K2: unknown statuses show the raw key with underscores as spaces.
    _ => s.replaceAll('_', ' '),
  };

  static Color color(String s) => switch (s) {
    'active' || 'accepted' => const Color(0xFF16A34A),
    'pending' => const Color(0xFFD48806), // web list tag: gold
    'warning' => const Color(0xFFD97706),
    'review_required' => const Color(0xFFEA580C),
    'block_recommended' => const Color(0xFFDC2626),
    'blocked' => const Color(0xFF991B1B),
    _ => const Color(0xFF64748B),
  };

  static bool isActive(String s) => s == 'active' || s == 'accepted';

  /// Only Active ⇄ Inactive switches directly; Blocked needs Block / Unblock.
  static bool canToggle(String s) => const ['active', 'accepted', 'inactive'].contains(s);
}

/// Block reasons offered by Vendors.jsx / VendorDetail.jsx.
const vendorBlockReasons = <(String, String)>[
  ('Quality Issues', 'Quality Issues / Substandard Materials'),
  ('Delivery Delay', 'Excessive Delivery Delays'),
  ('Pricing Violation', 'Pricing & Overcharging Violations'),
  ('Non Compliance', 'Regulatory / GST Non-compliance'),
  ('Customer Complaints', 'High Customer Complaints Ratio'),
  ('Other', 'Other / Administrative Decision'),
];

/// Canonical vendor types (vendorApi.js VENDOR_TYPES).
const defaultVendorTypes = ['Manufacturer', 'Distributor', 'Dealer', 'Retailor', 'Transport'];

/// Vehicle types offered by AddVendor.jsx.
const defaultVehicleTypes = [
  'Tipper 10 Wheeler',
  'Tipper 12 Wheeler',
  'Tipper 6 Wheeler',
  'Heavy Lorry / Taurus',
  'Trailer 40ft',
  'Mini Truck / Pickup',
  'Tractor',
];

final _gstRegex = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
bool isValidGstin(String v) => _gstRegex.hasMatch(v.trim().toUpperCase());

/// Display name of a populated user ref (or '' for a raw id).
String userNameOf(dynamic v) {
  if (v is Map) return str(asJson(v), const ['fullName', 'name', 'email']);
  return '';
}

List<String> _strings(dynamic v) {
  if (v is List) {
    return v
        .map((e) => e is Map ? str(asJson(e), const ['name', 'title']) : '$e')
        .where((s) => s.trim().isNotEmpty)
        .map((s) => s.trim())
        .toList();
  }
  if (v is String && v.trim().isNotEmpty) {
    return v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  return const [];
}

/// Parses DOB strings saved as `YYYY-MM-DD`, ISO dates or `DD-MM-YYYY`.
DateTime? parseDob(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s);
  if (iso != null) return DateTime(iso.year, iso.month, iso.day);
  final m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(s);
  if (m != null) return DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  return null;
}

class SupplyLine {
  SupplyLine({
    this.category = '',
    List<String>? subcategories,
    List<String>? productNames,
    this.supplyType = 'wholesale',
    this.stockQuantity,
    this.stockPoint = '',
  }) : subcategories = subcategories ?? [],
       productNames = productNames ?? [];

  String category;
  List<String> subcategories;
  List<String> productNames;
  String supplyType;
  num? stockQuantity;
  String stockPoint;

  SupplyLine copy() => SupplyLine(
    category: category,
    subcategories: [...subcategories],
    productNames: [...productNames],
    supplyType: supplyType,
    stockQuantity: stockQuantity,
    stockPoint: stockPoint,
  );

  Json toJson() => {
    'category': category.trim(),
    'subcategories': subcategories,
    'productNames': productNames,
    'productName': productNames.isEmpty ? '' : productNames.first,
    'supplyType': supplyType,
    'stockPoint': stockPoint,
    'stockQuantity': stockQuantity,
  };
}

class VendorRecord {
  VendorRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['vendorCode']);
  String get companyName => str(raw, const ['companyName', 'vendorName', 'contactPerson'], 'Vendor');
  String get contactName => str(raw, const ['vendorName', 'contactPerson']);
  String get phone => str(raw, const ['phone', 'mobileNumber1', 'mobileNumber']);
  String get alternatePhone => str(raw, const ['alternatePhone', 'mobileNumber2']);
  String get email => str(raw, const ['email']);
  String get gstin => str(raw, const ['gstin', 'gstNumber']).toUpperCase();
  String get category => str(raw, const ['vendorCategory', 'primaryCategory']);
  String get type => str(raw, const ['vendorType']);
  String get status => str(raw, const ['status'], 'active').toLowerCase();
  String get statusLabel => VendorStatuses.label(status);
  Color get statusColor => VendorStatuses.color(status);
  String get district => str(raw, const ['district', 'city']);
  String get taluk => str(raw, const ['taluk']);
  String get pincode => str(raw, const ['pincode', 'postalCode']);
  String get address => str(raw, const ['address']);
  String get state => str(raw, const ['state'], 'Tamil Nadu');
  String get country => str(raw, const ['country'], 'India');
  String get locationUrl => str(raw, const ['locationUrl', 'addressUrl']);
  num get radius => numOr(raw, const ['radius'], 25);
  num? get latitude => numOrNull(raw, const ['latitude']);
  num? get longitude => numOrNull(raw, const ['longitude']);
  String get dob => str(raw, const ['dob', 'dateOfBirth']);
  String get image => str(raw, const ['image', 'vendorImage', 'logo']);
  num get creditDays => numOr(raw, const ['creditDays']);
  num get creditLimit => numOr(raw, const ['creditLimit']);
  num get commission => numOr(raw, const ['commission']);
  String get reference => str(raw, const ['reference']);
  num get rating => numOr(raw, const ['rating']);
  num get rpcRating => numOr(raw, const ['rpcEmployeeRating']);
  num get customerRating => numOr(raw, const ['customerRating']);
  int get totalReviews {
    final n = numOrNull(raw, const ['totalReviews', 'totalRatings'])?.toInt() ?? 0;
    return n > 0 ? n : reviews.length;
  }

  int get complaintsCount => numOr(raw, const ['complaintsCount']).toInt();
  int get positiveCount => numOr(raw, const ['positiveReviewsCount']).toInt();
  int get negativeCount => numOr(raw, const ['negativeReviewsCount']).toInt();
  String get recommendation => str(raw, const ['ratingRecommendation']);
  bool get hasLoginAccess => boolOr(raw, const ['hasLoginAccess']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  num? get nearestDistanceKm => numOrNull(raw, const ['nearestDistanceKm']);

  bool get isPending => status == 'pending';
  bool get isBlocked => status == 'blocked';

  /// Staff the vendor is assigned to (names).
  String get assignedTo {
    final names = asJsonList(raw['assignedUsers']).map(userNameOf).where((s) => s.isNotEmpty).toList();
    if (names.isNotEmpty) return names.join(', ');
    final primary = userNameOf(raw['assignedToUser']);
    return primary.isNotEmpty ? primary : str(raw, const ['assignedTo']);
  }

  /// Ids of assigned staff (assignedUsers + assignedToUser).
  List<String> get assignedUserIds {
    final ids = <String>[];
    final list = raw['assignedUsers'];
    if (list is List) {
      for (final u in list) {
        final id = idOf(u);
        if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
      }
    }
    final primary = idOf(raw['assignedToUser']);
    if (primary.isNotEmpty && !ids.contains(primary)) ids.add(primary);
    return ids;
  }

  Json get _block => asJson(raw['blockDetails']);
  String get blockReason => str(_block, const ['reason']);
  String get blockRemarks => str(_block, const ['remarks']);
  String get blockedBy => str(_block, const ['blockedBy.name']);
  DateTime? get blockedAt => dateOrNull(_block, const ['blockedAt']);

  List<VendorReview> get reviews => asJsonList(raw['reviews']).map(VendorReview.new).toList();
  List<Json> get history => asJsonList(raw['history']);
  List<Json> get documents =>
      asJsonList(raw['documents']).where((d) => str(d, const ['url']).isNotEmpty).toList();

  /// Supply lines (category → subcategories → products), same fallbacks as
  /// VendorDetail.jsx `supplyDetailsList`.
  List<SupplyLine> get supplyLines {
    final details = asJsonList(
      raw['supplyDetails'],
    ).where((d) => str(d, const ['category']).isNotEmpty).toList();
    if (details.isNotEmpty) {
      return details.map((d) {
        final names = _strings(d['productNames']);
        final single = str(d, const ['productName']);
        return SupplyLine(
          category: str(d, const ['category']),
          subcategories: _strings(d['subcategories']).isNotEmpty
              ? _strings(d['subcategories'])
              : _strings(d['subCategory']),
          productNames: names.isNotEmpty ? names : (single.isEmpty ? [] : [single]),
          supplyType: str(d, const ['supplyType', 'productType'], 'wholesale').toLowerCase(),
          stockQuantity: numOrNull(d, const ['stockQuantity']),
          stockPoint: str(d, const ['stockPoint']),
        );
      }).toList();
    }
    final mappings = asJsonList(raw['productMappings']);
    if (mappings.isNotEmpty) {
      final groups = <String, SupplyLine>{};
      for (final m in mappings) {
        final cat = str(m, const ['category']);
        if (cat.isEmpty) continue;
        final type = str(m, const ['supplyType', 'productType'], 'wholesale').toLowerCase();
        final line = groups.putIfAbsent('$cat::$type', () {
          return SupplyLine(
            category: cat,
            supplyType: type,
            stockQuantity: numOrNull(m, const ['stockQuantity']),
          );
        });
        final sub = str(m, const ['subCategory']);
        final prod = str(m, const ['productName']);
        if (sub.isNotEmpty && !line.subcategories.contains(sub)) line.subcategories.add(sub);
        if (prod.isNotEmpty && !line.productNames.contains(prod)) line.productNames.add(prod);
      }
      return groups.values.toList();
    }
    final cat = str(raw, const ['productCategory']);
    if (cat.isEmpty) return const [];
    return [
      SupplyLine(
        category: cat,
        subcategories: _strings(raw['productSubCategories']).isNotEmpty
            ? _strings(raw['productSubCategories'])
            : _strings(raw['productSubCategory']),
        productNames: _strings(raw['productNames']).isNotEmpty
            ? _strings(raw['productNames'])
            : _strings(raw['productName']),
      ),
    ];
  }

  List<String> get productNames => {for (final l in supplyLines) ...l.productNames}.toList();
  List<String> get supplyCategories => {for (final l in supplyLines) l.category}.toList();

  List<Json> get branches {
    final b = asJsonList(raw['branchAddresses']);
    final list = b.isNotEmpty ? b : asJsonList(raw['addresses']);
    return list
        .where((x) => str(x, const ['address', 'city', 'district', 'addressTitle', 'title']).isNotEmpty)
        .toList();
  }

  List<Json> get vehicles {
    final v = asJsonList(raw['vehicles'])
        .where(
          (x) => str(x, const ['vehicleNumber', 'vehicleType', 'vehicleBrand', 'vehicleModel']).isNotEmpty,
        )
        .toList();
    if (v.isNotEmpty) return v;
    if (str(raw, const ['vehicleNumber']).isEmpty) return const [];
    return [
      {
        for (final k in const [
          'vehicleNumber',
          'vehicleType',
          'vehicleBrand',
          'vehicleModel',
          'vehicleLength',
          'vehicleDepth',
          'vehicleWidth',
          'vehicleCapacity',
          'vehicleImages',
        ])
          k: raw[k],
      },
    ];
  }

  List<Json> get stockPoints => asJsonList(raw['stockPoints']);

  /// Every pincode of the vendor (head office, branches, stock points).
  List<String> get pincodes => {
    pincode,
    str(raw, const ['stockPointPincode']),
    for (final b in branches) str(b, const ['pincode', 'postalCode']),
    for (final s in stockPoints) str(s, const ['pincode']),
  }.where((p) => p.isNotEmpty).toList();

  Json get performance => asJson(raw['performance']);
  List<Json> get assignedOrders => asJsonList(raw['assignedOrders']);
  List<Json> get completedOrders => asJsonList(raw['completedOrders']);

  String get searchText => [
    companyName,
    code,
    contactName,
    phone,
    district,
    type,
    gstin,
    category,
    ...productNames,
    ...pincodes,
  ].join(' ').toLowerCase();
}

class VendorReview {
  VendorReview(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get vendorId => str(raw, const ['vendorId', 'vendor._id', 'vendor.id']);
  String get vendorName => str(raw, const ['vendorName', 'companyName', 'vendor.companyName'], 'Vendor');
  String get source {
    final s = str(raw, const ['ratingSource', 'source']);
    if (s.isNotEmpty) return s;
    return str(raw, const ['customerName']).isNotEmpty ? 'customer' : 'rpc_employee';
  }

  bool get isRpc => source == 'rpc_employee';
  num get rating => numOr(raw, const ['avgRating', 'rating', 'overallRating']);
  String get comment => str(raw, const ['comment', 'reviewText', 'text']);
  String get reviewerName => str(raw, const ['reviewer.name', 'reviewerName', 'by'], 'RPC Staff');
  String get reviewerRole => str(raw, const ['reviewer.role']);
  String get customerName => str(raw, const ['customerName', 'customer.name'], 'Customer');
  String get displayName => isRpc ? reviewerName : customerName;
  String get orderId => str(raw, const ['orderId']);
  String get projectId => str(raw, const ['projectId']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'date']);
  String get complaintText => str(raw, const ['complaintText', 'complaint']);
  String get complaintType => str(raw, const ['complaintType']);
  bool get isComplaint =>
      boolOr(raw, const ['isComplaint']) || complaintText.isNotEmpty || (rating > 0 && rating <= 1.5);

  /// Criteria scores the reviewer filled in.
  List<(String, num)> get criteria {
    final keys = isRpc
        ? const [
            ('qualityOfMaterial', 'Material quality'),
            ('deliveryService', 'Delivery service'),
            ('onTimeDelivery', 'On-time delivery'),
            ('communication', 'Communication'),
            ('overallExperience', 'Overall experience'),
          ]
        : const [
            ('productQuality', 'Product quality'),
            ('deliveryQuality', 'Delivery quality'),
            ('behaviour', 'Behaviour'),
            ('overallSatisfaction', 'Overall satisfaction'),
          ];
    return [
      for (final (k, label) in keys)
        if (numOrNull(raw, [k]) != null) (label, numOrNull(raw, [k])!),
    ];
  }
}

class VendorNegotiation {
  VendorNegotiation(this.raw);
  final Json raw;

  String get sourceType => str(raw, const ['sourceType']);
  String get sourceNumber => str(raw, const ['sourceNumber']);
  String get customerName => str(raw, const ['customerName']);
  String get productName => str(raw, const ['productName'], 'Product');
  num? get originalRate => numOrNull(raw, const ['originalVendorRate']);
  num? get proposedRate => numOrNull(raw, const ['proposedRate']);
  num? get finalRate => numOrNull(raw, const ['finalNegotiatedRate']);
  DateTime? get date => dateOrNull(raw, const ['negotiationDate']);
  String get negotiatedBy => str(raw, const ['negotiatedBy']);
  String get status => str(raw, const ['status'], 'pending');
  String get remarks => str(raw, const ['remarks']);

  static Color statusColor(String s) => switch (s) {
    'accepted' => const Color(0xFF16A34A),
    'rejected' => const Color(0xFFDC2626),
    _ => const Color(0xFFD97706),
  };
}

class StaffOption {
  StaffOption(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['fullName', 'name', 'email'], 'Staff');
  String get email => str(raw, const ['email']);
  String get role => str(raw, const ['roleName', 'role.name', 'designation'], 'Staff');
  String get location => str(raw, const ['location', 'district']);
  String get subtitle => [role, location, email].where((s) => s.isNotEmpty).join(' • ');

  @override
  bool operator ==(Object other) => other is StaffOption && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class CategoryAssignment {
  CategoryAssignment(this.raw);
  final Json raw;

  String get category => str(raw, const ['category']);
  dynamic get assignedUser => raw['assignedUser'];
  String get assignedUserId => idOf(assignedUser);

  /// Round-robin staff of the rule (falls back to the single [assignedUser]).
  List<dynamic> get assignedUsers => _ruleUsers(raw);
  int get vendorCount => numOr(raw, const ['vendorCount']).toInt();
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);
  List<Json> get vendors => asJsonList(raw['vendors']);
}

class DistrictAssignment {
  DistrictAssignment(this.raw);
  final Json raw;

  String get district => str(raw, const ['district']);
  dynamic get assignedUser => raw['assignedUser'];
  String get assignedUserId => idOf(assignedUser);

  /// Round-robin staff of the district-wide rule.
  List<dynamic> get assignedUsers => _ruleUsers(raw);
  int get vendorCount => numOr(raw, const ['vendorCount']).toInt();
  List<CategoryAssignment> get categories =>
      asJsonList(raw['categoryAssignments']).map(CategoryAssignment.new).toList();
}

/// `assignedUsers` when present, else `[assignedUser]`, else none.
List<dynamic> _ruleUsers(Json raw) {
  final list = raw['assignedUsers'];
  if (list is List && list.isNotEmpty) return list;
  final single = raw['assignedUser'];
  return single == null || idOf(single).isEmpty ? const [] : [single];
}

/// One person on an assignment rule.
class RuleUser {
  const RuleUser({required this.id, required this.name, this.email = '', this.designation = ''});
  final String id;
  final String name;
  final String email;
  final String designation;
}

/// A vendor assignment rule as the web's VendorAssignment page flattens
/// GET /vendors/district-assignments: a district-wide rule, or a district +
/// product category rule, each with round-robin staff.
class VendorRule {
  const VendorRule({
    required this.ruleType,
    required this.district,
    this.category = '',
    required this.vendorCount,
    this.updatedAt,
    required this.users,
  });

  /// 'district' or 'category'.
  final String ruleType;
  final String district;
  final String category;
  final int vendorCount;
  final DateTime? updatedAt;
  final List<RuleUser> users;

  bool get isDistrict => ruleType == 'district';
  String get key => isDistrict ? 'district-$district' : 'cat-$district-$category';
  List<String> get userIds => [for (final u in users) u.id];
  String get userNames => users.map((u) => u.name).join(', ');

  /// Rules of every district (only those with staff assigned). [lookup]
  /// resolves raw user ids to known staff.
  static List<VendorRule> fromAssignments(List<DistrictAssignment> rows, {StaffOption? Function(String id)? lookup}) {
    List<RuleUser> users(List<dynamic> raw) {
      final seen = <String>{};
      final out = <RuleUser>[];
      for (final u in raw) {
        final id = idOf(u);
        if (id.isEmpty || !seen.add(id)) continue;
        final obj = u is Map ? asJson(u) : const <String, dynamic>{};
        final known = lookup?.call(id);
        out.add(
          RuleUser(
            id: id,
            name: str(obj, const ['fullName', 'name'], known?.name ?? 'Assigned Staff'),
            email: str(obj, const ['email'], known?.email ?? ''),
            designation: str(obj, const ['designation'], str(known?.raw ?? const {}, const ['designation'])),
          ),
        );
      }
      return out;
    }

    final rules = <VendorRule>[];
    for (final d in rows) {
      final du = users(d.assignedUsers);
      if (du.isNotEmpty) {
        rules.add(VendorRule(ruleType: 'district', district: d.district, vendorCount: d.vendorCount, users: du));
      }
      for (final c in d.categories) {
        final cu = users(c.assignedUsers);
        if (cu.isEmpty) continue;
        rules.add(
          VendorRule(
            ruleType: 'category',
            district: d.district,
            category: c.category,
            vendorCount: c.vendorCount,
            updatedAt: c.updatedAt,
            users: cu,
          ),
        );
      }
    }
    return rules;
  }
}

/// Vendor master rows (categories / types).
class VendorMaster {
  VendorMaster(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['code']);
  String get name => str(raw, const ['name', 'category', 'vendorType', 'type'], '—');
  bool get active => str(raw, const ['status'], 'active').toLowerCase() == 'active';
}

/// Permission snapshot for the vendor pages (same keys the web checks).
class VendorAccess {
  VendorAccess(this.p, AppUser? user) : isVendorUser = _isVendorLogin(p, user);

  factory VendorAccess.of(Permissions p, AppUser? user) => VendorAccess(p, user);

  final Permissions p;
  final bool isVendorUser;

  static const _m = ModuleKeys.vendors;

  // d5 (Vendor Management) checks every directory action on vendors-list → vendors-all.
  bool get canCreate => p.canCreate(_m, 'vendors-list', 'vendors-all');
  bool get canUpdate => p.canUpdate(_m, 'vendors-list', 'vendors-all');
  bool get canDelete => p.canDelete(_m, 'vendors-list', 'vendors-all');

  /// d5 tabs: Vendors (vendors-all), Vendor Assignment and Vendor Applications
  /// (both hidden from vendor logins).
  bool get canViewList => p.hasAccess(_m, 'vendors-list', 'vendors-all');
  bool get canViewAssignments => !isVendorUser && p.hasAccess(_m, 'vendors-list', 'vendor-assignment');
  bool get canViewApplications => !isVendorUser && p.hasAccess(_m, 'vendors-list', 'vendor-registration');

  /// d5 row actions: update permission, or the server's per-row canManage flag.
  bool canManageVendor(VendorRecord v) => canUpdate || v.raw['canManage'] == true;

  /// j5 (edit page) access: update on vendors-list (no page), or row canManage.
  bool get canEditVendors => p.canUpdate(_m, 'vendors-list');

  /// c4e Rate Negotiations tab.
  bool get canViewNegotiations => p.hasAccess(_m, 'vendors-list');

  /// Vendors.jsx shows staff-assignment / block / delete only to non-vendor logins.
  bool get canManage => canUpdate && !isVendorUser;

  /// VendorDetail.jsx: vendor-ratings create, or vendor-management update.
  bool get canRate => !isVendorUser && (p.canCreate(_m, 'vendor-ratings') || p.canUpdate(_m));
  bool get canDeleteReview => p.canDelete(_m, 'vendor-ratings');
  bool get canViewDashboard => p.hasAccess(_m, 'vendor-dashboard');

  bool _canList(String action) =>
      p.hasPermission(_m, submodule: 'vendors-list', action: action) ||
      p.hasPermission(_m, submodule: 'vendors-list', page: 'vendors-all', action: action);

  /// d5 Import (not for vendor logins; the web's canImport checks the create
  /// action) and Export buttons.
  bool get canImport => !isVendorUser && _canList('create');
  bool get canExport => _canList('export');

  static bool _isVendorLogin(Permissions p, AppUser? user) {
    if (p.isSuperAdmin || user == null) return false;
    final raw = user.raw;
    return user.isVendor ||
        str(raw, const ['designation']).toLowerCase() == 'vendor' ||
        idOf(raw['vendorId']).isNotEmpty ||
        user.roleName.toLowerCase().contains('vendor');
  }
}
