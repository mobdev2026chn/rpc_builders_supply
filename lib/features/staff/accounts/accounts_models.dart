import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/json.dart';
import '../widgets/date_preset_filter.dart';

// Accounts (live web: n8 dashboard, r2e manage page with N0e Purchase, L0e
// Sales, q0e Expense, e2e Payments and t2e Payment Approvals).
//
// The web derives the sales, purchase and receivable/payable ledgers from
// GET /orders and keeps manual purchase / expense / ledger entries in page
// state only (there is no accounts API): they are lost when the page is left,
// and the Expense tab always starts with six sample rows. Payment approvals
// are real: GET /orders/payment-approvals + approve / reject endpoints.

/// Permission submodule keys of `account-management`.
class AccountsKeys {
  AccountsKeys._();
  static const dashboard = 'accounts-dashboard';
  static const manage = 'accounts-manage';
  static const purchase = 'accounts-purchase';
  static const sales = 'accounts-sales';
  static const expenses = 'accounts-expenses';
  static const payments = 'accounts-payments';
  static const company = 'accounts-company';
  static const companyList = 'accounts-company-list';
}

/// `?tab=` values of /staff/accounts/manage (same as the web).
const accountsTabs = ['purchase', 'sales', 'expense', 'payments', 'approvals'];

/// N6e / r2e: `expenses` → `expense`, anything unknown → `purchase`.
String normalizeAccountsTab(String? raw) {
  final t = raw == 'expenses' ? 'expense' : (raw ?? '');
  return accountsTabs.contains(t) ? t : 'purchase';
}

// ─── Formatting ────────────────────────────────────────────────────────────────

final _enIn = NumberFormat.decimalPattern('en_IN');

/// `₹${Number(v||0).toLocaleString('en-IN')}` (the web's m1 / b8 / y).
String rupees(num? v) => '₹${_enIn.format(v ?? 0)}';

/// JS `String(number)`: no trailing `.0` on whole numbers (export cells).
String jsNum(num v) => v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();

/// The web's h1(): `DD MMM YYYY` (en-IN), `—` when missing.
String webDate(DateTime? d) => d == null ? '—' : DateFormat('dd MMM yyyy').format(d.toLocal());

// ─── Option lists (a8, l8, g8, $0e, H0e, G0e) ──────────────────────────────────

const purchaseStatuses = ['Paid', 'Partially Paid', 'Pending'];
const salesStatuses = ['Collected', 'Pending Collection', 'Void'];
const ledgerStatuses = ['Open', 'Due Soon', 'Overdue', 'Paid'];
const ledgerTypes = ['Receivable', 'Payable'];
const expenseCategories = [
  'Transport',
  'Salary',
  'Office Expenses',
  'Vehicle Expenses',
  'Marketing',
  'Other Expenses',
];
const expensePaymentModes = ['Bank Transfer', 'Petty Cash', 'UPI', 'Cheque', 'Credit Card'];

const _green = Color(0xFF16A34A);
const _amber = Color(0xFFCA8A04);
const _red = Color(0xFFDC2626);
const _slate = Color(0xFF64748B);
const _blue = Color(0xFF2563EB);
const _orange = Color(0xFFEA580C);
const _purple = Color(0xFF7C3AED);

/// M0e: Paid success · Partially Paid warning · Pending danger.
Color purchaseStatusColor(String s) => switch (s) {
  'Paid' => _green,
  'Partially Paid' => _amber,
  'Pending' => _red,
  _ => _slate,
};

/// I0e: Collected success · Pending Collection warning · Void danger.
Color salesStatusColor(String s) => switch (s) {
  'Collected' => _green,
  'Pending Collection' || 'Pending' => _amber,
  'Void' => _red,
  _ => _slate,
};

/// Q0e: Paid success · Due Soon warning · Overdue danger · Open neutral.
Color ledgerStatusColor(String s) => switch (s) {
  'Paid' => _green,
  'Due Soon' => _amber,
  'Overdue' => _red,
  _ => _slate,
};

/// Z0e: Receivable green · Payable orange.
Color ledgerTypeColor(String t) => t == 'Receivable' ? _green : _orange;

