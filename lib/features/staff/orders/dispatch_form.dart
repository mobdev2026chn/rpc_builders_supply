import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../vendors/module_kit.dart' show InlineEmpty;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_logic.dart';
import 'order_models.dart';
import 'order_widgets.dart';
import 'orders_repository.dart';

final _objectId = RegExp(r'^[0-9a-fA-F]{24}$');

/// Values collected by [DispatchFormScreen] — the shared web dispatch modal
/// (o3) used by the Dispatch Manager (F1e) and the Orders page (D$e).
class DispatchValues {
  DispatchValues({
    required this.vendorName,
    required this.vendorId,
    required this.vendorType,
    required this.vehicleNumber,
    required this.fromAddress,
    required this.location,
    required this.km,
    required this.mobileNumber,
    required this.charges,
    required this.personName,
    required this.personPhone,
    required this.comments,
    required this.products,
    required this.quotes,
    this.coordinates,
    this.fromCoordinates,
    this.formattedAddress = '',
  });

  final String vendorName;

  /// `_id` of the vendor whose name matches [vendorName] ('' when unknown).
  final String vendorId;
  final String vendorType;
  final String vehicleNumber;
  final String fromAddress;
  final String location;
  final String km;
  final String mobileNumber;
  final num charges;
  final String personName;
  final String personPhone;
  final String comments;
  final List<String> products;
  final List<VendorQuote> quotes;
  final LatLon? coordinates;
  final LatLon? fromCoordinates;

  /// Pinned site name (the order's formattedAddress when it has coordinates).
  final String formattedAddress;

  List<Json> get _quotes => quotes.map((q) => q.toJson()).toList();
  String get _type => vendorType.isEmpty ? 'distributor' : vendorType;

  /// Dispatch Manager `dispatchDetails` (F1e submit).
  Json dispatchDetails() => {
    'fromAddress': fromAddress,
    'location': location,
    'coordinates': ?coordinates?.toJson(),
    'fromCoordinates': ?fromCoordinates?.toJson(),
    'formattedAddress': coordinates != null && formattedAddress.isNotEmpty ? formattedAddress : location,
    'vendorType': _type,
    'vendorName': vendorName,
    'vehicleNumber': vehicleNumber,
    'noOfProducts': products,
    'km': km,
    'mobileNumber': mobileNumber,
    'deliveryPersonName': personName,
    'deliveryPersonPhone': personPhone,
    'deliveryBoy': personName,
    'collectedBy': personName,
    'agentRole': 'Supplier',
    'comments': comments,
    'charges': charges,
    'deliveryCharge': charges,
    'vendorQuotations': _quotes,
    'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
  };

  /// Dispatch Manager PATCH /orders/:id/status body (status "Dispatched").
  Json managerStatusBody({required String orderNumber}) => {
    'orderNumber': orderNumber,
    'status': 'Dispatched',
    'dispatchDetails': dispatchDetails(),
    'charges': charges,
    'deliveryCharge': charges,
    'vendorQuotations': _quotes,
    'deliveryVendor': vendorName,
    'deliveryPersonName': personName,
    'deliveryPersonPhone': personPhone,
    'deliveryBoy': personName,
    'fromAddress': fromAddress,
  };

  /// Orders page PATCH /orders/:id/status body (status "dispatched", D$e).
  Json orderStatusBody({String? orderNumber, required String userRole, String siteFallback = ''}) {
    final site = location.isNotEmpty ? location : siteFallback;
    return {
      'orderNumber': ?orderNumber,
      'status': 'dispatched',
      'fromAddress': fromAddress,
      'dispatchDetails': {
        'fromAddress': fromAddress,
        'location': site,
        'vendorType': _type,
        'vendorName': vendorName,
        'vehicleNumber': vehicleNumber,
        'noOfProducts': products,
        'km': km,
        'mobileNumber': mobileNumber,
        'deliveryPersonName': personName,
        'deliveryPersonPhone': personPhone,
        'deliveryBoy': personName,
        'collectedBy': personName,
        'comments': comments,
        'charges': charges,
        'deliveryCharge': charges,
        'vendorQuotations': _quotes,
        'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
      },
      'charges': charges,
      'deliveryCharge': charges,
      'vendorQuotations': _quotes,
      'deliveryVendor': vendorName,
      'deliveryPersonName': personName,
      'deliveryPersonPhone': personPhone,
      'deliveryBoy': personName,
      'vehicle': vehicleNumber,
      'km': km,
      'mobileNumber': mobileNumber,
      'location': site,
      if (userRole.isNotEmpty) 'userRole': userRole,
    };
  }

