import 'package:flutter/material.dart';

import '../../core/utils/json.dart';

/// Thin read-only wrappers over the panel API's JSON documents.

// ─── Leads ────────────────────────────────────────────────────────────────────

class LeadStages {
  LeadStages._();
  static const all = ['New Lead', 'Contacted', 'Qualified', 'Proposal', 'Negotiation', 'Won', 'Lost'];
  static const priorities = ['Low', 'Medium', 'High', 'Urgent'];
  static const sources = ['whatsapp', 'indiamart', 'facebook', 'website', 'direct', 'referel', 'agent'];
  static const followupTypes = ['Phone Call', 'WhatsApp', 'Email', 'Meeting'];

  static Color color(String stage) => switch (stage) {
        'New Lead' => const Color(0xFF6366F1),
        'Contacted' => const Color(0xFF0284C7),
        'Qualified' => const Color(0xFF0D9488),
        'Proposal' => const Color(0xFFCA8A04),
        'Negotiation' => const Color(0xFFEA580C),
        'Won' => const Color(0xFF16A34A),
        'Lost' => const Color(0xFFDC2626),
        'Existing Lead' => const Color(0xFF2563EB),
        _ => const Color(0xFF64748B),
      };

  static Color priorityColor(String p) => switch (p.toLowerCase()) {
        'urgent' => const Color(0xFFDC2626),
        'high' => const Color(0xFFEA580C),
        'medium' => const Color(0xFFCA8A04),
        'low' => const Color(0xFF16A34A),
        _ => const Color(0xFF64748B),
      };
}

class Lead {
  Lead(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get leadId => str(raw, const ['leadId'], '—');
  String get customerName => str(raw, const ['customerName', 'name'], 'Unnamed lead');
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  String get district => str(raw, const ['district', 'deliveryDistrict', 'city', 'location']);
  String get address => str(raw, const ['address', 'deliveryAddress']);
  String get source => str(raw, const ['source', 'leadSource']);
  String get leadType => str(raw, const ['leadType']);
  String get assignedTo => str(raw, const ['assignedTo', 'assignedToUser.fullName']);
  String get priority => str(raw, const ['priority']);
  String get requirement => str(raw, const ['requirement']);
  String get company => str(raw, const ['company']);
  num? get leadValue => numOrNull(raw, const ['leadValue']);
  String get rawStage => str(raw, const ['stage', 'status'], 'New Lead');
  bool get isExisting => leadType.toLowerCase() == 'existing';

  /// The label the web shows on the stage pill.
  String get stageLabel => isExisting && rawStage == 'New Lead' ? 'Existing Lead' : rawStage;
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'leadDate']);
  DateTime? get nextFollowUp => dateOrNull(raw, const ['followUpDateTime', 'followUpDate']);

  List<Json> get followups => asJsonList(raw['followups']);
  List<Json> get notes => asJsonList(raw['notes']);
  List<Json> get reminders => asJsonList(raw['reminders']);
  List<Json> get activities => asJsonList(raw['activities'] ?? raw['activityLog'] ?? raw['history']);
}

class LeadPage {
  LeadPage(this.leads, this.total, this.page, this.totalPages);
  final List<Lead> leads;
  final int total;
  final int page;
  final int totalPages;
}

// ─── Customers ────────────────────────────────────────────────────────────────

