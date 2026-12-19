import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../widgets/motion.dart';

/// /staff/vehicles/:id/edit — loads the vehicle when it was not passed in.
class VehicleEditLoader extends StatelessWidget {
  const VehicleEditLoader({super.key, required this.id, this.initial});
  final String id;
  final Vehicle? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return VehicleFormScreen(existing: initial);
    return AsyncBuilder<VehicleDetail>(
      load: () => VehiclesRepository.of(context).vehicle(id),
      frame: (child) => Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Vehicle')), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (_, d, _) => VehicleFormScreen(existing: d.vehicle),
    );
  }
}

const _textKeys = [
  'vehicleName',
  'vehicleNo',
  'brand',
  'model',
  'mileageKm',
  'ownerName',
  'location',
  'assignedDriver',
  'driverContact',
  'insuranceProvider',
  'insurancePolicyNo',
  'fcCertificateNo',
  'purchasedFrom',
  'purchasePrice',
  'invoiceNumber',
  'fastagId',
  'tollBalance',
  'tollBalanceMinAlert',
  'lastServiceKm',
  'nextServiceKm',
  'notes',
];

const _dateKeys = [
  'insuranceIssuedDate',
  'insuranceExpiryDate',
  'fcIssuedDate',
  'fcExpiryDate',
  'roadTaxExpiryDate',
  'pucExpiryDate',
  'purchaseDate',
];

/// Register / edit a vehicle (web: VehicleModal.jsx) — multipart POST / PUT.
class VehicleFormScreen extends StatefulWidget {
  const VehicleFormScreen({super.key, this.existing});
  final Vehicle? existing;

  @override
  State<VehicleFormScreen> createState() => _VehicleFormScreenState();
}

class _VehicleFormScreenState extends State<VehicleFormScreen> with SingleTickerProviderStateMixin {
  /// The web modal's four tabs, one form each (a tab is validated once it
  /// has been opened; the required fields are all on General Details).
  late final TabController _tabs = TabController(length: 4, vsync: this);
  final _forms = List.generate(4, (_) => GlobalKey<FormState>());
  final _t = <String, TextEditingController>{};
  final _dates = <String, DateTime?>{};
  String _type = 'Heavy Truck';
  String _fuel = 'Diesel';
  String _status = 'Active';
  final _files = <String, List<PickedUpload>>{
    'image': [],
    'rcDocument': [],
    'insuranceDocument': [],
    'fcDocument': [],
  };
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;

  static String _numText(Json raw, String key) {
    final n = numOrNull(raw, [key]);
    if (n == null) return '';
    return n % 1 == 0 ? n.toInt().toString() : n.toString();
  }

  @override
  void initState() {
    super.initState();
    final raw = widget.existing?.raw ?? const <String, dynamic>{};
    const numeric = {
      'mileageKm',
      'purchasePrice',
      'tollBalance',
      'tollBalanceMinAlert',
      'lastServiceKm',
      'nextServiceKm',
    };
    for (final k in _textKeys) {
      _t[k] = TextEditingController(text: numeric.contains(k) ? _numText(raw, k) : str(raw, [k]));
    }
    for (final k in _dateKeys) {
      _dates[k] = dateOrNull(raw, [k]);
    }
    final v = widget.existing;
    if (v != null) {
      // The stored value stays selected even when it is not one of the options.
      _type = str(raw, const ['vehicleType']);
      _fuel = str(raw, const ['fuelType']);
      _status = str(raw, const ['status']);
    } else {
      // The web modal's defaults for a new vehicle.
      _t['ownerName']!.text = 'RPC Builders Supply';
      _t['location']!.text = 'Main Yard / Site 1';
      _t['mileageKm']!.text = '0';
      _t['tollBalance']!.text = '0';
      _t['tollBalanceMinAlert']!.text = '500';
    }
  }

  static List<String> _options(List<String> base, String current) =>
      current.isEmpty || base.contains(current) ? base : [...base, current];

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in _t.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Like the web's saveVehicle: every filled field (create and edit alike),
  /// dates as ISO strings; empty values are left out, so they never clear.
  Map<String, dynamic> _payload() {
    String iso(DateTime d) => DateTime(d.year, d.month, d.day, 12).toUtc().toIso8601String();
    final out = <String, dynamic>{
      for (final k in _textKeys) k: _t[k]!.text.trim(),
      for (final k in _dateKeys)
        if (_dates[k] != null) k: iso(_dates[k]!),
      'vehicleType': _type,
      'fuelType': _fuel,
      'status': _status,
    };
    out.removeWhere((_, v) => v is String && v.isEmpty);
    return out;
  }

