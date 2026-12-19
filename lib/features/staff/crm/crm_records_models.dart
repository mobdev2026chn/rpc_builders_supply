import '../../../core/utils/json.dart';

// Light wrappers over the backend JSON for the CRM records screens
// (customers, customer RFQs, companies, contacts, agents). Every getter is
// defensive: ids may be `_id` or `id`, refs may be populated objects or raw
// ObjectIds, and numbers may arrive as strings.

List<String> _strings(dynamic v) {
  if (v is List) {
    return v
        .map((e) => e is Map ? str(asJson(e), const ['name', 'url']) : '$e')
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }
  if (v is String && v.trim().isNotEmpty) {
    return v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  return const [];
}

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// Last 10 digits of a phone number ('' when shorter).
String last10(String phone) {
  final d = _digits(phone);
  return d.length >= 10 ? d.substring(d.length - 10) : '';
}

// ═══════════════════════════════════════════════════════════════════════════
// Customers
// ═══════════════════════════════════════════════════════════════════════════

class CustomerRecord {
  CustomerRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get customerId => str(raw, const ['customerId']);
  String get name => str(raw, const ['name', 'customerName'], 'Customer');
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  String get company => str(raw, const ['company']);
  String get dob => str(raw, const ['dob']);
  String get district => str(raw, const ['district']);
  String get location => str(raw, const ['location']);
  String get address => str(raw, const ['address']);
  String get pincode => str(raw, const ['pincode']);
  String get state => str(raw, const ['state'], 'Tamil Nadu');
  String get locationUrl => str(raw, const ['locationUrl']);
  String get gst => str(raw, const ['gst']);
  bool get hasGst => gst.isNotEmpty && gst != '—';
  String get customerType => str(raw, const ['customerType']);
  String get source => str(raw, const ['source']);
  String get agentName => str(raw, const ['agentName', 'agent.agentName']);
  String get agentRef => idOf(raw['agent']);
  String get assignedTo {
    final v = raw['assignedTo'];
    if (v is Map) return str(asJson(v), const ['fullName', 'name', 'email']);
    return str(raw, const ['assignedTo']);
  }

  String get assignedToUser => idOf(raw['assignedToUser']);
  String get assignedBy => str(raw, const ['assignedBy']);
  DateTime? get assignedAt => dateOrNull(raw, const ['assignedAt']);
  String get assignedVendor => str(raw, const ['assignedVendor']);
  bool get isActive => raw['isActive'] != false;
  String get inactivatedReason => str(raw, const ['inactivatedReason']);
  String get leadId => str(raw, const ['leadId']);
  String get userId => idOf(raw['user']);

  num get totalAmount => numOr(raw, const ['totalAmount']);
  num get paidAmount => numOr(raw, const ['paidAmount']);
  num get balanceAmount {
    final b = numOrNull(raw, const ['balanceAmount']);
    if (b != null) return b;
    final d = totalAmount - paidAmount;
    return d > 0 ? d : 0;
  }

  num get excessCredit => numOr(raw, const ['excessCredit']);
  String get paymentStatus => str(raw, const ['paymentStatus']);

  num get creditLimit => numOr(raw, const ['creditLimit']);
  num get usedCredit => numOr(raw, const ['usedCredit']);
  num get availableCredit {
    final a = numOrNull(raw, const ['availableCredit']);
    if (a != null) return a;
    final d = creditLimit - usedCredit;
    return d > 0 ? d : 0;
  }

  num get creditDueDays => numOr(raw, const ['creditDueDays']);
  DateTime? get creditDueDate => dateOrNull(raw, const ['creditDueDate']);
  String get creditStatus => str(raw, const ['creditStatus']);

  String get customerDate => str(raw, const ['customerDate']);
  String get followUpDate => str(raw, const ['followUpDate']);
  String get productCategory => str(raw, const ['productCategory']);
  List<String> get productSubCategories {
    final list = _strings(raw['productSubCategories']);
    if (list.isNotEmpty) return list;
    return _strings(raw['productSubCategory']);
  }

  List<String> get products {
    final list = _strings(raw['products']);
    if (list.isNotEmpty) return list;
    return _strings(raw['product']);
  }

  String get quantity => str(raw, const ['quantity']);
  String get requirement => str(raw, const ['requirement']);
  String get remarks => str(raw, const ['remarks']);

  List<String> get imageUrls =>
      asJsonList(raw['images']).map((j) => str(j, const ['url'])).where((u) => u.isNotEmpty).toList();
  List<Json> get images => asJsonList(raw['images']);

  List<Json> get notes => asJsonList(raw['notes']);
  List<Json> get followups => asJsonList(raw['followups']);
  List<Json> get reminders => asJsonList(raw['reminders']);
  List<Json> get payments => asJsonList(raw['payments']);
  List<Json> get pendingCreditSettlements => asJsonList(raw['pendingCreditSettlements']);
  List<Json> get activityLogs => asJsonList(raw['activityLogs']);

  String get linkedCompanyId {
    final linked = raw['linkedCompany'];
    if (linked is Map) return idOf(linked);
    return idOf(raw['companyRef']);
  }

  String get linkedCompanyName => str(raw, const ['linkedCompany.name']);
  String get linkedCompanyCode => str(raw, const ['linkedCompany.companyId']);

  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);

  /// Same rule as Backend/src/utils/customerOrderMatch.js (never by name).
  bool ownsOrder(OrderRecord o) {
    final ids = {id, userId, customerId}..removeWhere((s) => s.isEmpty);
    if (o.userId.isNotEmpty && (o.userId == id || (userId.isNotEmpty && o.userId == userId))) return true;
    if (o.customerRef.isNotEmpty && ids.contains(o.customerRef)) return true;
    final phone = last10(mobile);
    if (phone.isNotEmpty && last10(o.phone) == phone) return true;
    final mail = email.toLowerCase();
    if (mail.isNotEmpty && o.email.toLowerCase() == mail) return true;
    return false;
  }

  /// RFQs raised for this customer (by customer code / id, then phone / email).
  bool ownsRfq(RfqRecord r) {
    if (r.customerId.isNotEmpty && (r.customerId == customerId || r.customerId == id)) return true;
    final phone = last10(mobile);
    if (phone.isNotEmpty && last10(r.phone) == phone) return true;
    final mail = email.toLowerCase();
    return mail.isNotEmpty && r.email.toLowerCase() == mail;
  }
}

