import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';

/// /staff/vehicles/expenses/:id/edit — finds the expense when not passed in
/// (the API has no GET by id, so the list is searched).
class ExpenseEditLoader extends StatelessWidget {
  const ExpenseEditLoader({super.key, required this.id, this.initial});
  final String id;
  final VehicleExpense? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return ExpenseFormScreen(existing: initial);
    return AsyncBuilder<VehicleExpense>(
      load: () async {
        final all = await VehiclesRepository.of(context).expenses();
        final match = all.where((e) => e.id == id || e.expenseId == id).firstOrNull;
        if (match == null) throw ApiException('Expense record not found', statusCode: 404);
        return match;
      },
      frame: (child) => Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Expense')), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (_, e, _) => ExpenseFormScreen(existing: e),
    );
  }
}

/// Record / edit a vehicle expense (web: ExpenseModal.jsx) — multipart with
/// the receipt under `receiptDocument`.
class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key, this.existing, this.vehicleId, this.expenseType});
  final VehicleExpense? existing;
  final String? vehicleId;
  final String? expenseType;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _odometer = TextEditingController();
  final _liters = TextEditingController();
  final _rate = TextEditingController();
  final _station = TextEditingController();
  final _center = TextEditingController();
  final _nextKm = TextEditingController();
  final _invoice = TextEditingController();
  final _notes = TextEditingController();
  String? _vehicleId;
  String _type = 'Petrol / Fuel';
  String? _payment;
  String? _serviceCategory;
  DateTime _date = DateTime.now();
  DateTime? _nextServiceDate;
  DateTime? _validUntil;
  List<PickedUpload> _receipt = [];
  List<Vehicle> _vehicles = const [];
  bool _loadingVehicles = true;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;
  bool get _isFuel => _type == 'Petrol / Fuel';
  bool get _isService => _type == 'Service & Maintenance';
  bool get _isRenewal => _type == 'Insurance Renewal' || _type == 'FC Renewal';

  static String _n(num? v) => v == null ? '' : (v % 1 == 0 ? v.toInt().toString() : v.toString());

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      // The record's own values, as the web modal loads them.
      final raw = e.raw;
      String s(String k) => str(raw, [k]);
      String n(String k) => _n(numOrNull(raw, [k]));
      _vehicleId = e.vehicleId;
      _type = s('expenseType').isEmpty ? 'Petrol / Fuel' : s('expenseType');
      _title.text = s('title');
      _amount.text = n('amount');
      _odometer.text = n('odometerKm');
      _liters.text = n('fuelLiters');
      _rate.text = n('fuelRatePerLiter');
      _station.text = s('fuelStation');
      _center.text = s('serviceCenter');
      _nextKm.text = n('nextServiceKmDue');
      _invoice.text = s('invoiceNumber');
      _notes.text = s('notes');
      _date = e.expenseDate ?? DateTime.now();
      _nextServiceDate = e.nextServiceDateDue;
      _validUntil = e.newValidUntilDate;
      _payment = s('paymentMode').isEmpty ? null : s('paymentMode');
      _serviceCategory = s('serviceCategory').isEmpty ? null : s('serviceCategory');
    } else {
      // New expense: Petrol / Fuel, UPI, today, ₹102.5 / litre.
      _vehicleId = widget.vehicleId;
      if (expenseTypes.any((t) => t.$1 == widget.expenseType)) _type = widget.expenseType!;
      _payment = 'Online Transfer / UPI';
      _rate.text = '102.5';
    }
    _loadVehicles();
  }

  Future<void> _loadVehicles() async {
    try {
      final list = await VehiclesRepository.of(context).vehicles();
      if (!mounted) return;
      setState(() => _vehicles = list);
      // Without a chosen vehicle the web preselects the first one.
      if (!_editing) _onVehicle(_vehicleId ?? list.firstOrNull?.id);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load vehicles.');
    } finally {
      if (mounted) setState(() => _loadingVehicles = false);
    }
  }

  void _onVehicle(String? id) {
    setState(() => _vehicleId = id);
    final v = _vehicles.where((x) => x.id == id).firstOrNull;
    if (!_editing && v != null) _odometer.text = _n(v.mileageKm);
  }

  /// Litres × rate, rounded, fills the amount (web: onChange of either).
  void _recalcFuel() {
    final l = num.tryParse(_liters.text.trim());
    final r = num.tryParse(_rate.text.trim());
    if (l != null && l != 0 && r != null && r != 0) _amount.text = (l * r).round().toString();
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _amount,
      _odometer,
      _liters,
      _rate,
      _station,
      _center,
      _nextKm,
      _invoice,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _iso(DateTime d) => DateTime(d.year, d.month, d.day, 12).toUtc().toIso8601String();

  /// Like the web's saveVehicleExpense: the form's fields for the chosen
  /// category, empty ones left out (create and edit alike).
  Map<String, dynamic> _payload() {
    final fields = <String, dynamic>{
      'vehicleId': _vehicleId,
      'expenseType': _type,
      'title': _title.text.trim(),
      'amount': _amount.text.trim(),
      'expenseDate': _iso(_date),
      'odometerKm': _odometer.text.trim(),
      'paymentMode': _payment,
      if (_isFuel) ...{
        'fuelLiters': _liters.text.trim(),
        'fuelRatePerLiter': _rate.text.trim(),
        'fuelStation': _station.text.trim(),
      },
      if (_isService) ...{
        'serviceCenter': _center.text.trim(),
        'serviceCategory': _serviceCategory,
        'nextServiceKmDue': _nextKm.text.trim(),
        if (_nextServiceDate != null) 'nextServiceDateDue': _iso(_nextServiceDate!),
      },
      if (_isRenewal && _validUntil != null) 'newValidUntilDate': _iso(_validUntil!),
      'invoiceNumber': _invoice.text.trim(),
      'notes': _notes.text.trim(),
    };
    fields.removeWhere((_, v) => v == null || (v is String && v.isEmpty));
    return fields;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await VehiclesRepository.of(context).saveExpense(
        id: widget.existing?.id,
        fields: _payload(),
        receipt: _receipt.isEmpty ? null : _receipt.first,
      );
      if (!mounted) return;
      showSnack(context, _editing ? 'Expense updated successfully!' : 'Expense recorded and vehicle timeline updated!');
      context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to save expense');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _pair(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: 10),
      Expanded(child: b),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final existingReceipt = widget.existing?.receiptDocument ?? '';
    const number = TextInputType.numberWithOptions(decimal: true);
    // The web route only checks the module (no submodule).
    return RequireAccess(
      module: ModuleKeys.vehicles,
      title: 'Vehicle Expense',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Text(
              _editing ? 'Edit Expense: ${widget.existing!.title}' : 'Log Fleet Expense / Fuel / Maintenance',
            ),
          ),
flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: SubmitBar(
          label: _editing ? 'Update Expense' : 'Record Expense',
          loading: _saving,
          onPressed: _save,
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_error != null) FormErrorBanner(_error!),
              FormSection(
                title: 'Expense',
                icon: Icons.receipt_long_outlined,
                children: [
                  SearchPickerField<Vehicle>(
                    label: 'Select Vehicle',
                    required: true,
                    enabled: !_editing,
                    loading: _loadingVehicles,
                    items: _vehicles,
                    value: _vehicleId,
                    labelOf: (v) => v.pickerLabel,
                    idOf: (v) => v.id,
                    icon: Icons.local_shipping_outlined,
                    onChanged: (v) => _onVehicle(v?.id),
                  ),
                  if (_editing && _vehicles.isEmpty && widget.existing!.vehicleNo.isNotEmpty)
                    Text(
                      '${widget.existing!.vehicleNo} — ${widget.existing!.vehicleName}',
                      style: AppFonts.panel(size: 12.5, color: c.textMuted),
                    ),
                  IgnorePointer(
                    ignoring: _editing,
                    child: Opacity(
                      opacity: _editing ? 0.6 : 1,
                      child: PanelDropdown<String>(
                        label: 'Expense Category',
                        required: true,
                        value: _type,
                        items: [
                          for (final t in expenseTypes) t.$1,
                          if (!expenseTypes.any((t) => t.$1 == _type)) _type,
                        ],
                        itemLabel: expenseTypeLabel,
                        onChanged: (v) => setState(() => _type = v ?? _type),
                      ),
                    ),
                  ),
                  PanelTextField(
                    controller: _title,
                    label: 'Expense Title / Description',
                    hint: 'e.g. Diesel full tank / 50,000 KM Engine Service',
                    required: true,
                  ),
                  _pair(
                    PanelTextField(
                      controller: _amount,
                      label: 'Total Amount (₹)',
                      hint: 'e.g. 4500',
                      required: true,
                      keyboardType: number,
                      validator: Validators.positive,
                    ),
                    PanelDateField(
                      label: 'Expense Date',
                      required: true,
                      clearable: false,
                      value: _date,
                      onChanged: (d) => setState(() => _date = d ?? _date),
                    ),
                  ),
                  PanelTextField(
                    controller: _odometer,
                    label: 'Odometer Reading (KM)',
                    hint: 'e.g. 45800',
                    keyboardType: TextInputType.number,
                    validator: Validators.positive,
                  ),
                  PanelDropdown<String>(
                    label: 'Payment Mode',
                    value: _payment,
                    items: [...paymentModes, if (_payment != null && !paymentModes.contains(_payment)) _payment!],
                    onChanged: (v) => setState(() => _payment = v),
                  ),
                ],
              ),
              if (_isFuel)
                FormSection(
                  title: 'Fuel Refill Details',
                  icon: Icons.local_gas_station_outlined,
                  children: [
                    _pair(
                      PanelTextField(
                        controller: _liters,
                        label: 'Fuel Quantity (Litres)',
                        hint: 'e.g. 50',
                        keyboardType: number,
                        validator: Validators.positive,
                        onChanged: (_) => _recalcFuel(),
                      ),
                      PanelTextField(
                        controller: _rate,
                        label: 'Rate / Litre (₹)',
                        hint: 'e.g. 102.5',
                        keyboardType: number,
                        validator: Validators.positive,
                        onChanged: (_) => _recalcFuel(),
                      ),
                    ),
                    PanelTextField(
                      controller: _station,
                      label: 'Fuel Station Name',
                      hint: 'e.g. HPCL Bypass / IndianOil',
                    ),
                  ],
                ),
              if (_isService)
                FormSection(
                  title: 'Service & Workshop Details',
                  icon: Icons.build_outlined,
                  children: [
                    PanelTextField(
                      controller: _center,
                      label: 'Service Center / Workshop',
                      hint: 'e.g. Authorized Tata Motors Workshop',
                    ),
                    PanelDropdown<String>(
                      label: 'Service Category',
                      value: _serviceCategory,
                      items: [
                        for (final s in serviceCategories) s.$1,
                        if (_serviceCategory != null && !serviceCategories.any((s) => s.$1 == _serviceCategory))
                          _serviceCategory!,
                      ],
                      itemLabel: (v) => serviceCategories.firstWhere((s) => s.$1 == v, orElse: () => (v, v)).$2,
                      onChanged: (v) => setState(() => _serviceCategory = v),
                    ),
                    _pair(
                      PanelTextField(
                        controller: _nextKm,
                        label: 'Next Service Target (KM)',
                        hint: 'e.g. 55000',
                        keyboardType: TextInputType.number,
                        validator: Validators.number,
                      ),
                      PanelDateField(
                        label: 'Next Service Due Date',
                        value: _nextServiceDate,
                        onChanged: (d) => setState(() => _nextServiceDate = d),
                      ),
                    ),
                  ],
                ),
              if (_isRenewal)
                FormSection(
                  title: 'Renewal Validity Extension',
                  icon: Icons.verified_user_outlined,
                  children: [
                    PanelDateField(
                      label: 'New Valid Expiry Date',
                      value: _validUntil,
                      icon: Icons.event_available_outlined,
                      onChanged: (d) => setState(() => _validUntil = d),
                    ),
                    // Same field as the invoice number below, as on the web.
                    PanelTextField(
                      controller: _invoice,
                      label: 'Policy / Renewal Receipt No.',
                      hint: 'e.g. REN-9821389',
                      icon: Icons.tag_rounded,
                    ),
                  ],
                ),
              FormSection(
                title: 'Receipt & Notes',
                icon: Icons.attach_file_rounded,
                children: [
                  PanelTextField(
                    controller: _invoice,
                    label: 'Invoice / Receipt Number',
                    hint: 'e.g. BILL-98234',
                    icon: Icons.tag_rounded,
                  ),
                  FilePickField(
                    label: 'Upload Receipt / Bill Attachment',
                    multiple: false,
                    picked: _receipt,
                    existingUrls: _receipt.isEmpty && existingReceipt.isNotEmpty ? [existingReceipt] : const [],
                    onPicked: (f) => setState(() => _receipt = f),
                  ),
                  PanelTextField(
                    controller: _notes,
                    label: 'Remarks / Notes',
                    hint: 'Any specific breakdown parts replaced or payment comments...',
                    maxLines: 2,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
