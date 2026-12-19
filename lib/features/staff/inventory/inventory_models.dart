import 'package:flutter/material.dart';

import '../../../core/utils/json.dart';
import '../permissions.dart';
import '../staff_nav.dart';

// Light wrappers over /api/inventory documents, read the way the live web
// panel reads them: the inventory dashboard (bundle k8), the items / stocks
// tabs (v2e, g2e), the item details modal (d2e) and the item form (c2e).

/// Movement types, in the web's order (R8).
const movementTypes = [
  'Purchase Inward',
  'Site Issue / Dispatch',
  'Maintenance Outward',
  'Return from Site',
  'Stock Adjustment',
  'Internal Transfer',
  'Scrap / Disposal',
];

/// Movement types shown with "+" (z8); every other type shows "−".
const inwardMovementTypes = ['Purchase Inward', 'Return from Site'];

/// The item form's built-in units, offered after the UOM master (c2e).
const defaultUnits = ['Nos', 'Units', 'Sets', 'Bags', 'Tons', 'Kg', 'Liters', 'Meters', 'Boxes', 'Sq.Ft'];

/// The movement form's unit choices (h2e).
const movementUnits = ['Nos', 'Units', 'Sets', 'Bags', 'Tons', 'Liters', 'Kg', 'Meters', 'Loads', 'Drums', 'Boxes'];

/// GST slabs the item form offers when /rfqs/masters/gst-rates is empty.
const defaultGstRates = <(num, String)>[
  (0, '0% GST'),
  (5, '5% GST'),
  (12, '12% GST'),
  (18, '18% GST'),
  (28, '28% GST'),
];

/// Quantity colours of the movement log: inward green, everything else orange.
const inwardQtyColor = Color(0xFF16A34A);
const outwardQtyColor = Color(0xFFEA580C);

/// The movement type tag colour (L8: success / orange / error / warning / default).
Color movementColor(String type) => switch (type) {
  'Purchase Inward' => const Color(0xFF16A34A),
  'Site Issue / Dispatch' => const Color(0xFFEA580C),
  'Maintenance Outward' || 'Scrap / Disposal' => const Color(0xFFDC2626),
  'Return from Site' => const Color(0xFFD97706),
  _ => const Color(0xFF64748B),
};

IconData movementIcon(String type) => switch (type) {
  'Purchase Inward' => Icons.south_west_rounded,
  'Return from Site' => Icons.keyboard_return_rounded,
  'Site Issue / Dispatch' => Icons.local_shipping_outlined,
  'Maintenance Outward' => Icons.build_outlined,
  'Stock Adjustment' => Icons.tune_rounded,
  'Internal Transfer' => Icons.swap_horiz_rounded,
  'Scrap / Disposal' => Icons.delete_sweep_outlined,
  _ => Icons.sync_alt_rounded,
};

/// Condition tag colours of the dashboard (O8); anything else is slate.
Color conditionColor(String condition) => switch (condition) {
  'New' => const Color(0xFF10B981),
  'Good' => const Color(0xFF0284C7),
  'Fair' => const Color(0xFFF59E0B),
  'Needs Repair' => const Color(0xFFEA580C),
  'Under Maintenance' => const Color(0xFFEF4444),
  _ => const Color(0xFF64748B),
};

/// Item status tag colours of the dashboard catalogue (success / processing /
/// error / warning / default).
Color assetStatusColor(String status) => switch (status) {
  'Available' => const Color(0xFF16A34A),
  'In Use' => const Color(0xFF2563EB),
  'Under Maintenance' => const Color(0xFFDC2626),
  'Low Stock' => const Color(0xFFD97706),
  _ => const Color(0xFF64748B),
};

/// `Number(v)` of a raw field, 0 when missing or not a number.
num _n(Json raw, String key) => numOr(raw, [key]);

class StockItem {
  StockItem(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);

  /// `sku || itemId` ('' when neither is set).
  String get sku => str(raw, const ['sku', 'itemId']);