IconData expenseCategoryIcon(String c) => switch (c) {
  'Transport' => Icons.local_shipping_outlined,
  'Salary' => Icons.groups_2_outlined,
  'Office Expenses' => Icons.storefront_outlined,
  'Vehicle Expenses' => Icons.build_outlined,
  'Marketing' => Icons.campaign_outlined,
  _ => Icons.apps_rounded,
};

/// U0e tag colours (Office / Other use the default grey tag).
Color expenseCategoryColor(String c) => switch (c) {
  'Transport' => _orange,
  'Salary' => _green,
  'Vehicle Expenses' => _amber,
  'Marketing' => _blue,
  _ => _slate,
};

/// v8(): Open / Due Soon (≤ 3 days) / Overdue from a due date.
String autoLedgerStatus(DateTime? due, {DateTime? now}) {
  if (due == null) return 'Open';
  final days = (due.difference(now ?? DateTime.now()).inMilliseconds / 86400000).floor();
  if (days < 0) return 'Overdue';
  if (days <= 3) return 'Due Soon';
  return 'Open';
}

/// JS `Number(a || b || 0)`: the first non-zero numeric value.
num _firstNonZero(Json raw, List<String> paths) {
  for (final p in paths) {
    final v = numOrNull(raw, [p]);
    if (v != null && v != 0) return v;
  }
  return 0;
}

String _shortId(String id) {
  final s = id.length > 6 ? id.substring(id.length - 6) : id;
  return s.toUpperCase();
}

// ─── Orders (source of the derived ledgers) ─────────────────────────────────────

class AccountOrder {
  AccountOrder(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get orderNumber => str(raw, const ['orderNumber', 'soNumber'], '—');
  String get invoiceNumber {
    final v = str(raw, const ['invoiceNumber', 'orderNumber', 'soNumber']);
    return v.isNotEmpty ? v : 'INV-${_shortId(id)}';
  }

  String get customer => str(raw, const ['customer', 'customerName'], '—');
  num get amount => _firstNonZero(raw, const ['totalAmount', 'sellingPrice']);
  num get paid => numOr(raw, const ['paidAmount']);

  /// `balanceAmount ?? max(0, amount − paid)`.
  num get balance {
    final b = numOrNull(raw, const ['balanceAmount']);
    if (b != null) return b;
    final d = amount - paid;
    return d < 0 ? 0 : d;
  }

  /// `status || 'Pending'`.
  String get status => str(raw, const ['status'], 'Pending');

  /// Sales / Payments tabs: `String(status).toLowerCase() !== 'cancelled'`.
  bool get isCancelled => str(raw, const ['status']).toLowerCase() == 'cancelled';

  /// "Collected" once the balance is cleared (L0e).
  String get collectionStatus => balance == 0 ? 'Collected' : 'Pending Collection';

  num get purchaseCost => _firstNonZero(raw, const ['purchaseCost', 'cost']);
  num get paidToSupplier => numOr(raw, const ['paidToSupplier']);
  num get expenses => _firstNonZero(raw, const ['transportCost', 'otherExpenses']);

  /// `createdAt || orderDate` (dashboard and date filter).
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'orderDate']);

  /// `createdAt` alone (the Payments tab).
  DateTime? get createdAtOnly => dateOrNull(raw, const ['createdAt']);

  /// `expectedDelivery || dueDate`.
  DateTime? get dueDate => dateOrNull(raw, const ['expectedDelivery', 'dueDate']);
  String get vendorName => str(raw, const ['vendorName', 'supplier']);
  String get vendorId => str(raw, const ['vendorId']);
  String get poNumber {
    final v = str(raw, const ['purchaseOrderNumber', 'poNumber']);
    return v.isNotEmpty ? v : 'PO-${_shortId(id)}';
  }

  String get purchaseInvoice {
    final v = str(raw, const ['purchaseInvoiceNumber', 'purchaseInvoice']);
    return v.isNotEmpty ? v : 'PINV-${_shortId(id)}';
  }
}

// ─── Dashboard (n8) ──────────────────────────────────────────────────────────────