  /// POST / PUT /dispatches body (F1e submit). [fallbackQuotes] are the
  /// order's own quotations, used when none were negotiated.
  Json dispatchRecordBody({
    required String orderNumber,
    required String orderId,
    required String customer,
    required String quantity,
    required String material,
    required String status,
    bool includePod = true,
    List<Json> fallbackQuotes = const [],
  }) {
    return {
      'orderNumber': orderNumber,
      if (_objectId.hasMatch(orderId)) 'orderId': orderId,
      'customer': customer.isEmpty ? 'Customer' : customer,
      'customerLocation': location,
      'location': location,
      'fromAddress': fromAddress,
      'coordinates': ?coordinates?.toJson(),
      'fromCoordinates': ?fromCoordinates?.toJson(),
      'formattedAddress': coordinates != null && formattedAddress.isNotEmpty ? formattedAddress : location,
      'material': products.isNotEmpty ? products.join(', ') : (material.isEmpty ? 'Materials' : material),
      'quantity': quantity.isEmpty ? '1 Load' : quantity,
      'deliveryVendor': vendorName,
      if (vendorId.isNotEmpty) ...{'deliveryVendorId': vendorId, 'vendorId': vendorId},
      'vendorName': vendorName,
      'vendorType': _type,
      'vehicle': vehicleNumber,
      'vehicleNumber': vehicleNumber,
      'driver': mobileNumber.isEmpty ? '' : 'Driver ($mobileNumber)',
      'noOfProducts': products,
      'km': km,
      'mobileNumber': mobileNumber,
      'deliveryPersonName': personName,
      'deliveryPersonPhone': personPhone,
      'deliveryBoy': personName,
      'collectedBy': personName,
      'agentRole': 'Supplier',
      'comments': comments,
      'charges': charges,
      'deliveryCharge': charges,
      'vendorQuotations': _quotes.isNotEmpty ? _quotes : fallbackQuotes,
      'dispatchDate': ymd(DateTime.now()),
      'status': status,
      if (includePod) 'pod': 'Pending',
    };
  }
}

/// Initial form values of the dispatch modal (web Vt / Ht on the Dispatch
/// Manager, pt on the Orders page).
class DispatchPrefill {
  DispatchPrefill._({
    required this.source,
    required this.vendorName,
    required this.vendorType,
    required this.vehicleNumber,
    required this.products,
    required this.fromAddress,
    required this.location,
    required this.km,
    required this.mobileNumber,
    required this.charges,
    required this.personPhone,
    this.personName = '',
    this.comments = '',
    this.coordinates,
    this.fromCoordinates,
    this.formattedAddress = '',
  });

  /// The order / record the negotiation list and quotations come from.
  final Json source;
  final String vendorName;
  final String vendorType;
  final String vehicleNumber;
  final List<String> products;
  final String fromAddress;
  final String location;
  final String km;
  final String mobileNumber;
  final num charges;
  final String personPhone;
  final String personName;
  final String comments;
  final LatLon? coordinates;
  final LatLon? fromCoordinates;
  final String formattedAddress;

  static LatLon? _pin(dynamic v) {
    final j = asJson(v);
    if (!jsTruthy(j['lat']) || !jsTruthy(j['lon'])) return null;
    return LatLon(jsNumber(j['lat']), jsNumber(j['lon']));
  }

  static String _contact(Json e) => last10Digits(orStr(e, const ['mobileNumber', 'customerPhone', 'phone', 'mobile']));

