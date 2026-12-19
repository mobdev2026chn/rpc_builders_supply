import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/models/order.dart';
import 'order_models.dart';

/// Endpoints behind Order Management, the Dispatch Manager and Payment
/// Details (Frontend/src/store/api/orderApi.js, dispatchApi.js and the vendor /
/// customer / RFQ hooks those pages use). Every call is authorised server-side
/// with the same permission checks the web panel relies on.
class OrdersRepository {
  OrdersRepository(this._api);
  final ApiClient _api;

  /// The provided repository (tests inject a fake), else one over [ApiClient].
  static OrdersRepository of(BuildContext context) {
    try {
      return Provider.of<OrdersRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return OrdersRepository(context.read<ApiClient>());
    }
  }

  static String _message(dynamic res, String fallback) {
    final m = asJson(res)['message'];
    return m is String && m.trim().isNotEmpty ? m : fallback;
  }

  // ─── Orders ─────────────────────────────────────────────────────────────────

  /// GET /orders → `{ success, count, orders }` (newest first, role-scoped).
  Future<List<Order>> orders() async =>
      listFrom(await _api.get('/orders'), const ['orders', 'data']).map(Order.new).toList();

  /// GET /orders/:id (id or order number).
  Future<Order> order(String id) async =>
      Order(objectFrom(await _api.get('/orders/$id'), const ['order', 'data']));

  /// PATCH /orders/:id/status — forward-only, one step at a time.
  Future<String> updateOrderStatus(String id, Json body) async =>
      _message(await _api.patch('/orders/$id/status', body: body), 'Order status updated');

  /// PATCH /orders/:id/cancel (super admin). The validator keeps `cancelReason`,
  /// the controller reads `reason`, so both are sent (the web sends `{ reason, cancelledBy }`).
  Future<void> cancelOrder(String id, String reason, {String cancelledBy = 'Superadmin'}) => _api.patch(
    '/orders/$id/cancel',
    body: {'reason': reason, 'cancelReason': reason, 'cancelledBy': cancelledBy},
  );

  Future<void> deleteOrder(String id) => _api.delete('/orders/$id');

  /// PUT /orders/:id (payment fields are ignored by the server).
  Future<void> updateOrder(String id, Json body) => _api.put('/orders/$id', body: body);

  /// POST /orders/:id/invoice/generate → the stored invoice object.
  Future<Json> generateInvoice(String id) async {
    final res = asJson(await _api.post('/orders/$id/invoice/generate'));
    return asJson(res['invoice']);
  }

  // ─── Payments (sent to Accounts for approval) ───────────────────────────────

  Future<String> addPayment(String orderId, Json body) async => _message(
    await _api.post('/orders/$orderId/payments', body: body),
    'Payment sent to Accounts for approval.',
  );

  Future<String> updatePayment(String orderId, String paymentId, Json body) async => _message(
    await _api.put('/orders/$orderId/payments/$paymentId', body: body),
    'Payment change sent to Accounts for approval.',
  );

  Future<String> deletePayment(String orderId, String paymentId) async => _message(
    await _api.delete('/orders/$orderId/payments/$paymentId'),
    'Payment removal sent to Accounts for approval.',
  );

  /// POST /orders/upload-receipt (multipart field `file`) → S3 URL.
  Future<String> uploadReceipt(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'file': [file],
      },
    );
    final res = asJson(await _api.post('/orders/upload-receipt', body: form));
    return str(res, const ['url', 'data.url']);
  }

  // ─── Dispatch ───────────────────────────────────────────────────────────────

  Future<List<DispatchRecord>> dispatches() async =>
      listFrom(await _api.get('/dispatches'), const ['dispatches', 'data']).map(DispatchRecord.new).toList();

  Future<void> createDispatch(Json body) => _api.post('/dispatches', body: body);

  Future<void> updateDispatch(String id, Json body) => _api.put('/dispatches/$id', body: body);

  Future<String> updateDispatchStatus(String id, Json body) async =>
      _message(await _api.patch('/dispatches/$id/status', body: body), 'Dispatch status updated');

  Future<void> deleteDispatch(String id) => _api.delete('/dispatches/$id');

  /// POST /dispatches/calculate-distance → "45 KM".
  Future<String?> calculateDistance(String from, String to) async {
    final res = asJson(
      await _api.post('/dispatches/calculate-distance', body: {'fromAddress': from, 'toAddress': to}),
    );
    final km = str(res, const ['data.formattedKm']);
    return km.isEmpty ? null : km;
  }

  // ─── Pickers ────────────────────────────────────────────────────────────────

  /// GET /vendors?forSelection=true (blocked / inactive / declined excluded).
  Future<List<VendorOption>> vendorsForSelection() async => listFrom(
    await _api.get('/vendors', query: {'forSelection': 'true'}),
    const ['vendors', 'data'],
  ).map(VendorOption.new).toList();

  /// GET /vehicles (vehicle module; may be forbidden for some roles).
  Future<List<FleetVehicle>> vehicles() async =>
      listFrom(await _api.get('/vehicles'), const ['vehicles', 'data']).map(FleetVehicle.new).toList();

  /// POST /vendors/:id/rate (ratingSource rpc_employee).
  Future<void> rateVendor(String vendorId, Json body) => _api.post('/vendors/$vendorId/rate', body: body);

  /// Web Order Flow (Z1e) "RFQs" count: the length of the GET /leads list
  /// (`leads || data || array`), fetched without params like `useGetLeadsQuery()`.
  Future<int> leadCount() async => listFrom(await _api.get('/leads'), const ['leads', 'data']).length;

  // ─── Payment Details ────────────────────────────────────────────────────────

  Future<List<ExcessRecord>> excessPayments({String status = 'active'}) async => listFrom(
    await _api.get('/excess-payments', query: {'status': status}),
    const ['data', 'excessPayments'],
  ).map(ExcessRecord.new).toList();

  /// POST /excess-payments/:id/settle → refunds or completes the full remainder.
  Future<String> settleExcess(String id, Json body) async =>
      _message(await _api.post('/excess-payments/$id/settle', body: body), 'Excess payment settled');

  Future<List<PayCustomer>> customers() async =>
      listFrom(await _api.get('/customers'), const ['customers', 'data']).map(PayCustomer.new).toList();

  Future<List<Json>> rfqs() async => listFrom(await _api.get('/rfqs'), const ['rfqs', 'data']);

  Future<List<Json>> users() async => listFrom(await _api.get('/users'), const ['users', 'data']);

  /// PATCH /rfqs/:id/resolve-credit-approval `{ decision: accept | decline }`.
  Future<void> resolveRfqCredit(String rfqId, String decision) =>
      _api.patch('/rfqs/$rfqId/resolve-credit-approval', body: {'decision': decision});

  Future<void> addCustomerReminder(String customerId, Json body) =>
      _api.post('/customers/$customerId/reminders', body: body);

  Future<void> addCustomerNote(String customerId, Json body) =>
      _api.post('/customers/$customerId/notes', body: body);
}