/// The n8 useMemo chain over GET /orders for the selected date preset.
class AccountsDashboardStats {
  AccountsDashboardStats._({
    required this.inRange,
    required this.sales,
    required this.totalSales,
    required this.totalPurchase,
    required this.totalExpenses,
    required this.receivables,
    required this.payables,
    required this.expenseByCategory,
    required this.monthlySales,
    required this.monthlyExpenses,
  });

  factory AccountsDashboardStats.from(List<AccountOrder> orders, DatePresetValue range) {
    // s: orders whose createdAt || orderDate is inside the preset.
    final s = orders.where((o) => range.contains(o.createdAt)).toList();
    // c: `status !== 'Cancelled'` (exact match on the dashboard).
    final c = s.where((o) => o.status != 'Cancelled').toList();
    final l = s.where((o) => o.purchaseCost > 0).toList();
    final u = s.where((o) => o.expenses > 0).toList();
    final f = c.fold<num>(0, (t, o) => t + o.amount);
    final p = l.fold<num>(0, (t, o) => t + o.purchaseCost);
    final h = u.fold<num>(0, (t, o) => t + o.expenses);
    final receivables = c.where((o) => o.balance > 0).fold<num>(0, (t, o) => t + o.balance);
    final byCategory = <String, num>{};
    for (final o in u) {
      byCategory.update('Transport & Logistics', (v) => v + o.expenses, ifAbsent: () => o.expenses);
    }
    final sales = List<double>.filled(12, 0), costs = List<double>.filled(12, 0);
    for (final o in s) {
      final d = o.createdAt?.toLocal();
      if (d == null) continue;
      if (o.status != 'Cancelled') sales[d.month - 1] += o.amount.toDouble();
      costs[d.month - 1] += (o.purchaseCost + o.expenses).toDouble();
    }
    return AccountsDashboardStats._(
      inRange: s,
      sales: c,
      totalSales: f,
      totalPurchase: p,
      totalExpenses: h,
      receivables: receivables,
      payables: p,
      expenseByCategory: byCategory,
      monthlySales: sales,
      monthlyExpenses: costs,
    );
  }

  final List<AccountOrder> inRange;

  /// Non-cancelled orders in range (the sales invoices).
  final List<AccountOrder> sales;
  final num totalSales;
  final num totalPurchase;
  final num totalExpenses;
  final num receivables;
  final num payables;
  final Map<String, num> expenseByCategory;

  /// Jan…Dec buckets by month name (any year), like the web.
  final List<double> monthlySales;
  final List<double> monthlyExpenses;

  num get netCash => totalSales - totalPurchase - totalExpenses;

  /// x: names over 15 chars cut to 12 + "...", values rounded.
  List<(String, num)> get expenseBars => [
    for (final e in expenseByCategory.entries)
      (e.key.length > 15 ? '${e.key.substring(0, 12)}...' : e.key, e.value.round()),
  ];

  /// "Accounts Sales Invoices": the first five non-cancelled orders.
  List<AccountOrder> get latestInvoices => sales.take(5).toList();
}

// ─── Ledger rows (derived from orders, or manual page-state entries) ────────────

class PurchaseEntry {
  const PurchaseEntry({
    required this.id,
    required this.poNumber,
    required this.vendor,
    required this.purchaseInvoice,
    required this.amount,
    this.paid = 0,
    required this.paymentStatus,
    this.orderId,
  });

  /// `po-<orderId>` for derived rows, `manual-po-…` for manual ones.
  final String id;
  final String poNumber;
  final String vendor;
  final String purchaseInvoice;
  final num amount;
  final num paid;
  final String paymentStatus;
  final String? orderId;

  bool get isDerived => id.startsWith('po-');

  PurchaseEntry copyWith({String? paymentStatus}) => PurchaseEntry(
    id: id,
    poNumber: poNumber,
    vendor: vendor,
    purchaseInvoice: purchaseInvoice,
    amount: amount,
    paid: paid,
    paymentStatus: paymentStatus ?? this.paymentStatus,
    orderId: orderId,
  );

