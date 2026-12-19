import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import 'accounts_models.dart';

/// Accounts data (web: orderApi.js getOrders / payment approvals, vendorApi.js).
/// Mutations return the backend's `message` (or null).
class AccountsRepository {
  AccountsRepository(this._api);
  final ApiClient _api;

  /// A provided repository (tests) or one over the app's [ApiClient].
  static AccountsRepository of(BuildContext context) {
    try {
      return context.read<AccountsRepository>();
    } on ProviderNotFoundException {
      return AccountsRepository(context.read<ApiClient>());
    }
  }

  static String? _message(dynamic res) {
    final m = str(asJson(res), const ['message']);
    return m.isEmpty ? null : m;
  }

  /// GET /orders → `{success, count, orders}` (needs order-management view).
  Future<List<AccountOrder>> orders() async =>
      listFrom(await _api.get('/orders'), const ['orders']).map(AccountOrder.new).toList();

  /// GET /vendors — id → display name, used to label purchase rows. Best effort:
  /// the endpoint needs vendor-management view, so failures yield an empty map.
  Future<Map<String, String>> vendorNames() async {
    try {
      final list = listFrom(await _api.get('/vendors'), const ['vendors']);
      return {
        for (final v in list) str(v, const ['_id', 'id']): str(v, const ['companyName', 'name'], 'Vendor'),
      };
    } catch (_) {
      return const {};
    }
  }

  /// "Void" a sales invoice = cancel the source order (PATCH /orders/:id/status).
  Future<String?> voidOrder(String orderId) async =>
      _message(await _api.patch('/orders/$orderId/status', body: {'status': 'Cancelled'}));

  // ── Company (web AccountCompanies.jsx, accountCompanyApi) ──

  /// GET /account-companies (optional startDate / endDate) → `{companies}`.
  Future<List<AccountCompany>> companies({DateTimeRange? range}) async => listFrom(
    await _api.get('/account-companies', query: _rangeQuery(range)),
    const ['companies', 'data'],
  ).map(AccountCompany.new).toList();

  /// GET /account-companies/:id/orders (optional startDate / endDate) → `{orders}`.
  Future<List<CompanyOrder>> companyOrders(String id, {DateTimeRange? range}) async => listFrom(
    await _api.get('/account-companies/$id/orders', query: _rangeQuery(range)),
    const ['orders'],
  ).map(CompanyOrder.new).toList();

  Future<String?> createCompany(Json body) async => _message(await _api.post('/account-companies', body: body));

  Future<String?> updateCompany(String id, Json body) async =>
      _message(await _api.put('/account-companies/$id', body: body));

  Future<String?> deleteCompany(String id) async => _message(await _api.delete('/account-companies/$id'));

  /// The web's `{startDate: start.startOf('day'), endDate: end.endOf('day')}` as ISO strings.
  static Map<String, dynamic>? _rangeQuery(DateTimeRange? r) {
    if (r == null) return null;
    final start = DateTime(r.start.year, r.start.month, r.start.day);
    final end = DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999);
    return {'startDate': start.toUtc().toIso8601String(), 'endDate': end.toUtc().toIso8601String()};
  }

  /// GET /orders/payment-approvals?status=pending|history
  Future<List<PaymentApproval>> paymentApprovals(String status) async => listFrom(
    await _api.get('/orders/payment-approvals', query: {'status': status}),
    const ['approvals'],
  ).map(PaymentApproval.new).toList();

  Future<String?> approve(PaymentApproval r) async => _message(
    await _api.post(
      r.isSettlement
          ? '/orders/credit-settlements/${r.customerDbId}/${r.requestId}/approve'
          : '/orders/${r.orderId}/payment-requests/${r.requestId}/approve',
    ),
  );

  Future<String?> reject(PaymentApproval r, String reason) async => _message(
    await _api.post(
      r.isSettlement
          ? '/orders/credit-settlements/${r.customerDbId}/${r.requestId}/reject'
          : '/orders/${r.orderId}/payment-requests/${r.requestId}/reject',
      body: {'reason': reason},
    ),
  );
}