  /// The raw `itemId` (asset tag) only.
  String get itemId => str(raw, const ['itemId']);
  String get name => str(raw, const ['name', 'itemName']);
  String get inventoryType => str(raw, const ['inventoryType'], 'Inward');
  String get category => str(raw, const ['category']);
  String get categoryId => idOf(raw['categoryId']);
  String get subcategory => str(raw, const ['subcategory']);
  String get description => str(raw, const ['description']);
  String get brand => str(raw, const ['brand']);
  String get specification => str(raw, const ['specification']);
  String get unit => str(raw, const ['unit'], 'Nos');

  /// `stockPoint || location || 'Main Yard'`.
  String get stockPoint => str(raw, const ['stockPoint', 'location'], 'Main Yard');

  /// The raw `location` only (the dashboard groups by it).
  String get location => str(raw, const ['location']);
  num get openingStock => _n(raw, 'openingStock');
  num get quantity => _n(raw, 'quantity');
  num get minStock => _n(raw, 'minStockLevel');
  num get reorderLevel => _n(raw, 'reorderLevel');
  num get maxStock => _n(raw, 'maxStockLevel');
  num? get gstRate => numOrNull(raw, const ['gstRate']);
  num get unitPrice => _n(raw, 'unitPrice');
  num get totalCost => _n(raw, 'totalCost');

  /// The details modal: `gstLabel`, else "18% GST" from `gstRate`, else ''.
  String get gstLabel {
    final l = str(raw, const ['gstLabel']);
    if (l.isNotEmpty) return l;
    return gstRate == null ? '' : '${_num(gstRate!)}% GST';
  }

  String get image => str(raw, const ['image']);

  /// `remarks || notes`.
  String get remarks => str(raw, const ['remarks', 'notes']);

  /// `status || 'Active'`.
  String get status => str(raw, const ['status'], 'Active');

  /// The raw status ('' when missing).
  String get rawStatus => str(raw, const ['status']);
  String get condition => str(raw, const ['condition']);
  String get itemType => str(raw, const ['itemType']);
  String get companyName => str(raw, const ['companyName']);
  String get companyId => str(raw, const ['companyId']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);

  /// The web shows Active for Active / Available, anything else as Inactive.
  bool get isActive => status == 'Active' || status == 'Available';

  bool _has(String key) => raw[key] != null;

  /// Opening Stock column: `openingStock`, or `quantity || 0` when it was never set.
  num get openingDisplay => _has('openingStock') ? openingStock : quantity;

  /// Current Balance column: `quantity`, or `openingStock || 0` when it was never set.
  num get balance => _has('quantity') ? quantity : openingStock;

  /// `Number(totalCost) || Number(unitPrice) * Number(quantity) || 0`.
  num get valuation => totalCost != 0 ? totalCost : unitPrice * quantity;

  /// The Current Balance tag: "Low" at or below the minimum, else "Reorder"
  /// at or below the reorder level, else none ('').
  String get stockLevel {
    if (minStock > 0 && balance <= minStock) return 'Low';
    if (reorderLevel > 0 && balance <= reorderLevel) return 'Reorder';
    return '';
  }

  /// The Current Balance colour: red when low, amber at reorder, else green.
  Color get balanceColor => switch (stockLevel) {
    'Low' => const Color(0xFFEF4444),
    'Reorder' => const Color(0xFFD97706),
    _ => const Color(0xFF16A34A),
  };