  static PurchaseEntry fromOrder(AccountOrder o, Map<String, String> vendorNames) {
    final amount = o.purchaseCost, paid = o.paidToSupplier;
    final status = paid >= amount && amount > 0 ? 'Paid' : (paid > 0 ? 'Partially Paid' : 'Pending');
    final vendor = o.vendorName.isNotEmpty ? o.vendorName : (vendorNames[o.vendorId] ?? '—');
    return PurchaseEntry(
      id: 'po-${o.id}',
      poNumber: o.poNumber,
      vendor: vendor,
      purchaseInvoice: o.purchaseInvoice,
      amount: amount,
      paid: paid,
      paymentStatus: status,
      orderId: o.id,
    );
  }

  /// E: orders with `purchaseCost || cost` > 0.
  static List<PurchaseEntry> fromOrders(List<AccountOrder> orders, Map<String, String> vendorNames) => [
    for (final o in orders)
      if (o.purchaseCost > 0) fromOrder(o, vendorNames),
  ];
}

/// O in N0e.
class PurchaseTotals {
  PurchaseTotals(List<PurchaseEntry> rows)
    : total = rows.fold<num>(0, (s, r) => s + r.amount),
      paid = rows.where((r) => r.paymentStatus == 'Paid').fold<num>(0, (s, r) => s + r.amount),
      pending = rows
          .where((r) => r.paymentStatus == 'Pending' || r.paymentStatus == 'Partially Paid')
          .fold<num>(0, (s, r) => s + r.amount),
      count = rows.length;
  final num total, paid, pending;
  final int count;
}

/// w in L0e (over non-cancelled orders).
class SalesTotals {
  SalesTotals(List<AccountOrder> rows)
    : invoiced = rows.fold<num>(0, (s, o) => s + o.amount),
      collected = rows.fold<num>(0, (s, o) => s + o.paid),
      outstanding = rows.fold<num>(0, (s, o) => s + o.balance),
      count = rows.length;
  final num invoiced, collected, outstanding;
  final int count;
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.party,
    required this.type,
    required this.amount,
    required this.dueDate,
    required this.status,
    this.orderId,
  });

  /// `ar-…` / `ap-…` for derived rows, `manual-…` for manual ones.
  final String id;
  final String party;
  final String type;
  final num amount;
  final DateTime? dueDate;
  final String status;
  final String? orderId;

  bool get isDerived => id.startsWith('ar-') || id.startsWith('ap-');

  LedgerEntry copyWith({String? status}) => LedgerEntry(
    id: id,
    party: party,
    type: type,
    amount: amount,
    dueDate: dueDate,
    status: status ?? this.status,
    orderId: orderId,
  );

  /// w in e2e: receivables (open balances of non-cancelled orders) then
  /// payables (purchase cost of every order, cancelled included).
  static List<LedgerEntry> fromOrders(List<AccountOrder> orders) => [
    for (final o in orders)
      if (!o.isCancelled && o.balance > 0)
        LedgerEntry(
          id: 'ar-${o.id}',
          party: o.customer,
          type: 'Receivable',
          amount: o.balance,
          dueDate: o.dueDate ?? o.createdAtOnly,
          status: autoLedgerStatus(o.dueDate),
          orderId: o.id,
        ),
    for (final o in orders)
      if (o.purchaseCost > 0)
        LedgerEntry(
          id: 'ap-${o.id}',
          party: 'Vendor for ${str(o.raw, const ['orderNumber', 'soNumber'], 'Order')}',
          type: 'Payable',
          amount: o.purchaseCost,
          dueDate: o.createdAtOnly,
          status: autoLedgerStatus(o.createdAtOnly),
          orderId: o.id,
        ),
  ];
}

/// E in e2e.
class LedgerTotals {
  LedgerTotals(List<LedgerEntry> rows)
    : receivable = rows.where((r) => r.type == 'Receivable').fold<num>(0, (s, r) => s + r.amount),
      payable = rows.where((r) => r.type == 'Payable').fold<num>(0, (s, r) => s + r.amount),
      overdue = rows.where((r) => r.status == 'Overdue').length,
      count = rows.length;
  final num receivable, payable;
  final int overdue, count;
  num get net => receivable - payable;
}

class ExpenseEntry {
  const ExpenseEntry({
    required this.id,
    required this.category,
    required this.description,
    required this.amount,
    required this.paidBy,
    required this.date,
  });

