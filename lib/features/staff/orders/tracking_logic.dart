import 'package:flutter/material.dart' show DateTimeRange;

import '../../../core/utils/json.dart';
import 'dispatch_logic.dart';

// Row model of the live Order Tracking page (web G1e: the `T` useMemo, the
// g6 / _6 / v2 status rules and the `E` search / status / date filters).

/// Status filter options of the web select (B1e).
const trackingStatuses = [
  'Pending',
  'Confirmed',
  'Move to Dispatch',
  'Dispatched',
  'Out for Delivery',
  'Delivered',
  'Cancelled',
];

/// Order status → tracking stage label (web g6; unknown values count as Pending).
String trackingStage(dynamic status) {
  if (!jsTruthy(status)) return 'Pending';
  final t = jsString(status).trim().toLowerCase();
  if (t == 'pending') return 'Pending';
  if (t == 'confirmed') return 'Confirmed';
  if (t.contains('move to dispatch') || t.contains('moved to dispatch')) return 'Move to Dispatch';
  if (t.contains('despatch') || t == 'dispatched' || t == 'disptached') return 'Dispatched';
  if (t.contains('out for delivery')) return 'Out for Delivery';
  if (t == 'delivery' || t == 'delivered') return 'Delivered';
  if (t == 'cancelled' || t == 'canceled') return 'Cancelled';
  return 'Pending';
}

/// Payment status label (web _6).
String trackingPayment(dynamic status, num total, num paid) {
  if (jsTruthy(status)) {
    final t = jsString(status).trim().toLowerCase();
    if (t == 'paid') return 'Paid';
    if (t == 'partial') return 'Partial';
    if (t == 'pending') return 'Pending';
    if (t == 'waiting') return 'Waiting';
  }
  if (paid >= total && total > 0) return 'Paid';
  return paid > 0 ? 'Partial' : 'Pending';
}

/// Waiting for Accounts approval (web v2).
bool isWaitingApproval(Json o) =>
    jsString(o['paymentStatus']).toLowerCase() == 'waiting' ||
    asJsonList(o['pendingPayments']).any((p) => p['status'] == 'pending');

double _n(dynamic v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// One order on the tracking page.
class TrackingRow {
  TrackingRow(this.raw, {DateTime? now}) {
    id = jsString(firstTruthy(raw, const ['_id', 'id']));
    final no = orderNumberOf(raw);
    final tail = id.length > 6 ? id.substring(id.length - 6) : id;
    orderNumber = no.isNotEmpty ? no : 'SO-${tail.toUpperCase()}';
    final who = orStr(raw, const ['customer', 'customerName']);
    customer = who.isEmpty ? '—' : who;
    stage = trackingStage(raw['status']);
    total = _n(firstTruthy(raw, const ['totalAmount', 'sellingPrice']));
    paid = raw['paidAmount'] != null
        ? _n(raw['paidAmount'])
        : _n(firstTruthy(raw, const ['advanceAmount', 'receivedAmount']));
    balance = raw['balanceAmount'] != null ? _n(raw['balanceAmount']) : (total - paid).clamp(0, double.infinity);
    paymentStatus = isWaitingApproval(raw) ? 'Waiting' : trackingPayment(raw['paymentStatus'], total, paid);
    final updated = firstTruthy(raw, const ['updatedAt', 'lastUpdated', 'createdAt']);
    lastUpdated = (updated is String ? DateTime.tryParse(updated)?.toLocal() : null) ?? (now ?? DateTime.now());
  }

  final Json raw;
  late final String id;
  late final String orderNumber;
  late final String customer;
  late final String stage;
  late final double total;
  late final double paid;
  late final double balance;
  late final String paymentStatus;
  late final DateTime lastUpdated;

  String get phone => orStr(raw, const ['customerPhone', 'phone', 'mobile']);
  String get site => orStr(raw, const ['deliveryLocation', 'location', 'address']);
  String get product => orStr(raw, const ['product']).isEmpty ? 'Materials' : orStr(raw, const ['product']);
  String get quantity => orStr(raw, const ['quantity']).isEmpty ? '1 Load' : orStr(raw, const ['quantity']);

  /// "Carrier & Fleet": delivery vendor (else vendor name) and vehicle.
  String get carrier => orStr(raw, const ['deliveryVendor', 'vendorName']);
  String get vehicle => orStr(raw, const ['vehicle', 'vehicleNumber']);

  /// The order as the details view receives it (normalised number / customer).
  Json get detailsJson => {
    ...raw,
    '_id': id,
    'id': id,
    'orderNumber': orderNumber,
    'customer': customer,
    'paymentStatus': paymentStatus,
    'totalAmount': cleanNum(total),
    'paidAmount': cleanNum(paid),
    'balanceAmount': cleanNum(balance),
  };

  /// Search over customer, order number, stage and payment status.
  bool matches(String query) {
    final q = query.toLowerCase().trim();
    if (q.isEmpty) return true;
    return customer.toLowerCase().contains(q) ||
        orderNumber.toLowerCase().contains(q) ||
        stage.toLowerCase().contains(q) ||
        paymentStatus.toLowerCase().contains(q);
  }

  /// Date filter: last update after (from − 1 day) and before (to + 1 day).
  bool inWindow(DateTimeRange? range) {
    if (range == null) return true;
    final from = DateTime(range.start.year, range.start.month, range.start.day - 1);
    final to = DateTime(range.end.year, range.end.month, range.end.day + 1);
    return lastUpdated.isAfter(from) && lastUpdated.isBefore(to);
  }
}

/// Rows after the page filters (web `E`).
List<TrackingRow> filterTracking(
  List<TrackingRow> rows, {
  String query = '',
  String? stage,
  DateTimeRange? range,
}) => rows.where((r) => r.matches(query) && (stage == null || r.stage == stage) && r.inWindow(range)).toList();