  Future<void> _save() async {
    // Validate every opened tab and show the first one with an error.
    int? invalid;
    for (final (i, key) in _forms.indexed) {
      final ok = key.currentState?.validate() ?? true;
      if (!ok) invalid ??= i;
    }
    if (invalid != null) {
      _tabs.animateTo(invalid);
      return;
    }
    final fields = _payload();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await VehiclesRepository.of(context).saveVehicle(
        id: widget.existing?.id,
        fields: fields,
        files: {
          for (final e in _files.entries)
            if (e.value.isNotEmpty) e.key: e.value,
        },
      );
      if (!mounted) return;
      showSnack(context, _editing ? 'Vehicle updated successfully' : 'Vehicle registered successfully');
      context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to save vehicle');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _text(
    String key,
    String label, {
    String? hint,
    bool required = false,
    IconData? icon,
    bool number = false,
    bool phone = false,
    int maxLines = 1,
    String? Function(String)? validator,
  }) => PanelTextField(
    controller: _t[key]!,
    label: label,
    hint: hint,
    required: required,
    icon: icon,
    maxLines: maxLines,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : phone
        ? TextInputType.phone
        : null,
    validator: validator ?? (number ? Validators.positive : null),
  );

  Widget _date(String key, String label) =>
      PanelDateField(label: label, value: _dates[key], onChanged: (d) => setState(() => _dates[key] = d));