  final String id;
  final String category;
  final String description;
  final num amount;
  final String paidBy;
  final DateTime? date;
}

/// x in q0e.
class ExpenseTotals {
  ExpenseTotals(List<ExpenseEntry> rows)
    : total = rows.fold<num>(0, (s, r) => s + r.amount),
      salary = rows.where((r) => r.category == 'Salary').fold<num>(0, (s, r) => s + r.amount),
      transport = rows
          .where((r) => r.category == 'Transport' || r.category == 'Vehicle Expenses')
          .fold<num>(0, (s, r) => s + r.amount),
      count = rows.length;
  final num total, salary, transport;
  final int count;
  num get others => total - salary - transport;
}

/// K0e: the rows the live Expense tab starts with on every visit.
final webExpenseSeed = <ExpenseEntry>[
  ExpenseEntry(
    id: 'exp-1',
    category: 'Transport',
    description: 'Diesel & toll for 6 transit mixers — Erode to Salem delivery',
    amount: 38500,
    paidBy: 'Bank Transfer',
    date: DateTime(2026, 3, 14),
  ),
  ExpenseEntry(
    id: 'exp-2',
    category: 'Salary',
    description: 'Monthly payroll disbursement for Operations team (Aug 2026)',
    amount: 245000,
    paidBy: 'Bank Transfer',
    date: DateTime(2026, 3, 1),
  ),
  ExpenseEntry(
    id: 'exp-3',
    category: 'Office Expenses',
    description: 'Stationery, printing & consumables — Head office',
    amount: 4200,
    paidBy: 'Petty Cash',
    date: DateTime(2026, 3, 10),
  ),
  ExpenseEntry(
    id: 'exp-4',
    category: 'Vehicle Expenses',
    description: 'Truck TN 33 AX 4521 — tyre replacement & servicing',
    amount: 18700,
    paidBy: 'UPI',
    date: DateTime(2026, 3, 8),
  ),
  ExpenseEntry(
    id: 'exp-5',
    category: 'Marketing',
    description: 'Facebook ad campaign + IndiaMART listing renewal',
    amount: 25000,
    paidBy: 'Credit Card',
    date: DateTime(2026, 3, 5),
  ),
  ExpenseEntry(
    id: 'exp-6',
    category: 'Other Expenses',
    description: 'Municipal permit fees for new Perundurai stockyard',
    amount: 8500,
    paidBy: 'Cheque',
    date: DateTime(2026, 3, 12),
  ),
];

/// Manual entries the web keeps in component state (no backend). One ledger
/// lives as long as the Accounts Management screen, like the web page state.
class AccountsLocalLedger extends ChangeNotifier {
  /// [seedExpenses] = the Expense tab's starting rows (K0e on the web).
  AccountsLocalLedger({List<ExpenseEntry>? seedExpenses}) : expenses = [...seedExpenses ?? webExpenseSeed];

  final List<PurchaseEntry> purchases = [];
  final List<ExpenseEntry> expenses;
  final List<LedgerEntry> ledger = [];

  static String newId(String prefix) => '$prefix-${DateTime.now().millisecondsSinceEpoch}';

  void savePurchase(PurchaseEntry e) => _upsert(purchases, e, (x) => x.id == e.id);
  void removePurchase(String id) => _remove(purchases, (x) => x.id == id);
  void saveExpense(ExpenseEntry e) => _upsert(expenses, e, (x) => x.id == e.id);
  void removeExpense(String id) => _remove(expenses, (x) => x.id == id);
  void saveLedger(LedgerEntry e) => _upsert(ledger, e, (x) => x.id == e.id);
  void removeLedger(String id) => _remove(ledger, (x) => x.id == id);

  /// Status changes only touch manual rows (derived rows are rebuilt from orders).
  void setPurchaseStatus(String id, String status) {
    final i = purchases.indexWhere((x) => x.id == id);
    if (i < 0) return;
    purchases[i] = purchases[i].copyWith(paymentStatus: status);
    notifyListeners();
  }

  void setLedgerStatus(String id, String status) {
    final i = ledger.indexWhere((x) => x.id == id);
    if (i < 0) return;
    ledger[i] = ledger[i].copyWith(status: status);
    notifyListeners();
  }

