import '../../../core/utils/json.dart';
import '../reports/ops_kit.dart';
import '../widgets/date_preset_filter.dart';

// Models for /api/vehicles (Vehicle model with embedded expenses, timeline
// and reminders). Light wrappers over the raw JSON with defensive getters.

const vehicleTypes = [
  'Tipper',
  'Transit Mixer',
  'Heavy Truck',
  'Tractor',
  'JCB / Excavator',
  'Commercial Van',
  'Pickup Truck',
  'Passenger Car',
  'Two Wheeler',
  'Other',
];

const fuelTypes = ['Diesel', 'Petrol', 'Electric', 'CNG', 'Hybrid'];

const vehicleStatuses = ['Active', 'Under Maintenance', 'In Transit', 'Idle / Parked', 'Decommissioned'];

/// The directory's Vehicle Type filter (the web lists eight of the ten types).
const directoryTypeFilters = [
  'Tipper',
  'Transit Mixer',
  'Heavy Truck',
  'Tractor',
  'JCB / Excavator',
  'Commercial Van',
  'Pickup Truck',
  'Passenger Car',
];

/// The directory's Status filter (no Decommissioned on the web).
const directoryStatusFilters = ['Active', 'Under Maintenance', 'In Transit', 'Idle / Parked'];

/// `expiryStatus` filter values of GET /vehicles (value → label).
const complianceFilters = <(String, String)>[
  ('insurance_expiring', 'Insurance Expiring (<30 days)'),
  ('insurance_expired', 'Insurance Expired'),
  ('fc_expiring', 'FC Expiring (<30 days)'),
  ('fc_expired', 'FC Expired'),
];

/// Expense categories (stored value → ExpenseModal label).
const expenseTypes = <(String, String)>[
  ('Petrol / Fuel', 'Petrol / Diesel / Fuel'),
  ('Service & Maintenance', 'Service & Maintenance'),
  ('Insurance Renewal', 'Insurance Renewal'),
  ('FC Renewal', 'FC (Fitness Cert) Renewal'),
  ('Toll / FASTag Recharge', 'Toll / FASTag Recharge'),
  ('Road Tax / Permit', 'Road Tax / Permit'),
  ('Tire Replacement', 'Tire Replacement'),
  ('Other', 'Other Miscellaneous'),
];

String expenseTypeLabel(String v) => expenseTypes.firstWhere((e) => e.$1 == v, orElse: () => (v, v)).$2;

/// Expense Tracker tabs (`expenseType` value → tab label); null = All Expenses.
const expenseTabs = <(String?, String)>[
  (null, 'All Expenses'),
  ('Petrol / Fuel', 'Fuel (Petrol / Diesel)'),
  ('Service & Maintenance', 'Service & Maintenance'),
  ('Insurance Renewal', 'Insurance Renewals'),
  ('FC Renewal', 'FC Renewals'),
  ('Toll / FASTag Recharge', 'FASTag / Toll'),
];

/// Antd tag colour of an expense category (Expense Tracker, detail modal).
/// The vehicle drawer's table has no Toll → cyan case ([withToll] false).
String expenseTypeTagColor(String type, {bool withToll = true}) {
  if (type == 'Petrol / Fuel') return 'gold';
  if (type == 'Service & Maintenance') return 'orange';
  if (type.contains('Renewal')) return 'green';
  if (withToll && type.contains('Toll')) return 'cyan';
  return 'blue';
}

const paymentModes = [
  'Online Transfer / UPI',
  'Cash',
  'Company Card',
  'Fastag Wallet',
  'Credit / Cheque',
  'Other',
];

const serviceCategories = <(String, String)>[
  ('Routine Maintenance', 'Routine Maintenance'),
  ('Oil Change', 'Oil & Filter Change'),
  ('Major Repair', 'Major Repair'),
  ('Tires', 'Tire Rotation / Replacement'),
  ('Engine & Electrical', 'Engine & Electrical'),
  ('Brakes & Suspension', 'Brakes & Suspension'),
  ('Other', 'Other'),
];

const reminderTypes = <(String, String)>[
  ('INSURANCE_EXPIRY', 'Insurance'),
  ('FC_EXPIRY', 'FC Expiry'),
  ('LOW_TOLL_BALANCE', 'Low FASTag'),
  ('NEXT_SERVICE_DUE', 'Service Due'),
  ('ROAD_TAX_EXPIRY', 'Road Tax'),
  ('PUC_EXPIRY', 'PUC'),
  ('CUSTOM', 'Custom'),
];