class CrmCustomer {
  CrmCustomer(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get customerId => str(raw, const ['customerId'], '—');
  String get name => str(raw, const ['name', 'customerName', 'fullName'], 'Customer');
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  String get district => str(raw, const ['district', 'deliveryDistrict', 'location', 'city']);
  String get address => str(raw, const ['address', 'deliveryAddress']);
  String get assignedTo => str(raw, const ['assignedTo']);
  String get company => str(raw, const ['company', 'companyName']);
  bool get isActive => raw['isActive'] != false;
  num get creditLimit => numOr(raw, const ['creditLimit']);
  num get usedCredit => numOr(raw, const ['usedCredit']);
  num get availableCredit => numOr(raw, const ['availableCredit'], creditLimit - usedCredit);
  String get creditStatus => str(raw, const ['creditStatus']);
  num get totalAmount => numOr(raw, const ['totalAmount', 'totalOrderValue']);
  num get paidAmount => numOr(raw, const ['paidAmount', 'totalPaid']);
  num get balanceAmount => numOr(raw, const ['balanceAmount', 'outstandingBalance'], totalAmount - paidAmount);
  String get paymentStatus => str(raw, const ['paymentStatus']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

// ─── RFQs ─────────────────────────────────────────────────────────────────────

class Rfq {
  Rfq(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get number => str(raw, const ['rfqNumber', 'rfqId'], 'RFQ');
  String get customerName => str(raw, const ['customerName', 'customer.name'], 'Customer');
  String get phone => str(raw, const ['phone', 'mobile']);
  String get email => str(raw, const ['email']);
  String get location => str(raw, const ['location', 'district']);
  String get deliveryAddress => str(raw, const ['deliveryAddress', 'address']);
  String get notes => str(raw, const ['notes']);
  String get status => str(raw, const ['status'], 'Pending');
  String get quotationType => str(raw, const ['quotationType'], 'single');
  String get paymentStatus => str(raw, const ['paymentStatus']);
  num get subtotal => numOr(raw, const ['subtotal']);
  num get totalGst => numOr(raw, const ['totalGst']);
  num get totalAmount => numOr(raw, const ['totalAmount', 'grandTotal'], subtotal + totalGst);
  List<Json> get items => asJsonList(raw['items']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

// ─── Vendors / inventory / attendance ─────────────────────────────────────────

class Vendor {
  Vendor(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['vendorCode', 'vendorId'], '—');
  String get companyName => str(raw, const ['companyName', 'vendorName', 'name'], 'Vendor');
  String get contactName => str(raw, const ['vendorName', 'contactPerson', 'ownerName']);
  String get phone => str(raw, const ['phone', 'mobile', 'contactNumber']);
  String get email => str(raw, const ['email']);
  String get type => str(raw, const ['vendorType', 'vendorType.name', 'type']);
  String get district => str(raw, const ['district', 'city', 'location']);
  num? get rating => numOrNull(raw, const ['rating', 'averageRating']);
  String get status => str(raw, const ['status'], 'active');
}

class InventoryItem {
  InventoryItem(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name', 'itemName', 'productName'], 'Item');
  String get sku => str(raw, const ['sku', 'itemCode']);
  String get category => str(raw, const ['category', 'category.name']);
  String get brand => str(raw, const ['brand', 'brand.name']);
  String get unit => str(raw, const ['unit', 'uom']);
  num get quantity => numOr(raw, const ['quantity', 'currentStock', 'stock']);
  num get minStock => numOr(raw, const ['minStockLevel', 'minStock']);
  num get reorderLevel => numOr(raw, const ['reorderLevel']);
  num? get unitPrice => numOrNull(raw, const ['unitPrice', 'price']);

  /// "low" | "reorder" | "healthy" — same thresholds as the web list.
  String get stockState {
    if (quantity <= minStock) return 'low';
    if (quantity <= reorderLevel) return 'reorder';
    return 'healthy';
  }
}

class AttendanceRecord {
  AttendanceRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName', 'employee.name', 'employee.fullName'], 'Employee');
  String get department => str(raw, const ['department']);
  String get status => str(raw, const ['status'], 'Present');
  String get punchIn => str(raw, const ['punchIn'], '—');
  String get punchOut => str(raw, const ['punchOut'], '—');
  num? get totalHours => numOrNull(raw, const ['totalHours']);
}

// ─── Notifications ────────────────────────────────────────────────────────────

class AppNotification {
  AppNotification(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get title => str(raw, const ['title'], 'Notification');
  String get message => str(raw, const ['message', 'body']);
  String get type => str(raw, const ['type']);
  String get category => str(raw, const ['category'], 'system').toLowerCase();
  String get action => str(raw, const ['action']);
  bool get read => raw['read'] == true || raw['isRead'] == true;
  String get recordId => str(raw, const ['recordId']);
  String get recordType => str(raw, const ['recordType']).toLowerCase();
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'timestamp']);

  /// The user whose action caused the notification, when known.
  String get actorId => str(raw, const ['performedBy.userId']);

  AppNotification markedRead() => AppNotification({...raw, 'read': true});

  /// The app screen for the notification's record (backend `recordType`,
  /// falling back to its category and optional `tab`).
  String? get appRoute {
    final explicit = str(raw, const ['route']);
    if (explicit.isNotEmpty) return explicit;
    final kind = recordType.isNotEmpty ? recordType : category;
    final id = recordId;
    final tab = str(raw, const ['tab']);
    final suffix = tab.isEmpty ? '' : '?tab=${Uri.encodeQueryComponent(tab)}';
    final approvalType = str(asJson(raw['approval']), const ['type']);
    if (approvalType == 'customer_available_credit' && id.isNotEmpty) {
      return '/staff/customers/$id';
    }
    if (approvalType == 'rfq_credit_approval' && id.isNotEmpty) {
      return '/staff/rfqs/$id';
    }
    return switch (kind) {
      'lead' when id.isNotEmpty => '/staff/leads/$id$suffix',
      'lead' => '/staff/leads',
      'order' when id.isNotEmpty => '/staff/orders/$id',
      'order' => '/staff/orders',
      'rfq' || 'quotation' when id.isNotEmpty => '/staff/rfqs/$id$suffix',
      'rfq' || 'quotation' => '/staff/rfqs',
      'customer' when id.isNotEmpty => '/staff/customers/$id$suffix',
      'customer' => '/staff/customers',
      'company' when id.isNotEmpty => '/staff/companies/$id$suffix',
      'company' => '/staff/companies',
      'vendor' when id.isNotEmpty => '/staff/vendors/$id',
      // Dispatch notifications carry the dispatch id, not the order id.
      'dispatch' => '/staff/orders/dispatch',
      'inventory' when id.isNotEmpty => '/staff/inventory/$id',
      'inventory' => '/staff/inventory',
      'user' when id.isNotEmpty => '/staff/users/$id',
      'user' => '/staff/users',
      'idlelockotp' => '/staff/notifications',
      'accounts' || 'account' => '/staff/accounts/manage?tab=approvals',
      'transaction' || 'payment' when id.isNotEmpty => '/staff/orders/$id',
      'transaction' || 'payment' => '/staff/accounts/manage?tab=approvals',
      'incentive' || 'salary' => '/staff/hr/salary',
      'reminder' || 'task' || 'activity' => () {
        final parentType = str(raw, const ['parentType']).toLowerCase();
        final parentId = str(raw, const ['parentId']);
        if (parentId.isNotEmpty) {
          return switch (parentType) {
            'customer' => '/staff/customers/$parentId?tab=reminders',
            'company' => '/staff/companies/$parentId?tab=reminders',
            _ => '/staff/leads/$parentId?tab=reminders',
          };
        }
        return id.isNotEmpty ? '/staff/leads/$id?tab=reminders' : '/staff/crm/activities';
      }(),
      _ => null,
    };
  }

  static Color categoryColor(String category) => switch (category) {
        'lead' => const Color(0xFF06B6D4),
        'customer' => const Color(0xFF8B5CF6),
        'rfq' => const Color(0xFF10B981),
        'order' => const Color(0xFF3B82F6),
        'dispatch' => const Color(0xFFF59E0B),
        'vendor' => const Color(0xFFEC4899),
        'auth' => const Color(0xFF6366F1),
        'security' => const Color(0xFFD97706),
        'inventory' => const Color(0xFF0EA5E9),
        'reminder' || 'system' => const Color(0xFFEA580C),
        _ => const Color(0xFF64748B),
      };

  static IconData categoryIcon(String category) => switch (category) {
        'lead' => Icons.person_add_alt_1_outlined,
        'customer' => Icons.contacts_outlined,
        'rfq' => Icons.request_quote_outlined,
        'order' => Icons.shopping_bag_outlined,
        'dispatch' => Icons.local_shipping_outlined,
        'vendor' => Icons.storefront_outlined,
        'auth' => Icons.lock_outline_rounded,
        'security' => Icons.security_rounded,
        'inventory' => Icons.inventory_2_outlined,
        'reminder' => Icons.alarm_rounded,
        _ => Icons.notifications_none_rounded,
      };
}

class NotificationPage {
  NotificationPage(this.items, this.total, this.page, this.totalPages);
  final List<AppNotification> items;
  final int total;
  final int page;
  final int totalPages;
}