  void _upsert<T>(List<T> list, T item, bool Function(T) same) {
    final i = list.indexWhere(same);
    if (i >= 0) {
      list[i] = item;
    } else {
      list.insert(0, item);
    }
    notifyListeners();
  }

  void _remove<T>(List<T> list, bool Function(T) test) {
    list.removeWhere(test);
    notifyListeners();
  }
}

// ─── Payment approvals (GET /orders/payment-approvals) ──────────────────────────

class PaymentApproval {
  PaymentApproval(this.raw);
  final Json raw;

  String get requestId => str(raw, const ['requestId', '_id']);
  String get orderId => str(raw, const ['orderId']);
  String get orderNumber => str(raw, const ['orderNumber']);
  String get customer => str(raw, const ['customer']);
  String get customerPhone => str(raw, const ['customerPhone']);
  String get customerDbId => str(raw, const ['customerDbId']);
  bool get isSettlement => str(raw, const ['kind']) == 'credit-settlement';

  /// add | edit | delete
  String get action => str(raw, const ['action'], 'add');
  num get amount => numOr(raw, const ['amount']);
  num get previousAmount => numOr(raw, const ['previousAmount']);
  String get paymentMode => str(raw, const ['paymentMode']);
  String get paymentMethod => str(raw, const ['paymentMethod']);
  String get type => str(raw, const ['type'], 'Order Payment');
  String get referenceId => str(raw, const ['referenceId']);
  String get comments => str(raw, const ['comments']);
  String get requestedBy => str(raw, const ['requestedByName', 'collectedBy'], 'Staff');
  DateTime? get requestedAt => dateOrNull(raw, const ['requestedAt']);

  /// pending | failed | approved | rejected
  String get status => str(raw, const ['status'], 'pending');
  bool get creditInsufficient => boolOr(raw, const ['creditInsufficient']);
  num get availableCreditAtRequest => numOr(raw, const ['availableCreditAtRequest']);
  bool get releasesHeldOrders => boolOr(raw, const ['releasesHeldOrders']);
  String get billImage => str(raw, const ['billImage']);
  bool get proofIsPdf =>
      RegExp(r'\.pdf(\?|$)', caseSensitive: false).hasMatch(billImage) ||
      billImage.startsWith('data:application/pdf');
  String get reviewedBy => str(raw, const ['reviewedByName'], 'Accounts');
  DateTime? get reviewedAt => dateOrNull(raw, const ['reviewedAt']);
  String get rejectionReason => str(raw, const ['rejectionReason']);
  num get orderTotal => numOr(raw, const ['orderTotal']);
  num get orderPaid => numOr(raw, const ['orderPaid']);
  num get orderBalance => numOr(raw, const ['orderBalance']);
  num get creditLimit => numOr(raw, const ['creditLimit']);
  num get outstandingCredit => numOr(raw, const ['outstandingCredit']);

  /// Failed (credit-insufficient) requests cannot be approved until credit is re-updated.
  bool get isFailed => status == 'failed' || (status == 'pending' && creditInsufficient);
  bool get isWaiting => status == 'pending' && !creditInsufficient;

  /// The "FAILED • Not enough credit" tag: `status === 'failed' || creditInsufficient`.
  bool get showsCreditFailure => status == 'failed' || creditInsufficient;

  /// "Credit" / "Cash" / "Online Payment – UPI" (S8 on the web).
  String get methodLabel {
    final mode = paymentMode.toLowerCase().trim();
    final method = paymentMethod.isNotEmpty
        ? paymentMethod
        : (mode.contains('credit')
              ? 'credit'
              : (mode == 'cash' ? 'cash' : (mode.isNotEmpty ? 'online' : '')));
    const modeLabel = {'card': 'Card', 'upi': 'UPI', 'bank transfer': 'Bank Transfer', 'cheque': 'Cheque'};
    return switch (method) {
      'credit' => 'Credit',
      'cash' => 'Cash',
      'online' => modeLabel[mode] != null ? 'Online Payment – ${modeLabel[mode]}' : 'Online Payment',
      _ => '—',
    };
  }