String reminderTypeLabel(String v) =>
    reminderTypes.firstWhere((e) => e.$1 == v, orElse: () => (v, v.replaceAll('_', ' '))).$2;

/// Reminders & Alerts tabs (`reminderType` → label); null = All Alerts.
const reminderTabs = <(String?, String)>[
  (null, 'All Alerts'),
  ('INSURANCE_EXPIRY', 'Insurance Expiries'),
  ('FC_EXPIRY', 'FC Expiries'),
  ('LOW_TOLL_BALANCE', 'Low FASTag Balance'),
  ('NEXT_SERVICE_DUE', 'Next Service Due'),
];

const reminderSeverities = ['Critical', 'High', 'Medium', 'Low'];
const reminderStatusFilters = ['Overdue', 'Due Soon', 'Active', 'Resolved'];

/// Antd tag colour of an alert type (Reminders & Alerts table).
String reminderTypeTagColor(String type) => switch (type) {
  'INSURANCE_EXPIRY' => 'volcano',
  'FC_EXPIRY' => 'purple',
  'LOW_TOLL_BALANCE' => 'red',
  'NEXT_SERVICE_DUE' => 'orange',
  _ => 'blue',
};

/// Antd tag colour of a reminder severity.
String severityTagColor(String severity) => switch (severity) {
  'Critical' => 'red',
  'High' => 'orange',
  'Medium' => 'gold',
  _ => 'blue',
};

/// The Reminders & Alerts tab's counts and client-side filter (web W4e).
/// "Pending" there means any status other than Resolved.
class ReminderBoard {
  ReminderBoard(this.all);
  final List<VehicleReminder> all;

  bool _pending(VehicleReminder r) => r.status != 'Resolved';

  int get critical => all.where((r) => r.severity == 'Critical' && _pending(r)).length;
  int get high => all.where((r) => r.severity == 'High' && _pending(r)).length;
  int get pending => all.where(_pending).length;

  /// Tab badge: All Alerts counts every reminder, the type tabs only pending ones.
  int tabCount(String? type) =>
      type == null ? all.length : all.where((r) => r.reminderType == type && _pending(r)).length;

  List<VehicleReminder> filter({String? type, String? severity, String? status, String search = ''}) {
    final q = search.toLowerCase();
    return all.where((r) {
      if (type != null && r.reminderType != type) return false;
      if (severity != null && r.severity != severity) return false;
      if (status != null && r.status != status) return false;
      if (q.isEmpty) return true;
      return r.title.toLowerCase().contains(q) ||
          r.vehicleNo.toLowerCase().contains(q) ||
          r.vehicleName.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q);
    }).toList();
  }
}

/// Expense category that renews / clears a reminder type ("Log Renewal").
String? expenseTypeForReminder(String reminderType) => switch (reminderType) {
  'INSURANCE_EXPIRY' => 'Insurance Renewal',
  'FC_EXPIRY' => 'FC Renewal',
  'LOW_TOLL_BALANCE' => 'Toll / FASTag Recharge',
  'NEXT_SERVICE_DUE' => 'Service & Maintenance',
  'ROAD_TAX_EXPIRY' => 'Road Tax / Permit',
  _ => null,
};