/// Mirrors the web's TOTAL / PAID / BALANCE (order based when orders exist).
class CustomerTotals {
  const CustomerTotals(this.total, this.paid);
  final num total;
  final num paid;
  num get balance => total - paid > 0 ? total - paid : 0;
  String get status => total <= 0
      ? 'No Orders'
      : balance <= 0
      ? 'Paid'
      : paid > 0
      ? 'Partial'
      : 'Pending';

  static CustomerTotals of(CustomerRecord c, List<OrderRecord>? orders) {
    final live = (orders ?? const <OrderRecord>[]).where((o) => !o.isCancelled).toList();
    if (live.isNotEmpty) {
      num total = 0;
      num paid = 0;
      for (final o in live) {
        total += o.totalAmount;
        paid += o.paidAmount;
      }
      return CustomerTotals(total, paid);
    }
    num paid = c.paidAmount;
    final sum = c.payments.fold<num>(0, (s, p) => s + numOr(p, const ['amount']));
    if (sum > paid) paid = sum;
    return CustomerTotals(c.totalAmount, paid);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Orders (read-only summary used on customer / company pages)
// ═══════════════════════════════════════════════════════════════════════════

class OrderRecord {
  OrderRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get number => str(raw, const [
    'orderNumber',
    'soNumber',
    'orderId',
  ], id.length > 6 ? id.substring(id.length - 6) : id);
  String get customerName => str(raw, const ['customer', 'customerName']);
  String get phone => str(raw, const ['customerPhone', 'phone']);
  String get email => str(raw, const ['customerEmail']);
  String get userId => idOf(raw['userId']);
  String get customerRef => idOf(raw['customerId']);
  String get rfqNumber => str(raw, const ['rfqNumber']);
  num get totalAmount => numOr(raw, const ['totalAmount', 'sellingPrice']);
  num get paidAmount {
    var paid = numOr(raw, const ['paidAmount', 'advanceAmount', 'receivedAmount']);
    final sum = asJsonList(raw['payments']).fold<num>(0, (s, p) => s + numOr(p, const ['amount']));
    if (sum > paid) paid = sum;
    return paid;
  }

  num get balanceAmount {
    final b = totalAmount - paidAmount;
    return b > 0 ? b : 0;
  }

  String get status => str(raw, const ['status'], 'Pending');
  String get paymentStatus => str(raw, const ['paymentStatus'], 'pending');
  bool get awaitingApproval => raw['awaitingPaymentApproval'] == true;
  int get itemCount => asJsonList(raw['items']).length;
  List<Json> get items => asJsonList(raw['items']);
  String get productSummary {
    final names = items.map((i) => str(i, const ['name'])).where((s) => s.isNotEmpty).toList();
    if (names.isNotEmpty) return names.join(', ');
    return str(raw, const ['product']);
  }

  DateTime? get date => dateOrNull(raw, const ['orderDate', 'createdAt']);
  bool get isCancelled => const {'cancelled', 'canceled', 'rejected'}.contains(status.toLowerCase());
  bool get isPaid => paymentStatus.toLowerCase() == 'paid' || (totalAmount > 0 && balanceAmount <= 0);
  bool get isClosed =>
      isCancelled || (const {'delivered', 'delivery', 'completed'}.contains(status.toLowerCase()) && isPaid);
}

// ═══════════════════════════════════════════════════════════════════════════
// Customer RFQs
// ═══════════════════════════════════════════════════════════════════════════

class RfqItem {
  RfqItem(this.raw, this.index);
  final Json raw;
  final int index;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name', 'productName'], 'Item');
  String get productId => idOf(raw['productId']);
  num get quantity => numOr(raw, const ['quantity'], 1);
  String get unit => str(raw, const ['unit'], 'Units');
  num get price => numOr(raw, const ['price']);
  num get purchaseRate => numOr(raw, const ['negotiatedPrice']);
  num get gstPercent => numOr(raw, const ['gstPercent'], 0);
  num get gstAmount =>
      numOrNull(raw, const ['gstAmount']) ?? (quantity * price * gstPercent / 100).roundToDouble();
  num get itemTotal {
    final t = numOrNull(raw, const ['itemTotal']);
    if (t != null && t > 0) return t;
    return quantity * price + gstAmount;
  }

  String get category => str(raw, const ['category']);
  String get brand => str(raw, const ['brand']);
  String get image => str(raw, const ['image']);
  String get specs {
    final s = raw['specs'];
    if (s is String) return s;
    if (s is Map) return s.entries.map((e) => '${e.key}: ${e.value}').join(', ');
    return '';
  }

  /// The line's vendor (vendorName or the populated vendor's name).
  String get vendorName => str(raw, const ['vendorName', 'vendor.name', 'vendor.companyName']);
  String get vendorId =>
      str(raw, const ['vendorId']).isNotEmpty ? str(raw, const ['vendorId']) : idOf(raw['vendor']);
  String get vendorPhone => str(raw, const ['vendorPhone', 'vendor.phone']);
  String get vendorType => str(raw, const ['vendorType']);

  /// "Cart #n" — cartNumber, else cartIndex + 1 (null when not carted).
  int? get cartNumber {
    final n = numOrNull(raw, const ['cartNumber']);
    if (n != null) return n.toInt();
    final i = numOrNull(raw, const ['cartIndex']);
    return i == null ? null : i.toInt() + 1;
  }

  String get variantLabel => str(raw, const ['variantLabel']);
  String get specsSummary => str(raw, const ['specsSummary']);
  String get orderId => idOf(raw['orderId']);
  String get orderStatus => str(raw, const ['orderStatus']);
  bool get isOrdered => orderId.isNotEmpty || orderStatus.toLowerCase() == 'ordered';
  List<Json> get vendorQuotations {
    final q = asJsonList(raw['vendorQuotations']);
    return q.isNotEmpty ? q : asJsonList(raw['vendorNegotiations']);
  }
}

class RfqRecord {
  RfqRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get number => str(raw, const ['rfqNumber'], 'RFQ');
  String get customerName => str(raw, const ['customerName', 'name', 'companyName'], 'Customer');
  String get phone => str(raw, const ['phone']);
  String get email => str(raw, const ['email']);
  String get location => str(raw, const ['location']);
  String get permanentAddress => str(raw, const ['permanentAddress']);
  String get deliveryAddress => str(raw, const ['deliveryAddress']);
  String get deliveryPincode => str(raw, const ['deliveryPincode']);
  String get status => str(raw, const ['status'], 'Pending');
  String get statusKey {
    final s = status.toLowerCase();
    if (s == 'rejected') return 'declined';
    return s;
  }

  bool get isPending => statusKey == 'pending';
  bool get isDeclined => statusKey == 'declined';
  bool get isAccepted => statusKey == 'accepted';
  bool get isPartial => statusKey == 'partially converted';

  /// The backend's accept requires exactly "Pending" (capital P).
  bool get canAccept => status == 'Pending';

  String get quotationType => str(raw, const ['quotationType'], 'single');
  bool get isBulk => quotationType.toLowerCase() == 'bulk';
  String get paymentMode => str(raw, const ['paymentMode']);
  String get paymentStatus => str(raw, const ['paymentStatus']);
  String get paymentStage => str(raw, const ['paymentStage']);

  String get customerId => str(raw, const ['customerId']);
  String get leadId => str(raw, const ['leadId']);
  String get companyId => str(raw, const ['companyId']);
  String get companyRef => idOf(raw['companyRef']);
  String get companyName => str(raw, const ['companyName']);

  /// customer / lead / company, resolved like CustomerRFQ.jsx `computedSource`
  /// (the list rows carry the web value, which also matches customers by
  /// phone / email — see rfq_web_logic.dart).
  String get sourceType {
    final computed = str(raw, const ['computedSource']);
    if (computed.isNotEmpty) return computed;
    final s = str(raw, const ['sourceType']).toLowerCase();
    if (s == 'company' || companyId.isNotEmpty || companyRef.isNotEmpty) return 'company';
    if (s == 'customer' || customerId.isNotEmpty || str(raw, const ['customerDetails.customerId']).isNotEmpty) {
      return 'customer';
    }
    return 'lead';
  }

  String get source => str(raw, const ['source']);
  String get assignedTo => str(raw, const ['assignedTo']);
  String get notes => str(raw, const ['notes']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// The RFQ date the web filters on (`rfqDate || createdAt`).
  DateTime? get rfqDate => dateOrNull(raw, const ['rfqDate', 'createdAt']);

  // Vendor assignment (RFQ-level, single-vendor RFQs).
  String get assignedVendorName => str(raw, const ['assignedVendorName', 'vendorName']);
  String get vendorType => str(raw, const ['vendorType']);
  String get vendorPhone => str(raw, const ['vendorPhone']);
  String get vendorEmail => str(raw, const ['vendorEmail']);
  String get vendorAddress => str(raw, const ['vendorAddress']);
  String get vendorNotes => str(raw, const ['vendorNotes']);

  List<RfqItem> get items {
    final list = asJsonList(raw['items']);
    return [for (var i = 0; i < list.length; i++) RfqItem(list[i], i)];
  }

  List<String> get vendorNames => items.map((i) => i.vendorName).where((s) => s.isNotEmpty).toSet().toList();

  num get subtotal {
    final s = numOrNull(raw, const ['subtotal']);
    if (s != null && s > 0) return s;
    return items.fold<num>(0, (t, i) => t + i.quantity * i.price);
  }

  num get totalGst {
    final g = numOrNull(raw, const ['totalGst']);
    if (g != null && g > 0) return g;
    return items.fold<num>(0, (t, i) => t + i.gstAmount);
  }

  num get freight => numOr(raw, const ['negotiatedPrice']);
  num get totalAmount {
    final t = numOrNull(raw, const ['totalAmount', 'grandTotal']);
    if (t != null && t > 0) return t;
    return subtotal + totalGst;
  }

  String get orderId => idOf(raw['orderId']);
  List<String> get orderIds {
    final ids = (raw['orderIds'] is List ? raw['orderIds'] as List : const [])
        .map(idOf)
        .where((s) => s.isNotEmpty)
        .toList();
    if (ids.isEmpty && orderId.isNotEmpty) return [orderId];
    return ids;
  }

  Json get invoice => asJson(raw['invoice']);
  String get invoiceNumber => str(invoice, const ['invoiceNumber']);
  bool get hasInvoice => invoiceNumber.isNotEmpty;

  String get creditApprovalStatus => str(raw, const ['creditApprovalStatus'], 'none').toLowerCase();
  Json get creditRequest => asJson(raw['creditApprovalRequest']);
  Json get creditDecision => asJson(raw['creditApprovalDecision']);
  String get creditAlertStatus => str(raw, const ['creditAlertStatus']);

  Json get _party {
    final c = asJson(raw['customerDetails']);
    if (c.isNotEmpty) return c;
    return asJson(raw['companyDetails']);
  }

  bool get hasCreditInfo => _party.isNotEmpty || numOrNull(raw, const ['customerCreditLimit']) != null;
  num get creditLimit =>
      numOrNull(_party, const ['creditLimit']) ?? numOr(raw, const ['customerCreditLimit']);
  num get usedCredit => numOrNull(_party, const ['usedCredit']) ?? numOr(raw, const ['customerUsedCredit']);
  num get availableCredit {
    if (sourceType == 'lead' && creditApprovalStatus == 'approved') {
      return numOr(creditDecision, const ['creditGranted']);
    }
    final a =
        numOrNull(_party, const ['availableCredit']) ?? numOrNull(raw, const ['customerAvailableCredit']);
    if (a != null) return a;
    final d = creditLimit - usedCredit;
    return d > 0 ? d : 0;
  }

  num get creditDays =>
      numOrNull(_party, const ['creditDueDays']) ?? numOr(raw, const ['customerCreditDueDays']);
  bool get creditExpired => boolOr(_party, const ['creditExpired']);
  DateTime? get creditDueDate =>
      dateOrNull(_party, const ['creditDueDate']) ?? dateOrNull(raw, const ['customerCreditDueDate']);
}

// ═══════════════════════════════════════════════════════════════════════════
// Companies
// ═══════════════════════════════════════════════════════════════════════════

class CompanyRecord {
  CompanyRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get companyId => str(raw, const ['companyId']);
  String get name => str(raw, const ['name'], 'Company');
  String get legalName => str(raw, const ['legalName']);
  String get companyType => str(raw, const ['companyType'], 'Client / Buyer');
  String get industry => str(raw, const ['industry']);
  String get status => str(raw, const ['status'], 'Active');
  num get rating => numOr(raw, const ['rating'], 5);
  String get assignedTo => idOf(raw['assignedTo']);
  String get assignedToName => str(raw, const ['assignedToName', 'assignedToEmail']);
  String get assignedToEmail => str(raw, const ['assignedToEmail']);
  String get createdByName => str(raw, const ['createdByName']);
  String get contactPerson => str(raw, const ['contactPerson']);
  String get contactDesignation => str(raw, const ['contactDesignation']);
  String get contactPhone => str(raw, const ['contactPhone']);
  String get contactEmail => str(raw, const ['contactEmail']);
  String get gstin => str(raw, const ['gstin']);
  String get panNumber => str(raw, const ['panNumber']);
  String get cinNumber => str(raw, const ['cinNumber']);
  String get tanNumber => str(raw, const ['tanNumber']);
  String get msmeNumber => str(raw, const ['msmeNumber']);
  String get phone => str(raw, const ['phone']);
  String get altPhone => str(raw, const ['altPhone']);
  String get email => str(raw, const ['email']);
  String get accountsEmail => str(raw, const ['accountsEmail']);
  String get website => str(raw, const ['website']);
  String get address => str(raw, const ['address']);
  String get city => str(raw, const ['city']);
  String get state => str(raw, const ['state'], 'Tamil Nadu');
  String get pincode => str(raw, const ['pincode']);
  String get locationUrl => str(raw, const ['locationUrl']);
  String get country => str(raw, const ['country'], 'India');
  num get creditLimit => numOr(raw, const ['creditLimit']);
  String get paymentTerms => str(raw, const ['paymentTerms']);
  num get creditDueDays => numOr(raw, const ['creditDueDays'], 30);
  num get creditAlertThreshold => numOr(raw, const ['creditAlertThreshold'], 10000);
  String get creditStatus => str(raw, const ['creditStatus']);
  num get usedCredit => numOr(raw, const ['usedCredit']);
  num get availableCredit {
    final a = numOrNull(raw, const ['availableCredit']);
    if (a != null) return a;
    final d = creditLimit - usedCredit;
    return d > 0 ? d : 0;
  }

  num get totalOutstanding => numOr(raw, const ['totalOutstanding']);
  String get bankName => str(raw, const ['bankName']);
  String get accountNumber => str(raw, const ['accountNumber']);
  String get ifscCode => str(raw, const ['ifscCode']);
  String get branchName => str(raw, const ['branchName']);
  String get notes => str(raw, const ['notes']);
  num get totalSales => numOr(raw, const ['totalSales']);
  num get totalPurchases => numOr(raw, const ['totalPurchases']);
  num get salesBalance => numOr(raw, const ['salesBalance']);
  int get salesCount => numOr(raw, const ['salesCount']).toInt();
  int get purchasesCount => numOr(raw, const ['purchasesCount']).toInt();
  int get customersCount => numOr(raw, const ['customersCount']).toInt();
  int get plantsCount => numOr(raw, const ['plantsCount']).toInt();
  List<Json> get products => asJsonList(raw['products']);
  List<Json> get salesTransactions => asJsonList(raw['salesTransactions']);
  List<Json> get activityLogs => asJsonList(raw['activityLogs']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

// ═══════════════════════════════════════════════════════════════════════════
// Contacts directory rows
// ═══════════════════════════════════════════════════════════════════════════

class ContactRow {
  ContactRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get source => str(raw, const ['source']);
  String get name => str(raw, const ['name'], 'Unnamed');
  String get phone => str(raw, const ['phone']);
  String get email => str(raw, const ['email']);
  String get company => str(raw, const ['company', 'companyName']);
  String get companyPhone => str(raw, const ['companyPhone']);
  String get designation => str(raw, const ['designation']);
  String get category => str(raw, const ['category']);
  String get district => str(raw, const ['district']);
  String get location => str(raw, const ['location']);
  String get address => str(raw, const ['address']);
  String get notes => str(raw, const ['notes']);
  String get status => str(raw, const ['status']);
  String get role => str(raw, const ['role']);
  String get referenceId => str(raw, const ['referenceId']);
  String get assignedTo => str(raw, const ['assignedTo']);
  String get createdByName => str(raw, const ['createdByName']);
  String get profileImage => str(raw, const ['profileImage']);
  String get companyRef => idOf(raw['companyRef']);
  bool get isPrimary => raw['isPrimary'] == true;
  bool get isActive => raw['isActive'] != false && status.toLowerCase() != 'inactive';
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

class PagedRows<T> {
  const PagedRows(this.items, {required this.total, required this.page, required this.totalPages});
  final List<T> items;
  final int total;
  final int page;
  final int totalPages;
}

// ═══════════════════════════════════════════════════════════════════════════
// Agents
// ═══════════════════════════════════════════════════════════════════════════

class AgentRecord {
  AgentRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get agentId => str(raw, const ['agentId']);
  String get name => str(raw, const ['agentName'], 'Agent');
  String get agentType => str(raw, const ['agentType'], 'Broker');
  String get email => str(raw, const ['agentEmail']);
  String get phone => str(raw, const ['agentNumber']);
  String get company => str(raw, const ['agentCompany']);
  String get district => str(raw, const ['agentDistrict']);
  String get address => str(raw, const ['address']);
  String get pincode => str(raw, const ['pincode']);
  num get commission => numOr(raw, const ['commission']);
  String get status => str(raw, const ['status'], 'active').toLowerCase();
  bool get isActive => status == 'active';
  bool get hasLogin => idOf(raw['userId']).isNotEmpty || raw['hasLoginAccess'] == true;
  String get loginEmail => str(raw, const ['loginEmail', 'userId.email']);
  String get notes => str(raw, const ['notes']);
  String get createdByName => str(raw, const ['createdByName']);
  int get leadCount => numOr(raw, const ['leadCount']).toInt();
  int get customerCount => numOr(raw, const ['customerCount']).toInt();
  List<String> get assignedUsers => asJsonList(
    raw['assignedUsers'],
  ).map((u) => str(u, const ['fullName', 'email'])).where((s) => s.isNotEmpty).toList();
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

// ═══════════════════════════════════════════════════════════════════════════
// Pickers
// ═══════════════════════════════════════════════════════════════════════════

class StaffOption {
  StaffOption(this.raw);
  final Json raw;
  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['fullName', 'name', 'email'], 'Staff');
  String get email => str(raw, const ['email']);
  String get designation => str(raw, const ['designation', 'roleName']);
}

class ProductOption {
  ProductOption(this.raw);
  final Json raw;
  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['productName', 'name', 'title'], 'Product');
  num get price => numOr(raw, const ['originalRate', 'price', 'sellingPrice']);
  String get unit => str(raw, const ['unit', 'pricingUnit'], 'Units');
  String get category => str(raw, const ['productCategory', 'category']);
  String get brand => str(raw, const ['brand']);
  String get image {
    final i = str(raw, const ['image']);
    if (i.isNotEmpty) return i;
    final images = raw['images'];
    if (images is List && images.isNotEmpty) {
      return images.first is String ? images.first as String : str(asJson(images.first), const ['url']);
    }
    return '';
  }

  String get specs {
    final s = str(raw, const ['specsSummary']);
    if (s.isNotEmpty) return s;
    final v = raw['specs'] ?? raw['specifications'];
    if (v is String) return v;
    if (v is Map) {
      return v.entries
          .where((e) => '${e.value}'.trim().isNotEmpty)
          .map((e) => '${e.key}: ${e.value}')
          .join(', ');
    }
    return '';
  }
}

class VendorOption {
  VendorOption(this.raw);
  final Json raw;
  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['vendorName', 'companyName', 'name'], 'Vendor');
  String get companyName => str(raw, const ['companyName']);
  String get code => str(raw, const ['vendorCode']);
  String get phone => str(raw, const ['phone', 'mobile']);
  String get email => str(raw, const ['email']);
  String get vendorType => str(raw, const ['vendorType']);
  String get district => str(raw, const ['district', 'city', 'location']);
  String get pincode => str(raw, const ['pincode']);
  String get address => str(raw, const ['address', 'location']);
  String get status => str(raw, const ['status']).toLowerCase();
  bool get isSelectable =>
      !const {'inactive', 'blocked', 'declined', 'pending', 'pending_approval', 'rejected'}.contains(status);
}

class DocumentRecord {
  DocumentRecord(this.raw);
  final Json raw;
  String get id => str(raw, const ['_id', 'id']);
  String get title => str(raw, const ['title', 'fileName'], 'Document');
  String get subType => str(raw, const ['subType']);
  String get documentNumber => str(raw, const ['documentNumber']);
  String get fileUrl => str(raw, const ['fileUrl']);
  String get fileName => str(raw, const ['fileName']);
  String get fileType => str(raw, const ['fileType']);
  String get status => str(raw, const ['status']);
  String get notes => str(raw, const ['notes']);
  DateTime? get expiryDate => dateOrNull(raw, const ['expiryDate']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}