  /// Dispatch Manager, one order or one dispatch record (web Vt).
  factory DispatchPrefill.single(Json e) {
    final location = orStr(e, const ['location', 'deliveryLocation', 'customerLocation']);
    final from = orStr(e, const ['fromAddress', 'dispatchDetails.fromAddress']);
    final coords = _pin(firstTruthy(e, const ['coordinates', 'dispatchDetails.coordinates']));
    return DispatchPrefill._(
      source: e,
      vendorName: orStr(e, const ['vendorName', 'deliveryVendor']),
      vendorType: 'distributor',
      vehicleNumber: orStr(e, const ['vehicleNumber', 'vehicle']),
      products: dispatchProducts([e]),
      fromAddress: from,
      location: location,
      km: jsTruthy(e['km']) ? jsString(e['km']) : estimateKm(from, location),
      mobileNumber: _contact(e),
      charges: initialDeliveryCharge(e),
      personPhone: last10Digits(orStr(e, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone'])),
      personName: orStr(e, const [
        'deliveryPersonName',
        'dispatchDetails.deliveryPersonName',
        'deliveryBoy',
        'dispatchDetails.deliveryBoy',
      ]),
      comments: orStr(e, const ['comments', 'dispatchDetails.comments']),
      coordinates: coords,
      fromCoordinates: _pin(firstTruthy(e, const ['fromCoordinates', 'dispatchDetails.fromCoordinates'])),
      formattedAddress: coords == null ? '' : (orStr(e, const ['formattedAddress']).isEmpty
          ? location
          : orStr(e, const ['formattedAddress'])),
    );
  }

  /// Dispatch Manager, several selected orders (web Ht).
  factory DispatchPrefill.bulk(List<Json> rows) {
    final first = rows.first;
    final location = rows
        .map((e) => orStr(e, const ['location', 'deliveryLocation', 'customerLocation']))
        .where((s) => s.isNotEmpty)
        .toSet()
        .join(' / ');
    final from = orStr(first, const ['fromAddress']);
    final contact = rows.map(_contact).where((s) => s.isNotEmpty).firstOrNull ?? '';
    return DispatchPrefill._(
      source: first,
      vendorName: orStr(first, const ['vendorName', 'deliveryVendor']),
      vendorType: 'distributor',
      vehicleNumber: orStr(first, const ['vehicleNumber', 'vehicle']),
      products: dispatchProducts(rows),
      fromAddress: from,
      location: location,
      km: estimateKm(from, location),
      mobileNumber: contact,
      charges: initialDeliveryCharge(first),
      personPhone: '',
    );
  }

  /// Orders page "Dispatch" (web pt).
  factory DispatchPrefill.ordersPage(Json e) {
    final location = orStr(e, const ['deliveryLocation', 'location', 'customerLocation']);
    final from = orStr(e, const ['fromAddress', 'dispatchDetails.fromAddress']);
    final items = asJsonList(e['items']);
    final km = orStr(e, const ['km', 'dispatchDetails.km']);
    final type = orStr(e, const ['vendorType', 'dispatchDetails.vendorType']);
    return DispatchPrefill._(
      source: e,
      vendorName: orStr(e, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']),
      vendorType: type.isEmpty ? 'distributor' : type,
      vehicleNumber: orStr(e, const ['vehicle', 'vehicleNumber']),
      products: items.isNotEmpty
          ? items.map((i) => i['name']).where(jsTruthy).map(jsString).toList()
          : [orStr(e, const ['product', 'material'])].where((s) => s.isNotEmpty).toList(),
      fromAddress: from,
      location: location,
      km: km.isNotEmpty ? km : estimateKm(from, location),
      mobileNumber: _contact(e),
      charges: initialDeliveryCharge(e),
      personPhone: last10Digits(orStr(e, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone'])),
      personName: orStr(e, const [
        'deliveryPersonName',
        'dispatchDetails.deliveryPersonName',
        'deliveryBoy',
        'dispatchDetails.deliveryBoy',
      ]),
      comments: orStr(e, const ['comments', 'dispatchDetails.comments']),
    );
  }
}

/// Full-screen dispatch form (the web "Dispatch Order" modal). [strict] is
/// the Dispatch Manager flow; otherwise the Orders page flow. Both use the
/// same fields and validation, like the shared web modal.
class DispatchFormScreen extends StatefulWidget {
  const DispatchFormScreen({
    super.key,
    required this.title,
    required this.orders,
    required this.strict,
    required this.onSubmit,
    this.record,
    this.onOrderDetails,
  });

  final String title;
  final List<Order> orders;
  final DispatchRecord? record;
  final bool strict;

  /// Performs the API calls; returns the success message.
  final Future<String> Function(DispatchValues values) onSubmit;

  /// "Order Details" on the negotiation summary.
  final VoidCallback? onOrderDetails;

  @override
  State<DispatchFormScreen> createState() => _DispatchFormScreenState();
}

class _DispatchFormScreenState extends State<DispatchFormScreen> {
  final _form = GlobalKey<FormState>();
  final _vendor = TextEditingController();
  final _vendorType = TextEditingController();
  final _vehicle = TextEditingController();
  final _from = TextEditingController();
  final _location = TextEditingController();
  final _km = TextEditingController();
  final _mobile = TextEditingController();
  final _charges = TextEditingController();
  final _person = TextEditingController();
  final _personPhone = TextEditingController();
  final _comments = TextEditingController();

  late final DispatchPrefill _prefill;

  /// Quotations sent with the dispatch (web `oe` / `pe`).
  List<Json> _quotes = [];

  /// Vendor rate negotiation rows (web `vendorNegotiationList`).
  List<NegotiationRow> _rows = [];
  List<Json>? _vendors;
  Object? _vendorError;
  bool _saving = false;
  bool _calculating = false;
  Timer? _distanceTimer;
  int _distanceRun = 0;

  bool get _ordersPage => !widget.strict;

  num? get _maxDeliveryCharge => dispatchMaxDeliveryCharge([for (final o in widget.orders) _orderRow(o)]);

  Json get _firstRaw {
    final r = widget.record;
    if (r != null) return r.raw;
    return widget.orders.isEmpty ? <String, dynamic>{} : _orderRow(widget.orders.first);
  }

  /// Order JSON as the web list holds it (orderNumber || soNumber || orderNo).
  static Json _orderRow(Order o) => {...o.raw, 'orderNumber': orderNumberOf(o.raw)};

  @override
  void initState() {
    super.initState();
    if (_ordersPage) {
      _prefill = DispatchPrefill.ordersPage(_firstRaw);
    } else if (widget.record == null && widget.orders.length > 1) {
      _prefill = DispatchPrefill.bulk(widget.orders.map(_orderRow).toList());
    } else {
      _prefill = DispatchPrefill.single(_firstRaw);
    }
    final p = _prefill;
    _vendor.text = p.vendorName;
    _vendorType.text = p.vendorType;
    _vehicle.text = p.vehicleNumber;
    _from.text = p.fromAddress;
    _location.text = p.location;
    _km.text = p.km;
    _mobile.text = p.mobileNumber;
    _charges.text = '${p.charges}';
    _person.text = p.personName;
    _personPhone.text = p.personPhone;
    _comments.text = p.comments;
    _quotes = quotationsOf(p.source);
    _loadVendors();
    if (p.fromAddress.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_calculateDistance());
      });
    }
  }

  @override
  void dispose() {
    _distanceTimer?.cancel();
    for (final c in [
      _vendor,
      _vendorType,
      _vehicle,
      _from,
      _location,
      _km,
      _mobile,
      _charges,
      _person,
      _personPhone,
      _comments,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadVendors() async {
    try {
      final list = await OrdersRepository.of(context).vendorsForSelection();
      if (!mounted) return;
      setState(() {
        _vendors = list.map((v) => v.raw).toList();
        _vendorError = null;
        _rows = buildNegotiationRows(
          _prefill.source,
          _vendors!,
          formVendor: _vendor.text,
          ordersPage: _ordersPage,
        );
      });
      if (_prefill.fromAddress.isEmpty) _fillPickup(_vendor.text);
    } catch (e) {
      if (mounted) setState(() => _vendorError = e);
    }
  }

  /// Pickup address from the vendor (web Pt / dt), then the distance.
  void _fillPickup(String vendorName) {
    final v = vendorByName(_vendors ?? const [], vendorName);
    final address = v == null ? '' : vendorPickupAddress(v, ordersPage: _ordersPage);
    if (_ordersPage) {
      if (_from.text.trim().isNotEmpty) return;
      _from.text = address.isNotEmpty ? address : 'Erode Main Yard, Tamil Nadu';
    } else {
      // The web falls back to the browser's live GPS location here; the app
      // has no location access, so the address is left for the user to type.
      if (address.isEmpty) return;
      _from.text = address;
    }
    _calculateDistance();
  }

  void _scheduleDistance() {
    _distanceTimer?.cancel();
    _distanceTimer = Timer(const Duration(milliseconds: 600), _calculateDistance);
  }

  /// Local estimate first, then POST /dispatches/calculate-distance (web Mt / lt).
  Future<void> _calculateDistance() async {
    final from = _from.text;
    final to = _location.text;
    _km.text = estimateKm(from, to);
    if (from.trim().isEmpty || to.trim().isEmpty || !mounted) return;
    final run = ++_distanceRun;
    setState(() => _calculating = true);
    try {
      final km = await OrdersRepository.of(context).calculateDistance(from, to);
      if (km != null && mounted && run == _distanceRun) _km.text = km;
    } catch (_) {
      // The local estimate stays; the user can still type the distance.
    } finally {
      if (mounted && run == _distanceRun) setState(() => _calculating = false);
    }
  }

  NegotiationRow? get _chosen => _rows.where((r) => r.isSelected).firstOrNull;
  int get _quotedCount => _rows.where((r) => r.amount != null).length;

  Future<void> _pickVendor() async {
    final vendors = _vendors;
    if (vendors == null) {
      showSnack(context, _vendorError == null ? 'Loading vendors…' : 'Could not load vendors.');
      if (_vendorError != null) _loadVendors();
      return;
    }
    final options = vendors.where(isSelectableVendor).toList();
    final picked = await showPanelSheet<String>(
      context,
      title: 'Select vendor',
      builder: (ctx) => _VendorPickerList(
        options: [
          for (final v in options)
            (vendorDisplayName(v), _optionLabel(v)),
        ],
        selected: _vendor.text,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _vendor.text = picked;
      final row = _rows.where((r) => r.vendorName.toLowerCase() == picked.toLowerCase()).firstOrNull;
      if (row?.amount != null) _charges.text = '${row!.amount}';
    });
    _fillPickup(picked);
  }

  /// Select label with the quoted rate (web o3 options).
  String _optionLabel(Json v) {
    final label = vendorOptionLabel(v, ordersPage: _ordersPage);
    final name = vendorDisplayName(v).toLowerCase();
    final row = _rows.where((r) => r.vendorName.toLowerCase() == name).firstOrNull;
    if (row?.amount == null) return label;
    return '$label — Quoted: ${Fmt.inr(row!.amount)}${row.isSelected ? ' ★ Chosen' : ''}';
  }

  Future<void> _negotiate() async {
    if (_vendors == null) {
      showSnack(context, 'Loading vendors…');
      return;
    }
    final src = _prefill.source;
    final orderNo = orStr(src, const ['orderNumber', 'soNumber']);
    final chosen = await Navigator.of(context).push<NegotiationRow>(
      MaterialPageRoute(
        builder: (_) => VendorNegotiationScreen(
          rows: _rows,
          ordersPage: _ordersPage,
          orderNumber: orderNo,
          customer: orStr(src, const ['customer', 'customerName']),
          product: orStr(src, const ['product', 'material']),
          quantity: orStr(src, const ['quantity']),
          location: _location.text.isNotEmpty ? _location.text : orStr(src, const ['deliveryLocation']),
          distance: _km.text,
          onOrderDetails: widget.onOrderDetails,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {}); // rates typed in the negotiation stay on the rows
    if (chosen == null) return;
    final v = (_vendors ?? const <Json>[])
        .where(
          (v) =>
              (jsTruthy(v['_id']) && jsString(v['_id']) == chosen.vendorId) ||
              (vendorDisplayName(v).isNotEmpty && vendorDisplayName(v).toLowerCase() == chosen.vendorName.toLowerCase()),
        )
        .firstOrNull;
    final rate = chosen.amount ?? 0;
    final vehicle = v == null ? '' : VendorOption(v).vehicleNumber;
    final type = v == null ? 'distributor' : orStr(v, const ['vendorType']);
    final phone = last10Digits(
      v == null ? chosen.phone : orStr(v, const ['phone', 'mobileNumber']).ifEmpty(chosen.phone),
    );
    setState(() {
      _vendor.text = chosen.vendorName;
      _charges.text = '$rate';
      if (vehicle.isNotEmpty) _vehicle.text = vehicle;
      _vendorType.text = type.isEmpty ? 'distributor' : type;
      if (phone.isNotEmpty) _mobile.text = phone;
      _quotes = quotationsFromRows(_rows, chosen);
    });
    _fillPickup(chosen.vendorName);
    showSnack(context, 'Assigned vendor "${chosen.vendorName}" with delivery charge ${Fmt.inr(rate)}');
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final vendorName = _vendor.text;
    final match = vendorByName(_vendors ?? const [], vendorName);
    final values = DispatchValues(
      vendorName: vendorName,
      vendorId: match == null ? '' : orStr(match, const ['_id']),
      vendorType: _vendorType.text,
      vehicleNumber: _vehicle.text,
      fromAddress: _from.text,
      location: _location.text,
      km: _km.text,
      mobileNumber: _mobile.text,
      charges: num.tryParse(_charges.text.replaceAll(',', '').trim()) ?? 0,
      personName: _person.text.trim(),
      personPhone: _personPhone.text.trim(),
      comments: _comments.text,
      products: _prefill.products,
      quotes: _quotes.map(VendorQuote.new).toList(),
      coordinates: _ordersPage ? null : _prefill.coordinates,
      fromCoordinates: _ordersPage ? null : _prefill.fromCoordinates,
      formattedAddress: _prefill.formattedAddress,
    );
    setState(() => _saving = true);
    try {
      final message = await widget.onSubmit(values);
      if (!mounted) return;
      showSnack(context, message);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final chosen = _chosen;
    final quoted = _quotedCount;
    final maxCharge = _maxDeliveryCharge;
    final chargesHelper = maxCharge == null
        ? null
        : maxCharge == 0
        ? 'Order Amount is ₹0 — Delivery Charge cannot exceed ₹0.'
        : 'Max allowed: ₹${Fmt.number(maxCharge)}';
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)];
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(widget.title)), flexibleSpace: const AppBarSkyline()),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            NoticeBanner(
              color: chosen != null ? c.success : c.action,
              icon: chosen != null ? Icons.task_alt_rounded : Icons.handshake_outlined,
              title: chosen != null
                  ? 'Assigned Vendor: ${chosen.vendorName} · Agreed Rate: ${Fmt.inr(chosen.amount ?? 0)}'
                  : 'Vendor Rate Negotiation for Dispatch',
              message: chosen != null
                  ? 'Delivery charge is set to ${Fmt.inr(chosen.amount ?? 0)}. '
                        'This order will be routed specifically to ${chosen.vendorName}.'
                  : quoted > 0
                  ? '$quoted vendor quote(s) received. Select your preferred vendor to apply the negotiated rate.'
                  : 'Call and negotiate delivery charges with all vendors first before confirming dispatch.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: chosen != null ? c.success : c.action,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _negotiate,
                icon: const Icon(Icons.handshake_outlined, size: 18),
                label: Text(
                  chosen != null
                      ? 'Re-negotiate / View Quotes'
                      : quoted > 0
                      ? 'Select from Quotes ($quoted)'
                      : 'Negotiate Rates with Vendors',
                ),
              ),
            ),
            const SizedBox(height: 12),
            FormSection(
              title: 'Delivery Vendor',
              icon: Icons.storefront_outlined,
              trailing: TextButton(
                onPressed: _negotiate,
                child: Text(quoted > 0 ? 'Negotiate ($quoted)' : 'Negotiate'),
              ),
              children: [
                _WebField(
                  controller: _vendor,
                  label: 'Vendor Name',
                  hint: 'Select vendor',
                  icon: Icons.storefront_outlined,
                  requiredMessage: 'Please select vendor',
                  readOnly: true,
                  onTap: _pickVendor,
                  suffix: _vendors == null && _vendorError == null
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : const Icon(Icons.arrow_drop_down_rounded),
                ),
                if (_vendorError != null)
                  Text(
                    'Vendors could not be loaded: $_vendorError',
                    style: AppFonts.panel(size: 12, color: c.danger),
                  ),
                _WebField(controller: _vendorType, label: 'Vendor Type', readOnly: true, enabled: false),
                _WebField(
                  controller: _vehicle,
                  label: 'Vehicle Number',
                  hint: 'e.g. TN 33 AX 4521',
                  icon: Icons.local_shipping_outlined,
                  requiredMessage: 'Please enter vehicle number',
                ),
              ],
            ),
            FormSection(
              title: 'Ordered Products',
              icon: Icons.inventory_2_outlined,
              children: [
                if (_prefill.products.isEmpty)
                  Text('No products found', style: AppFonts.panel(size: 13, color: c.textMuted))
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final p in _prefill.products) Pill(p, color: c.info)],
                  ),
              ],
            ),
            FormSection(
              title: 'Route',
              icon: Icons.route_outlined,
              children: [
                _WebField(
                  controller: _from,
                  label: 'From Address',
                  hint: 'Pickup location',
                  icon: Icons.place_outlined,
                  requiredMessage: 'Please enter from address',
                  maxLines: 2,
                  onChanged: (_) => _scheduleDistance(),
                ),
                _WebField(
                  controller: _location,
                  label: 'To Address',
                  hint: 'Delivery location',
                  icon: Icons.place_outlined,
                  requiredMessage: 'Please enter delivery address',
                  maxLines: 2,
                  onChanged: (_) => _scheduleDistance(),
                ),
                _WebField(
                  controller: _km,
                  label: 'Distance (KM)',
                  hint: 'e.g. 45 KM',
                  icon: Icons.straighten_rounded,
                  requiredMessage: 'Please enter distance',
                  suffix: _calculating
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
                _WebField(
                  controller: _mobile,
                  label: 'Contact Number',
                  hint: 'e.g. 9876543210',
                  icon: RpcIcons.call,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  requiredMessage: 'Please enter contact number',
                  validator: (v) => RegExp(r'^\d{10}$').hasMatch(v) ? null : 'Contact number must be exactly 10 digits',
                ),
                _WebField(
                  controller: _charges,
                  label: 'Delivery Charge (₹)',
                  hint: '0',
                  helper: chargesHelper,
                  icon: Icons.currency_rupee_rounded,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  validator: (v) {
                    final numVal = num.tryParse(v.replaceAll(',', '').trim()) ?? 0;
                    if (numVal < 0) return 'Delivery charge cannot be negative';
                    if (maxCharge != null && numVal > maxCharge) {
                      return 'Delivery charge cannot exceed Order Amount (₹${Fmt.number(maxCharge)})';
                    }
                    return null;
                  },
                ),
              ],
            ),
            FormSection(
              title: 'Delivery Person',
              icon: Icons.badge_outlined,
              children: [
                _WebField(
                  controller: _person,
                  label: 'Delivery Person Name',
                  hint: 'e.g. Ramesh Kumar',
                  icon: Icons.person_outline_rounded,
                  requiredMessage: 'Please enter delivery person name',
                  validator: (v) => v.length < 2 ? 'Name must be at least 2 characters' : null,
                ),
                _WebField(
                  controller: _personPhone,
                  label: 'Delivery Person Phone Number',
                  hint: 'e.g. 9876543210',
                  icon: RpcIcons.call,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  requiredMessage: 'Please enter delivery person phone number',
                  validator: (v) =>
                      RegExp(r'^\d{10}$').hasMatch(v) ? null : 'Please enter a valid 10-digit numeric phone number',
                ),
                _WebField(controller: _comments, label: 'Remarks', hint: 'Optional delivery remarks', maxLines: 2),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: SubmitBar(
        label: 'Confirm Dispatch',
        icon: Icons.local_shipping_rounded,
        loading: _saving,
        onPressed: _submit,
        secondary: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Text field with the web modal's exact required / rule messages.
class _WebField extends StatelessWidget {
  const _WebField({
    required this.controller,
    this.label,
    this.hint,
    this.helper,
    this.icon,
    this.requiredMessage,
    this.validator,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.readOnly = false,
    this.enabled = true,
    this.onTap,
    this.onChanged,
    this.suffix,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final String? helper;
  final IconData? icon;
  final String? requiredMessage;
  final String? Function(String value)? validator;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final bool readOnly;
  final bool enabled;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
    inputFormatters: inputFormatters,
    maxLines: maxLines,
    readOnly: readOnly,
    enabled: enabled,
    onTap: onTap,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: requiredMessage == null ? label : '$label *',
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      alignLabelWithHint: maxLines > 1,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      suffixIcon: suffix,
    ),
    validator: (v) {
      final value = (v ?? '').trim();
      if (requiredMessage != null && value.isEmpty) return requiredMessage;
      if (value.isEmpty) return null;
      return validator?.call(value);
    },
  );
}

class _VendorPickerList extends StatefulWidget {
  const _VendorPickerList({required this.options, required this.selected});

  /// (value, label) pairs.
  final List<(String, String)> options;
  final String selected;

  @override
  State<_VendorPickerList> createState() => _VendorPickerListState();
}

class _VendorPickerListState extends State<_VendorPickerList> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.options.where((o) => o.$2.toLowerCase().contains(q)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSearchField(hint: 'Select vendor', onChanged: (v) => setState(() => _q = v)),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: InlineEmpty('No vendors found')),
        for (final (value, label) in list)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              value.toLowerCase() == widget.selected.toLowerCase()
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: c.action,
            ),
            title: Text(label),
            onTap: () => Navigator.pop(context, value),
          ),
      ],
    );
  }
}