class Vehicle {
  Vehicle(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['vehicleId']);
  String get vehicleName => str(raw, const ['vehicleName'], 'Vehicle');
  String get vehicleNo => str(raw, const ['vehicleNo']);
  String get brand => str(raw, const ['brand']);
  String get model => str(raw, const ['model']);
  String get vehicleType => str(raw, const ['vehicleType']);
  String get fuelType => str(raw, const ['fuelType']);
  String get status => str(raw, const ['status'], 'Active');
  String get ownerName => str(raw, const ['ownerName']);
  String get location => str(raw, const ['location']);
  String get assignedDriver => str(raw, const ['assignedDriver']);
  String get driverContact => str(raw, const ['driverContact']);
  num get mileageKm => numOr(raw, const ['mileageKm']);
  num get lastServiceKm => numOr(raw, const ['lastServiceKm']);
  num get nextServiceKm => numOr(raw, const ['nextServiceKm']);
  DateTime? get nextServiceDate => dateOrNull(raw, const ['nextServiceDate']);
  DateTime? get purchaseDate => dateOrNull(raw, const ['purchaseDate']);
  String get purchasedFrom => str(raw, const ['purchasedFrom']);
  num get purchasePrice => numOr(raw, const ['purchasePrice']);
  String get invoiceNumber => str(raw, const ['invoiceNumber']);
  DateTime? get insuranceIssuedDate => dateOrNull(raw, const ['insuranceIssuedDate']);
  DateTime? get insuranceExpiryDate => dateOrNull(raw, const ['insuranceExpiryDate']);
  String get insurancePolicyNo => str(raw, const ['insurancePolicyNo']);
  String get insuranceProvider => str(raw, const ['insuranceProvider']);
  DateTime? get fcIssuedDate => dateOrNull(raw, const ['fcIssuedDate']);
  DateTime? get fcExpiryDate => dateOrNull(raw, const ['fcExpiryDate']);
  String get fcCertificateNo => str(raw, const ['fcCertificateNo']);
  DateTime? get roadTaxExpiryDate => dateOrNull(raw, const ['roadTaxExpiryDate']);
  DateTime? get pucExpiryDate => dateOrNull(raw, const ['pucExpiryDate']);
  String get fastagId => str(raw, const ['fastagId']);
  num get tollBalance => numOr(raw, const ['tollBalance']);
  num get tollBalanceMinAlert {
    final v = numOr(raw, const ['tollBalanceMinAlert']);
    return v <= 0 ? 500 : v;
  }

  bool get lowToll => tollBalance <= tollBalanceMinAlert;
  String get image => str(raw, const ['image']);
  String get rcDocument => str(raw, const ['rcDocument']);
  String get insuranceDocument => str(raw, const ['insuranceDocument']);
  String get fcDocument => str(raw, const ['fcDocument']);
  String get notes => str(raw, const ['notes']);
  String get createdBy => str(raw, const ['createdBy']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  List<VehicleExpense> get expenses => asJsonList(raw['expenses']).map(VehicleExpense.new).toList();
  List<VehicleTimelineEntry> get timeline =>
      asJsonList(raw['timeline']).map(VehicleTimelineEntry.new).toList();

  String get subtitle => [
    [brand, model].where((s) => s.isNotEmpty).join(' '),
    vehicleType,
    fuelType,
  ].where((s) => s.isNotEmpty).join(' • ');

  String get pickerLabel => '$vehicleNo — $vehicleName';
}

class VehicleExpense {
  VehicleExpense(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get expenseId => str(raw, const ['expenseId', '_id']);
  String get vehicleId => idOf(raw['vehicleId']);
  String get vehicleNo => str(raw, const ['vehicleNo']);
  String get vehicleName => str(raw, const ['vehicleName']);
  String get expenseType => str(raw, const ['expenseType'], 'Other');
  String get title => str(raw, const ['title'], 'Expense');
  num get amount => numOr(raw, const ['amount']);
  DateTime? get expenseDate => dateOrNull(raw, const ['expenseDate', 'createdAt']);
  num get odometerKm => numOr(raw, const ['odometerKm']);
  num get fuelLiters => numOr(raw, const ['fuelLiters']);
  num get fuelRatePerLiter => numOr(raw, const ['fuelRatePerLiter']);
  String get fuelStation => str(raw, const ['fuelStation']);
  String get serviceCenter => str(raw, const ['serviceCenter']);
  String get serviceCategory => str(raw, const ['serviceCategory']);
  num get nextServiceKmDue => numOr(raw, const ['nextServiceKmDue']);
  DateTime? get nextServiceDateDue => dateOrNull(raw, const ['nextServiceDateDue']);
  DateTime? get newValidUntilDate => dateOrNull(raw, const ['newValidUntilDate']);
  String get paymentMode => str(raw, const ['paymentMode']);
  String get invoiceNumber => str(raw, const ['invoiceNumber']);
  String get receiptDocument => str(raw, const ['receiptDocument']);
  String get notes => str(raw, const ['notes']);
  String get createdBy => str(raw, const ['createdBy']);

  bool get isFuel => expenseType == 'Petrol / Fuel';
  bool get isService => expenseType == 'Service & Maintenance';
  bool get isRenewal => expenseType == 'Insurance Renewal' || expenseType == 'FC Renewal';
}

class VehicleReminder {
  VehicleReminder(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get vehicleId => idOf(raw['vehicleId']);
  String get vehicleNo => str(raw, const ['vehicleNo']);
  String get vehicleName => str(raw, const ['vehicleName']);
  String get reminderType => str(raw, const ['reminderType'], 'CUSTOM');
  String get title => str(raw, const ['title'], 'Reminder');
  String get description => str(raw, const ['description']);
  DateTime? get dueDate => dateOrNull(raw, const ['dueDate']);
  num get dueMileageKm => numOr(raw, const ['dueMileageKm']);
  String get status => str(raw, const ['status'], 'Active');
  String get severity => str(raw, const ['severity'], 'Medium');
  String get resolutionNotes => str(raw, const ['resolutionNotes']);
  DateTime? get resolvedAt => dateOrNull(raw, const ['resolvedAt']);
  String get resolvedBy => str(raw, const ['resolvedBy']);
  bool get isOpen => status != 'Resolved' && status != 'Dismissed';
  int? get daysLeft => daysUntil(dueDate);
}

class VehicleTimelineEntry {
  VehicleTimelineEntry(this.raw);
  final Json raw;