  static String _num(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

/// Case-insensitive regex test like the server's `$regex` / `$options: "i"`,
/// falling back to a plain "contains" when [pattern] is not a valid regex.
bool _regexHit(String pattern, String text) {
  try {
    return RegExp(pattern, caseSensitive: false).hasMatch(text);
  } on FormatException {
    return text.toLowerCase().contains(pattern.toLowerCase());
  }
}

/// The items tab filters (search, category, type, stock point, status),
/// applied the way GET /inventory applies them (getInventoryService): exact
/// category / type / status, the stock point matched against stockPoint or
/// location, and the search text against eleven fields. Null means "all".
@immutable
class InventoryItemFilter {
  const InventoryItemFilter({this.search = '', this.category, this.type, this.stockPoint, this.status});

  final String search;
  final String? category;
  final String? type;
  final String? stockPoint;
  final String? status;

  static const searchFields = [
    'name',
    'sku',
    'itemId',
    'category',
    'subcategory',
    'brand',
    'stockPoint',
    'location',
    'specification',
    'description',
    'remarks',
  ];

  /// The web's "Clear" button shows while any filter is set.
  bool get isActive => search.isNotEmpty || category != null || type != null || stockPoint != null || status != null;

  /// The number of filters set in the filter sheet (not the search box).
  int get sheetCount => [category, stockPoint, status].whereType<String>().length;

  InventoryItemFilter copyWith({String? search}) => InventoryItemFilter(
    search: search ?? this.search,
    category: category,
    type: type,
    stockPoint: stockPoint,
    status: status,
  );

  bool matches(StockItem item) {
    final raw = item.raw;
    String field(String key) {
      final v = raw[key];
      return v == null || v is Map || v is List ? '' : '$v';
    }

    if (category != null && field('category') != category) return false;
    if (type != null && field('inventoryType') != type) return false;
    if (status != null && field('status') != status) return false;
    if (stockPoint != null && !_regexHit(stockPoint!, field('stockPoint')) && !_regexHit(stockPoint!, field('location'))) {
      return false;
    }
    if (search.isEmpty) return true;
    return searchFields.any((k) => _regexHit(search, field(k)));
  }

  List<StockItem> apply(List<StockItem> items) => items.where(matches).toList();
}

/// The items tab KPIs — GET /inventory/stats' fields, with the same formulas
/// (the web falls back to computing them from the listed items).
class InventoryStats {
  InventoryStats.fromJson(Json raw)
    : totalItems = numOr(raw, const ['totalItems']).toInt(),
      inwardItems = numOr(raw, const ['inwardItems']).toInt(),
      outwardItems = numOr(raw, const ['outwardItems']).toInt(),
      lowStockCount = numOr(raw, const ['lowStockCount']).toInt(),
      reorderCount = numOr(raw, const ['reorderCount']).toInt(),
      totalOpeningStock = numOr(raw, const ['totalOpeningStock', 'totalQuantity']);

  InventoryStats.of(List<StockItem> items)
    : totalItems = items.length,
      inwardItems = items.where((i) => i.raw['inventoryType'] == 'Inward').length,
      outwardItems = items.where((i) => i.raw['inventoryType'] == 'Outward').length,
      lowStockCount = items.where((i) => i.minStock > 0 && i.quantity <= i.minStock).length,
      reorderCount = items.where((i) => i.reorderLevel > 0 && i.quantity <= i.reorderLevel).length,
      totalOpeningStock = items.fold<num>(0, (s, i) => s + i.openingStock);

  final int totalItems;
  final int inwardItems;
  final int outwardItems;
  final int lowStockCount;
  final int reorderCount;
  final num totalOpeningStock;

  /// "Low Stock / Reorder": the two counts added (an item can be in both).
  int get attention => lowStockCount + reorderCount;
}

class StockMovement {
  StockMovement(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get inventoryId => idOf(raw['inventoryId']);
  String get itemId => str(raw, const ['itemId']);
  String get material => str(raw, const ['material']);
  String get type => str(raw, const ['movementType']);
  num get quantity => numOr(raw, const ['quantity']);

  /// The raw unit ('' when missing; the log table shows "Nos" then).
  String get unit => str(raw, const ['unit']);
  DateTime? get date => dateOrNull(raw, const ['date']);

  /// `date || createdAt` (the dashboard's date filter).
  DateTime? get dateOrCreated => dateOrNull(raw, const ['date', 'createdAt']);
  String get reference => str(raw, const ['reference']);
  String get allocatedTo => str(raw, const ['allocatedTo']);
  String get location => str(raw, const ['location']);
  String get notes => str(raw, const ['notes']);
  bool get isInward => inwardMovementTypes.contains(type);

  /// "+" for inward types, "−" for the rest.
  String get sign => isInward ? '+' : '−';
  Color get color => movementColor(type);
  Color get qtyColor => isInward ? inwardQtyColor : outwardQtyColor;
}

/// The Stocks tab KPIs (g2e), over the listed movements.
class MovementStats {
  MovementStats.of(List<StockMovement> rows)
    : total = rows.length,
      inward = rows.where((m) => m.isInward).length,
      dispatches = rows.where((m) => m.type == 'Site Issue / Dispatch').length,
      maintenance = rows.where((m) => m.type == 'Maintenance Outward' || m.type == 'Scrap / Disposal').length;

  final int total;
  final int inward;
  final int dispatches;
  final int maintenance;
}

/// Inventory master rows (categories carry subcategories).
class InventoryCategory {
  InventoryCategory(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);

  /// `name || title`.
  String get name => str(raw, const ['name', 'title']);
  List<String> get subcategories {
    final s = raw['subcategories'];
    if (s is! List) return const [];
    return s
        .map((e) => e is Map ? str(asJson(e), const ['name']) : '$e')
        .where((e) => e.trim().isNotEmpty)
        .toList();
  }
}

/// A company of GET /companies, offered by the item form's "Source from
/// Company Sales Product" section.
class SourceCompany {
  SourceCompany(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name']);
  String get companyId => str(raw, const ['companyId']);

  /// "ABC Infra (CMP-0001)".
  String get label => companyId.isEmpty ? name : '$name ($companyId)';
}

/// A product of a company's sales catalogue (GET /companies/:id/products).
class CompanyProduct {
  CompanyProduct(this.raw);
  final Json raw;

  /// `_id || productId`.
  String get id => str(raw, const ['_id', 'productId']);
  String get name => str(raw, const ['name']);
  String get brand => str(raw, const ['brand']);
  String get category => str(raw, const ['category']);
  String get subCategory => str(raw, const ['subCategory']);
  String get unit => str(raw, const ['unit']);
  String get specification => str(raw, const ['specification']);
  String get description => str(raw, const ['description']);
  num get rate => numOr(raw, const ['rate']);
  num get quantityAvailable => numOr(raw, const ['quantityAvailable']);

  /// "Name [Brand] — ₹rate/unit (n available)", the web's option text.
  String get label => [
    name,
    if (brand.isNotEmpty) '[$brand]',
    if (rate != 0) '— ₹${StockItem._num(rate)}/${unit.isEmpty ? 'unit' : unit}',
    if (quantityAvailable > 0) '(${StockItem._num(quantityAvailable)} available)',
  ].join(' ');
}

/// The web's permission checks for the inventory pages (v2e / g2e).
class InventoryAccess {
  InventoryAccess(this.p);
  final Permissions p;

  static const _m = ModuleKeys.inventory;
  static const _items = 'inventory-items';
  static const _stock = 'inventory-stock-reports';

  /// `isStaffOrAdmin`: an active panel login.
  bool get _staff => p.isActive;

  /// "Create Inventory": super admin, a create right on the items / module,
  /// or any active staff login (the server still checks the right).
  bool get canCreate => p.isSuperAdmin || p.canCreate(_m, _items) || p.canCreate(_m) || _staff;

  /// "Edit Item": same rule with the update right.
  bool get canUpdate => p.isSuperAdmin || p.canUpdate(_m, _items) || p.canUpdate(_m) || _staff;

  /// "Delete Item": super admin or a delete right (no staff fallback).
  bool get canDelete => p.isSuperAdmin || p.canDelete(_m, _items) || p.canDelete(_m);

  /// "Delete Log" on a stock movement.
  bool get canDeleteMovement => p.isSuperAdmin || p.canDelete(_m, _stock);

  /// The item form's inline "add master" boxes are for the super admin only.
  bool get canAddMasters => p.isSuperAdmin;

  /// Whether GET /inventory/stats answers (it needs view on the inventory
  /// dashboard); the items tab counts the listed items otherwise.
  bool get canReadStats => p.hasAccess(_m, 'inventory-dashboard');
}