/// "Vendor Rate Negotiation & Delivery Quotations" (web D1e): call vendors,
/// type their quoted rates on [rows] and pick one. Pops the chosen row on
/// "Assign Selected Vendor & Delivery Charge".
class VendorNegotiationScreen extends StatefulWidget {
  const VendorNegotiationScreen({
    super.key,
    required this.rows,
    this.ordersPage = false,
    this.orderNumber = '',
    this.customer = '',
    this.product = '',
    this.quantity = '',
    this.location = '',
    this.distance = '',
    this.onOrderDetails,
  });

  final List<NegotiationRow> rows;
  final bool ordersPage;
  final String orderNumber;
  final String customer;
  final String product;
  final String quantity;
  final String location;
  final String distance;
  final VoidCallback? onOrderDetails;

  @override
  State<VendorNegotiationScreen> createState() => _VendorNegotiationScreenState();
}

class _VendorNegotiationScreenState extends State<VendorNegotiationScreen> {
  final Map<String, TextEditingController> _amounts = {};
  String _q = '';

  @override
  void initState() {
    super.initState();
    for (final r in widget.rows) {
      _amounts[r.vendorId] = TextEditingController(text: r.amount == null ? '' : '${r.amount}');
    }
  }

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _setAmount(NegotiationRow r, String text) {
    final t = text.replaceAll(',', '').trim();
    setState(() => r.amount = t.isEmpty ? null : num.tryParse(t));
  }