  String get actionType => str(raw, const ['actionType']);
  String get title => str(raw, const ['title'], 'Update');
  String get description => str(raw, const ['description']);
  String get performedBy => str(raw, const ['performedBy']);
  DateTime? get timestamp => dateOrNull(raw, const ['timestamp', 'createdAt']);
  String get vehicleId => idOf(raw['vehicleId']);
  String get vehicleNo => str(raw, const ['vehicleNo']);

  /// Fields the web dashboard reads off each event for its spend KPI
  /// (`amount`, `category || type`) and date filter (`date || createdAt`).
  num get amount => numOr(raw, const ['amount']);
  String get category => str(raw, const ['category', 'type']);
  DateTime? get date => dateOrNull(raw, const ['date', 'createdAt']);
}

/// The fleet dashboard's useMemo chain (web d7): vehicles (by
/// `createdAt || updatedAt`) and recent timeline events (by `date || createdAt`)
/// are kept to the date preset, then counted.
class FleetDashboardStats {
  FleetDashboardStats({
    required List<Vehicle> vehicles,
    required List<VehicleTimelineEntry> activity,
    required DatePresetValue range,
  }) : vehicles = vehicles.where((v) => range.contains(dateOrNull(v.raw, const ['createdAt', 'updatedAt']))).toList(),
       activity = activity.where((e) => range.contains(e.date)).toList() {
    String status(Vehicle v) => str(v.raw, const ['status']).toLowerCase();
    total = this.vehicles.length;
    active = this.vehicles.where((v) => status(v) == 'active').length;
    underMaintenance =
        this.vehicles.where((v) => const ['under maintenance', 'maintenance', 'service'].contains(status(v))).length;
    idle = total - active - underMaintenance < 0 ? 0 : total - active - underMaintenance;
    for (final e in this.activity) {
      final amount = e.amount;
      totalSpent += amount;
      final cat = e.category.toLowerCase();
      if (cat.contains('fuel')) {
        fuelSpent += amount;
      } else if (cat.contains('service') || cat.contains('maint')) {
        serviceSpent += amount;
      }
    }
  }

  final List<Vehicle> vehicles;
  final List<VehicleTimelineEntry> activity;
  late final int total;
  late final int active;
  late final int underMaintenance;
  late final int idle;
  num totalSpent = 0;
  num fuelSpent = 0;
  num serviceSpent = 0;

  /// Fleet Availability Ratio: `Math.round(active / total * 100)`, 0 when empty.
  int get availability => total > 0 ? (active / total * 100).round() : 0;
}

class FleetStats {
  FleetStats(this.raw);
  final Json raw;

  int get total => numOr(raw, const ['fleet.total']).toInt();
  int get active => numOr(raw, const ['fleet.active']).toInt();
  int get underMaintenance => numOr(raw, const ['fleet.underMaintenance']).toInt();
  int get idle => numOr(raw, const ['fleet.idle']).toInt();
  int get insuranceExpiring => numOr(raw, const ['alerts.insuranceExpiring']).toInt();
  int get insuranceExpired => numOr(raw, const ['alerts.insuranceExpired']).toInt();
  int get fcExpiring => numOr(raw, const ['alerts.fcExpiring']).toInt();
  int get fcExpired => numOr(raw, const ['alerts.fcExpired']).toInt();
  int get lowTollVehicles => numOr(raw, const ['alerts.lowTollVehicles']).toInt();
  int get totalCriticalAlerts => numOr(raw, const ['alerts.totalCriticalAlerts']).toInt();
  num get totalSpent => numOr(raw, const ['financials.totalSpent']);
  num get fuelSpent => numOr(raw, const ['financials.fuelSpent']);
  num get serviceSpent => numOr(raw, const ['financials.serviceSpent']);
}

class ExpenseAnalytics {
  ExpenseAnalytics(this.raw);
  final Json raw;