  Widget _pair(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: 10),
      Expanded(child: b),
    ],
  );

  /// The web's left-aligned divider titles ("Insurance Details"…).
  Widget _sub(String title, {Color? color}) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      // The title wraps past 80% of the width; the line fills the rest.
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.8),
              child: Text(title, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color ?? c.action)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Divider(color: c.borderSubtle, height: 1)),
          ],
        ),
      ),
    );
  }

  /// One tab: its own form in a card, kept alive while switching tabs.
  Widget _tab(int index, List<Widget> fields) => _KeepAlive(
    child: Form(
      key: _forms[index],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          if (_error != null) FormErrorBanner(_error!),
          PanelCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, w) in fields.indexed) ...[if (i > 0) const SizedBox(height: 14), w],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _file(String key, String label, String existing, {bool imagesOnly = false}) => FilePickField(
    label: label,
    multiple: false,
    imagesOnly: imagesOnly,
    picked: _files[key]!,
    existingUrls: _files[key]!.isEmpty && existing.isNotEmpty ? [existing] : const [],
    onPicked: (f) => setState(() => _files[key] = f),
  );

  @override
  Widget build(BuildContext context) {
    final v = widget.existing;
    // The web route only checks the module (no submodule).
    return RequireAccess(
      module: ModuleKeys.vehicles,
      title: 'Vehicle',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Vehicle: ${v!.vehicleNo}' : 'Register New Vehicle')),
flexibleSpace: const AppBarSkyline(),
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              _TabLabel(Icons.local_shipping_outlined, 'General Details'),
              _TabLabel(Icons.verified_user_outlined, 'Insurance & FC Compliance'),
              _TabLabel(Icons.toll_outlined, 'Purchase & FASTag / Toll'),
              _TabLabel(Icons.folder_open_outlined, 'Documents & Attachments'),
            ],
          ),
        ),
        bottomNavigationBar: SubmitBar(
          label: _editing ? 'Update Vehicle' : 'Register Vehicle',
          loading: _saving,
          onPressed: _save,
          secondary: OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _saving ? null : () => context.pop(),
            child: const Text('Cancel'),
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _tab(0, [
              _text(
                'vehicleName',
                'Vehicle Name (Brand & Model)',
                hint: 'e.g. Tata Prima 2830.K Tipper',
                required: true,
              ),
              _text(
                'vehicleNo',
                'Vehicle Registration No.',
                hint: 'e.g. TN 37 CW 9821',
                required: true,
                icon: Icons.pin_outlined,
              ),
              _pair(
                _text('brand', 'Brand', hint: 'e.g. Tata / Ashok Leyland / Eicher'),
                _text('model', 'Model', hint: 'e.g. Signa 3523.TK'),
              ),
              PanelDropdown<String>(
                label: 'Vehicle Type',
                required: true,
                value: _type,
                items: _options(vehicleTypes, _type),
                onChanged: (x) => setState(() => _type = x ?? _type),
              ),
              _pair(
                PanelDropdown<String>(
                  label: 'Fuel Type',
                  required: true,
                  value: _fuel,
                  items: _options(fuelTypes, _fuel),
                  onChanged: (x) => setState(() => _fuel = x ?? _fuel),
                ),
                PanelDropdown<String>(
                  label: 'Status',
                  required: true,
                  value: _status,
                  items: _options(vehicleStatuses, _status),
                  onChanged: (x) => setState(() => _status = x ?? _status),
                ),
              ),
              _text(
                'mileageKm',
                'Mileage / Odometer (KM)',
                hint: 'e.g. 45200',
                required: true,
                number: true,
                icon: Icons.speed,
              ),
              _text(
                'ownerName',
                'Vehicle Owner Name',
                hint: 'e.g. RPC Builders Supply / Partner',
                required: true,
                icon: Icons.business_outlined,
              ),
              _text(
                'location',
                'Current Location / Site',
                hint: 'e.g. Quarry Site A / Central Depot',
                required: true,
                icon: Icons.place_outlined,
              ),
              _text(
                'assignedDriver',
                'Assigned Driver Name',
                hint: 'e.g. Ramesh Kumar',
                icon: Icons.person_outline_rounded,
              ),
              _text(
                'driverContact',
                'Driver Contact No.',
                hint: 'e.g. +91 98765 43210',
                phone: true,
                icon: RpcIcons.call,
              ),
            ]),
            _tab(1, [
              _sub('Insurance Details'),
              _text('insuranceProvider', 'Insurance Provider', hint: 'e.g. HDFC ERGO / ICICI Lombard / New India'),
              _text('insurancePolicyNo', 'Policy Number', hint: 'e.g. POL-982348123'),
              _date('insuranceIssuedDate', 'Insurance Issued Date'),
              _date('insuranceExpiryDate', 'Insurance Expiry Date'),
              _sub('Fitness Certificate (FC) Details'),
              _text('fcCertificateNo', 'FC Certificate Number', hint: 'e.g. FC-TN37-2025-09'),
              _date('fcIssuedDate', 'FC Issued Date'),
              _date('fcExpiryDate', 'FC Expiry Date'),
              _sub('Road Tax & Pollution (PUC)', color: const Color(0xFF64748B)),
              _date('roadTaxExpiryDate', 'Road Tax Expiry Date'),
              _date('pucExpiryDate', 'Pollution (PUC) Expiry Date'),
            ]),
            _tab(2, [
              _sub('Purchase Information'),
              _date('purchaseDate', 'Vehicle Purchased Date'),
              _text('purchasedFrom', 'Vehicle Purchased From', hint: 'e.g. Tata Motors Dealership / Vendor'),
              _text('purchasePrice', 'Purchase Price (₹)', hint: 'e.g. 3200000', number: true),
              _text('invoiceNumber', 'Purchase Invoice / Bill No.', hint: 'e.g. INV-2024-9841'),
              _sub('FASTag & Service Scheduling'),
              _text('fastagId', 'FASTag Account / Tag ID', hint: 'e.g. TAG-982348', icon: Icons.qr_code_2_rounded),
              _text(
                'tollBalance',
                'FASTag Balance (₹)',
                hint: 'e.g. 1500',
                number: true,
                validator: Validators.number,
              ),
              _text('tollBalanceMinAlert', 'Low Balance Alert Threshold (₹)', hint: 'e.g. 500', number: true),
              _text('lastServiceKm', 'Last Service Odometer (KM)', hint: 'e.g. 40000', number: true),
              _text('nextServiceKm', 'Next Service Target (KM)', hint: 'e.g. 50000', number: true),
            ]),
            _tab(3, [
              _file('image', 'Vehicle Photo', v?.image ?? '', imagesOnly: true),
              _file('rcDocument', 'RC Document (PDF/Image)', v?.rcDocument ?? ''),
              _file('insuranceDocument', 'Insurance Document (PDF/Image)', v?.insuranceDocument ?? ''),
              _file('fcDocument', 'FC Document (PDF/Image)', v?.fcDocument ?? ''),
              _text(
                'notes',
                'Additional Notes / Remarks',
                hint: 'Any specific details, warranty, tire specs, or driver guidelines...',
                maxLines: 3,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Icon + label tab, like the web modal's tab titles.
class _TabLabel extends StatelessWidget {
  const _TabLabel(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Tab(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(label)],
    ),
  );
}

/// Keeps a tab's form (and its validation) alive while another tab shows.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