  void _select(NegotiationRow chosen) => setState(() {
    for (final r in widget.rows) {
      r.isSelected = r.vendorId == chosen.vendorId;
    }
  });

  void _confirm() {
    final chosen = widget.rows.where((r) => r.isSelected).firstOrNull;
    if (chosen == null) {
      showSnack(context, 'Please select a vendor from the list to assign for delivery.');
      return;
    }
    if (chosen.amount == null) {
      showSnack(
        context,
        widget.ordersPage
            ? 'Please enter the negotiated delivery rate for "${chosen.vendorName}".'
            : 'Please enter the negotiated rate for "${chosen.vendorName}".',
      );
      return;
    }
    Navigator.pop(context, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rows = widget.rows;
    final list = rows.where((r) => negotiationMatches(r, _q)).toList();
    final quoted = rows.where((r) => r.amount != null).length;
    final assigned = rows.where((r) => r.isSelected).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(
          Text(
            widget.ordersPage
                ? 'Vendor Delivery Quotation & Rate Negotiation'
                : 'Vendor Rate Negotiation & Delivery Quotations',
          ),
        ),
flexibleSpace: const AppBarSkyline(),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Call each vendor, negotiate delivery rates, input individual quoted amounts, and assign the chosen vendor.',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                if (widget.orderNumber.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  PanelCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Order #${widget.orderNumber}',
                                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ),
                            if (widget.onOrderDetails != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                onPressed: widget.onOrderDetails,
                                icon: const Icon(Icons.visibility_outlined, size: 16),
                                label: const Text('Order Details'),
                              ),
                          ],
                        ),
                        Text(
                          'Customer: ${widget.customer.isEmpty ? 'Customer' : widget.customer}',
                          style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                        ),
                        Text(
                          'Product: ${widget.product.isEmpty ? 'Materials' : widget.product} '
                          '(${widget.quantity.isEmpty ? '1 Load' : widget.quantity})',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Pill(widget.location.isEmpty ? 'Site' : widget.location, color: c.action, dense: true),
                            if (widget.distance.isNotEmpty)
                              Pill('Distance: ${widget.distance}', color: c.info, dense: true),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Pill('Total Vendors: ${rows.length}', color: c.info),
                    Pill('Quoted: $quoted', color: c.success),
                    if (assigned != null) Pill('Assigned: ${assigned.vendorName}', color: c.action),
                  ],
                ),
                const SizedBox(height: 8),
                PanelSearchField(
                  hint: 'Search vendor by name, phone, or district...',
                  onChanged: (v) => setState(() => _q = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const InlineEmpty('No vendors found')
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _rowCard(c, list[i]),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SubmitBar(
        label: 'Assign Selected Vendor & Delivery Charge',
        icon: Icons.task_alt_rounded,
        onPressed: _confirm,
        secondary: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ),
    );
  }

  Widget _rowCard(PanelColors c, NegotiationRow r) => PanelCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                r.vendorName,
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            if (r.isSelected) Pill('ASSIGNED', color: c.success, dense: true),
          ],
        ),
        if (r.district.isNotEmpty || r.category.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (r.district.isNotEmpty) Pill(r.district, color: c.textSecondary, dense: true),
              if (r.category.isNotEmpty) Pill(r.category, color: c.textSecondary, dense: true),
            ],
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: r.phone.isNotEmpty && r.phone != '—'
              ? InkWell(
                  onTap: () => callPhone(r.phone),
                  child: Row(
                    children: [
                      Icon(RpcIcons.call, size: 16, color: c.success),
                      const SizedBox(width: 6),
                      Text(r.phone, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.info)),
                    ],
                  ),
                )
              : Text('—', style: AppFonts.panel(size: 13, color: c.textMuted)),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _amounts[r.vendorId],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                onChanged: (v) => _setAmount(r, v),
                decoration: const InputDecoration(
                  labelText: 'Negotiated Rate (₹)',
                  hintText: 'Enter quoted rate',
                  prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 10),
            r.isSelected
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.success),
                    onPressed: () => _select(r),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Selected'),
                  )
                : OutlinedButton(onPressed: () => _select(r), child: const Text('Select')),
          ],
        ),
      ],
    ),
  );
}