  num get totalAmount => numOr(raw, const ['summary.totalAmount']);
  int get totalCount => numOr(raw, const ['summary.totalExpensesCount']).toInt();
  List<ChartPoint> get byCategory => [
    for (final j in asJsonList(raw['byCategory']))
      ChartPoint(str(j, const ['_id', 'name'], 'Other'), numOr(j, const ['totalAmount', 'value'])),
  ];
  List<Json> get monthlyTrends => asJsonList(raw['monthlyTrends']);
}

/// One point of the dashboard's "Fleet Expense Breakdown & Trend" chart.
typedef FleetTrendPoint = ({String name, num total, num fuel, num service});

/// `analytics.monthlyTrends` as `month/year` points; without analytics (or
/// without that key) the web plots Prev 3M / Prev 2M / Current from the
/// period spend (25 % / 35 % / 100 %).
List<FleetTrendPoint> fleetTrend(ExpenseAnalytics? a, FleetDashboardStats s) {
  final trends = a?.raw['monthlyTrends'];
  if (trends is List) {
    return [
      for (final t in asJsonList(trends))
        (
          name: '${pick(t, '_id.month') ?? ''}/${pick(t, '_id.year') ?? ''}',
          total: numOr(t, const ['totalAmount']),
          fuel: numOr(t, const ['fuelAmount']),
          service: numOr(t, const ['serviceAmount']),
        ),
    ];
  }
  return [
    (name: 'Prev 3M', total: s.totalSpent * .25, fuel: s.fuelSpent * .25, service: s.serviceSpent * .25),
    (name: 'Prev 2M', total: s.totalSpent * .35, fuel: s.fuelSpent * .35, service: s.serviceSpent * .35),
    (name: 'Current', total: s.totalSpent, fuel: s.fuelSpent, service: s.serviceSpent),
  ];
}

/// "Expense Category Split": `analytics.byCategory`, or the web's placeholder
/// Fuel / Service & Maintenance pair (100 / 50 when the period has no spend).
List<ChartPoint> fleetCategorySplit(ExpenseAnalytics? a, FleetDashboardStats s) {
  final cats = a?.raw['byCategory'];
  if (cats is List) return a!.byCategory;
  return [
    ChartPoint('Fuel', s.fuelSpent == 0 ? 100 : s.fuelSpent),
    ChartPoint('Service & Maintenance', s.serviceSpent == 0 ? 50 : s.serviceSpent),
  ];
}

/// Expense Tracker KPIs (web H4e): the total is the analytics total for the
/// chosen vehicle when non-zero, else the listed records' sum; the average
/// divides that total by the listed records.
class ExpenseTotals {
  ExpenseTotals(ExpenseAnalytics? analytics, List<VehicleExpense> items)
    : records = items.length,
      vehiclesRecorded = items.map((e) => str(e.raw, const ['vehicleNo'])).toSet().length,
      total = (analytics?.totalAmount ?? 0) != 0
          ? analytics!.totalAmount
          : items.fold<num>(0, (s, e) => s + e.amount);

  final int records;
  final int vehiclesRecorded;
  final num total;
  num get average => records > 0 ? (total / records).round() : 0;
}

/// Inspect drawer's validity bar: 0 when unset, full when expired, else the
/// share of a year left (10–100 %).
int validityPercent(int? daysLeft) {
  if (daysLeft == null) return 0;
  if (daysLeft <= 0) return 100;
  return (daysLeft / 365 * 100).round().clamp(10, 100);
}

/// GET /vehicles/:id → vehicle + per-vehicle stats.
class VehicleDetail {
  VehicleDetail(this.vehicle, this.stats);
  final Vehicle vehicle;
  final Json stats;
  num get totalExpenses => numOr(stats, const ['totalExpenses']);
  int get expensesCount => numOr(stats, const ['expensesCount']).toInt();
  int get activeRemindersCount => numOr(stats, const ['activeRemindersCount']).toInt();
}