  /// C8: New payment (blue) · Edit payment (purple) · Remove payment (red).
  (String, Color) get actionTag => switch (action) {
    'edit' => ('Edit payment', _purple),
    'delete' => ('Remove payment', _red),
    _ => ('New payment', _blue),
  };

  /// w8, with pending + creditInsufficient shown as Failed.
  (String, Color) get statusTag {
    if (isFailed) return ('Failed', _red);
    return switch (status) {
      'pending' => ('Waiting', _orange),
      'approved' => ('Approved', _green),
      'rejected' => ('Rejected', _red),
      _ => (status, _slate),
    };
  }

  /// w8 label for the export (no creditInsufficient override).
  String get statusExportLabel => switch (status) {
    'pending' => 'Waiting',
    'failed' => 'Failed',
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    _ => status,
  };

  /// Searched keys: orderNumber, customer, customerPhone, requestedByName,
  /// collectedBy, paymentMode, referenceId.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return _approvalSearchKeys.any((k) => '${raw[k] ?? ''}'.toLowerCase().contains(q));
  }
}

const _approvalSearchKeys = [
  'orderNumber',
  'customer',
  'customerPhone',
  'requestedByName',
  'collectedBy',
  'paymentMode',
  'referenceId',
];

/// The pending-view tags: `N waiting • ₹X` and `N failed (needs credit)`.
class ApprovalSummary {
  ApprovalSummary(List<PaymentApproval> rows)
    : waiting = rows.where((r) => r.status == 'pending' && !r.creditInsufficient).length,
      waitingAmount = rows
          .where((r) => r.status == 'pending' && r.action == 'add')
          .fold<num>(0, (s, r) => s + r.amount),
      failed = rows.where((r) => r.showsCreditFailure).length;
  final int waiting;
  final num waitingAmount;
  final int failed;
}

// ─── Company (web AccountCompanies.jsx) ───────────────────────────────────────

/// One account company from GET /account-companies: the web keeps the row as
/// sent and only coerces the three amounts with `Number(x || 0)`.
class AccountCompany {
  AccountCompany(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['companyCode']);
  String get name => str(raw, const ['companyName']);
  String get email => str(raw, const ['companyEmail']);
  String get phone => str(raw, const ['phoneNumber']);
  String get gst => str(raw, const ['gstNumber']);
  String get contact => str(raw, const ['contactPerson']);
  String get address => str(raw, const ['address']);
  String get city => str(raw, const ['city']);
  String get description => str(raw, const ['description']);

  /// Raw status: the filter compares it as is; tags and exports show
  /// `status || 'Active'`.
  String get status => str(raw, const ['status']);
  String get statusLabel => status.isEmpty ? 'Active' : status;

  num get totalAmount => numOr(raw, const ['totalAmount']);
  num get receivableAmount => numOr(raw, const ['receivableAmount']);
  num get totalOutstanding => numOr(raw, const ['totalOutstanding']);

  /// The list search: name, code, email, phone, GST, contact person, city.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [name, code, email, phone, gst, contact, city].any((v) => v.toLowerCase().contains(q));
  }

  /// Next free `ACMP-###`: count + 1, skipping codes already in use.
  static String nextCode(List<AccountCompany> all) {
    final used = {for (final c in all) c.code.trim().toUpperCase()}..remove('');
    var n = all.length + 1;
    String code() => 'ACMP-${n.toString().padLeft(3, '0')}';
    while (used.contains(code())) {
      n++;
    }
    return code();
  }
}

/// One row of GET /account-companies/:id/orders.
class CompanyOrder {
  CompanyOrder(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get orderNumber => str(raw, const ['orderNumber']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  String get customerName => str(raw, const ['customerName']);
  String get customerPhone => str(raw, const ['customerPhone']);
  String get status => str(raw, const ['status']);
  String get paymentStatus => str(raw, const ['paymentStatus']);
  num get totalAmount => numOr(raw, const ['totalAmount']);
  num get paidAmount => numOr(raw, const ['paidAmount']);
  num get balanceAmount => numOr(raw, const ['balanceAmount']);

  /// The dialog search: order #, customer name / phone, status, payment status.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [orderNumber, customerName, customerPhone, status, paymentStatus].any((v) => v.toLowerCase().contains(q));
  }
}
