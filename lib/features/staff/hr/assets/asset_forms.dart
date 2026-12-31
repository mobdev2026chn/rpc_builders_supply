import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'assets_models.dart';
import 'assets_widgets.dart';

// The Assets page's modals as bottom sheets. Each sheet runs its own call and
// stays open on failure (the web modal does too); on success it shows the
// web's toast and pops `true` so the page reloads.

// ─── Shared bits ──────────────────────────────────────────────────────────────

/// Opens [form] in a panel sheet titled [title]; true when it saved.
Future<bool> showAssetFormSheet(BuildContext context, {required String title, required Widget form}) async {
  final saved = await showPanelSheet<bool>(context, title: title, builder: (_) => form);
  return saved == true;
}

/// Cancel + the primary (orange) submit button of every modal footer.
class _Footer extends StatelessWidget {
  const _Footer({required this.label, required this.saving, required this.onSubmit});
  final String label;
  final bool saving;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: saving ? null : onSubmit,
              style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(46)),
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : Text(
                      label,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: Colors.white),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Text input with the web rule's own required message.
Widget _input(
  TextEditingController controller,
  String label, {
  String? requiredMessage,
  String? hint,
  int maxLines = 1,
  bool number = false,
}) {
  return TextFormField(
    controller: controller,
    maxLines: maxLines,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : (maxLines > 1 ? TextInputType.multiline : null),
    inputFormatters: number ? amountInputFormatters : null,
    decoration: InputDecoration(
      labelText: requiredMessage != null ? '$label *' : label,
      hintText: hint,
      alignLabelWithHint: maxLines > 1,
    ),
    validator: (v) => requiredMessage != null && (v ?? '').trim().isEmpty ? requiredMessage : null,
  );
}

const _gap = SizedBox(height: 12);

Future<bool> _run(
  BuildContext context,
  Future<void> Function() call, {
  required String fallback,
  required void Function(bool) busy,
}) async {
  busy(true);
  try {
    await call();
    return true;
  } catch (e) {
    if (context.mounted) showWebError(context, e, fallback);
    return false;
  } finally {
    if (context.mounted) busy(false);
  }
}

// ─── Add / Edit Asset ─────────────────────────────────────────────────────────

class AssetFormSheet extends StatefulWidget {
  const AssetFormSheet({
    super.key,
    required this.repo,
    required this.record,
    required this.nextAssetId,
    required this.categories,
    required this.canAddCategory,
    required this.onAddCategory,
  });

  final HrRepository repo;
  final HrAsset? record;
  final String nextAssetId;
  final List<String> categories;
  final bool canAddCategory;
  final void Function(String category) onAddCategory;

  @override
  State<AssetFormSheet> createState() => _AssetFormSheetState();
}

class _AssetFormSheetState extends State<AssetFormSheet> {
  final _form = GlobalKey<FormState>();
  late final HrAsset? _r = widget.record;
  late final _name = TextEditingController(text: _r?.assetName ?? '');
  late final _brand = TextEditingController(text: _r?.brand ?? '');
  late final _model = TextEditingController(text: _r?.model ?? '');
  late final _serial = TextEditingController(text: _r?.serialNumber ?? '');
  late final _cost = TextEditingController(text: _r == null ? '' : amountText(_r.purchaseCost));
  late final _stock = TextEditingController(text: '${_r?.stockCount ?? 1}');
  late final _description = TextEditingController(text: _r?.description ?? '');
  late String? _category = _r == null || _r.assetCategory.isEmpty ? null : _r.assetCategory;
  late DateTime? _purchase = _r == null ? DateTime.now() : (dayOf(_r.purchaseDate) ?? DateTime.now());
  late DateTime? _warranty = _r == null ? null : dayOf(_r.warrantyExpiryDate);
  late String? _condition = _r == null ? 'New' : (_r.assetCondition.isEmpty ? null : _r.assetCondition);
  late String? _status = _r == null ? 'Available' : (_r.assetStatus.isEmpty ? null : _r.assetStatus);
  late String _image = _r?.assetImage ?? '';
  late final List<String> _categories = [...widget.categories];
  bool _saving = false;

  String get _assetId => _r?.assetId ?? widget.nextAssetId;

  @override
  void dispose() {
    for (final c in [_name, _brand, _model, _serial, _cost, _stock, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final payload = assetSavePayload(
      assetId: _assetId,
      assetName: _name.text,
      assetCategory: _category,
      brand: _brand.text,
      model: _model.text,
      serialNumber: _serial.text,
      purchaseDate: _purchase,
      purchaseCost: _cost.text,
      warrantyExpiryDate: _warranty,
      assetCondition: _condition,
      assetStatus: _status,
      stockCount: int.tryParse(_stock.text.trim()) ?? 1,
      imageName: _image,
      description: _description.text,
    );
    final ok = await _run(
      context,
      () => _r == null ? widget.repo.createHrAsset(payload) : widget.repo.updateHrAsset(_r.id, payload),
      fallback: 'Failed to save asset.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(context, _r == null ? 'Asset $_assetId added.' : 'Asset $_assetId updated.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReadOnlyField(label: 'Asset ID', value: _assetId, required: true),
          _gap,
          _input(_name, 'Asset Name', requiredMessage: 'Enter asset name', hint: 'e.g. Dell Latitude 5440'),
          _gap,
          SearchSelectField(
            label: 'Asset Category',
            title: 'Asset Category',
            hint: widget.canAddCategory ? 'Select or add category' : 'Select category',
            value: _category,
            options: [for (final c in _categories) (c, c)],
            required: true,
            requiredMessage: 'Select category',
            onChanged: (v) => setState(() => _category = v),
            onAdd: widget.canAddCategory
                ? (cat) {
                    if (!_categories.any((c) => c.toLowerCase() == cat.toLowerCase())) {
                      setState(() => _categories.add(cat));
                    }
                    widget.onAddCategory(cat);
                  }
                : null,
          ),
          _gap,
          _input(_brand, 'Brand', requiredMessage: 'Enter brand', hint: 'e.g. Dell, HP, Samsung'),
          _gap,
          _input(_model, 'Model', requiredMessage: 'Enter model', hint: 'e.g. Latitude 5440'),
          _gap,
          _input(_serial, 'Serial Number', requiredMessage: 'Enter serial number', hint: 'e.g. DL-5440-9821A'),
          _gap,
          PanelDateField(
            label: 'Purchase Date',
            value: _purchase,
            required: true,
            onChanged: (d) => setState(() => _purchase = d),
          ),
          _gap,
          _input(
            _cost,
            'Purchase Cost (₹)',
            requiredMessage: 'Please enter Purchase Cost (₹)',
            hint: '0',
            number: true,
          ),
          _gap,
          PanelDateField(label: 'Warranty Expiry', value: _warranty, onChanged: (d) => setState(() => _warranty = d)),
          _gap,
          PanelDropdown<String>(
            label: 'Asset Condition',
            value: _condition,
            items: assetConditions,
            required: true,
            onChanged: (v) => setState(() => _condition = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Asset Status',
            value: _status,
            items: assetStatuses,
            required: true,
            onChanged: (v) => setState(() => _status = v),
          ),
          _gap,
          TextFormField(
            controller: _stock,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: InputDecoration(
              labelText: 'Stock Count *',
              hintText: 'e.g. 10',
              helperText: _r != null && _r.allocatedCount > 0
                  ? 'Currently allocated: ${_r.allocatedCount}'
                  : 'Digits only (0-9)',
            ),
            validator: (v) {
              final raw = (v ?? '').trim();
              if (raw.isEmpty) return 'Enter stock count';
              final parsed = int.tryParse(raw);
              if (parsed == null) return 'Only numbers (0-9) are allowed';
              final minReq = _r != null ? _r.allocatedCount : 1;
              if (parsed < minReq) {
                return _r != null
                    ? 'Cannot be less than allocated count ($minReq)'
                    : 'Stock count must be at least 1';
              }
              return null;
            },
          ),
          _gap,
          SingleUploadField(
            label: 'Asset Image',
            buttonLabel: 'Upload Asset Image',
            fileName: _image,
            imagesOnly: true,
            onChanged: (n) => setState(() => _image = n),
          ),
          _gap,
          _input(_description, 'Description', hint: 'Asset specifications and notes...', maxLines: 2),
          const SizedBox(height: 14),
          _Footer(label: _r == null ? 'Save Asset' : 'Update Asset', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Accept & Allocate (asset request) ────────────────────────────────────────

class AcceptAllocateSheet extends StatefulWidget {
  const AcceptAllocateSheet({super.key, required this.repo, required this.request, required this.availableAssets});
  final HrRepository repo;
  final AssetRequestRow request;
  final List<HrAsset> availableAssets;

  @override
  State<AcceptAllocateSheet> createState() => _AcceptAllocateSheetState();
}

class _AcceptAllocateSheetState extends State<AcceptAllocateSheet> {
  final _form = GlobalKey<FormState>();
  late final _accessories = TextEditingController();
  late final _remarks = TextEditingController(
    text: widget.request.reason.isEmpty ? '' : 'Approved request: ${widget.request.reason}',
  );
  String? _assetId;
  String? _condition = 'Good';
  bool _saving = false;

  @override
  void dispose() {
    _accessories.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final r = widget.request;
    final ok = await _run(
      context,
      () => widget.repo.approveAndAllocateAssetRequest(
        r.id,
        approveAllocatePayload(
          assetId: _assetId!,
          conditionAtAllocation: _condition!,
          accessoriesProvided: _accessories.text,
          remarks: _remarks.text,
        ),
      ),
      fallback: 'Failed to approve & allocate asset request.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(context, 'Request ${r.requestCode} accepted and asset allocated.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoAlert(message: '${r.employeeName} (${r.employeeId}) requested: ${r.assetName}', description: r.reason),
          const SizedBox(height: 14),
          SearchSelectField(
            label: 'Select Available Asset to Allocate',
            title: 'Available assets',
            hint: 'Choose available asset from Asset Master',
            value: _assetId,
            required: true,
            requiredMessage: 'Select an available asset',
            options: [
              for (final a in widget.availableAssets)
                (
                  '${a.assetId} — ${a.assetName} (${a.serialNumber.isNotEmpty ? a.serialNumber : a.assetCategory} · Avail: ${a.availableCount}/${a.stockCount})',
                  a.assetId,
                ),
            ],
            onChanged: (v) => setState(() => _assetId = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Condition at Allocation',
            value: _condition,
            items: assetConditions,
            required: true,
            onChanged: (v) => setState(() => _condition = v),
          ),
          _gap,
          _input(_accessories, 'Accessories Provided', hint: 'e.g. Charger, Mouse, Bag'),
          _gap,
          _input(_remarks, 'Remarks', hint: 'Allocation notes...', maxLines: 2),
          const SizedBox(height: 14),
          _Footer(label: 'Accept & Allocate', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Verify Asset Return ──────────────────────────────────────────────────────

class VerifyReturnSheet extends StatefulWidget {
  const VerifyReturnSheet({super.key, required this.repo, required this.record, required this.initialStatus});
  final HrRepository repo;
  final AssetReturnRow record;
  final String initialStatus;

  @override
  State<VerifyReturnSheet> createState() => _VerifyReturnSheetState();
}

class _VerifyReturnSheetState extends State<VerifyReturnSheet> {
  final _form = GlobalKey<FormState>();
  final _remarks = TextEditingController();
  late String? _status = widget.initialStatus;
  late String? _condition = widget.record.returnCondition.isEmpty ? 'Good' : widget.record.returnCondition;
  bool _saving = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final r = widget.record;
    final status = _status!;
    final ok = await _run(
      context,
      () => widget.repo.verifyAssetReturn(
        r.id,
        verifyReturnPayload(status: status, condition: _condition!, remarks: _remarks.text),
      ),
      fallback: 'Failed to verify return.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(
      context,
      status == 'Verified' ? 'Return ${r.returnId} verified. Asset Master updated.' : 'Return ${r.returnId} rejected.',
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoAlert(
            message: '${r.employeeName} (${r.employeeId}) returned: ${r.assetName} (${r.assetId})',
            description:
                'Reason: ${r.returnReason.isEmpty ? '—' : r.returnReason} · '
                'Accessories: ${r.accessoriesReturned.isEmpty ? 'None' : r.accessoriesReturned}',
          ),
          const SizedBox(height: 14),
          PanelDropdown<String>(
            label: 'Verification Action',
            value: _status,
            items: [for (final v in verificationActions) v.$1],
            itemLabel: (v) => verificationActions.firstWhere((a) => a.$1 == v).$2,
            required: true,
            onChanged: (v) => setState(() => _status = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Return Condition',
            value: _condition,
            items: returnConditions,
            required: true,
            onChanged: (v) => setState(() => _condition = v),
          ),
          _gap,
          _input(_remarks, 'Verification Remarks', hint: 'Inspection / verification notes...', maxLines: 2),
          const SizedBox(height: 14),
          _Footer(label: 'Confirm Verification', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Report Asset Damage / Loss ───────────────────────────────────────────────

class ReportDamageSheet extends StatefulWidget {
  const ReportDamageSheet({
    super.key,
    required this.repo,
    required this.nextDamageId,
    required this.assets,
    required this.allocations,
    required this.employees,
    required this.userName,
  });

  final HrRepository repo;
  final String nextDamageId;
  final List<HrAsset> assets;
  final List<AssetAllocationRow> allocations;
  final List<Employee> employees;
  final String userName;

  @override
  State<ReportDamageSheet> createState() => _ReportDamageSheetState();
}

class _ReportDamageSheetState extends State<ReportDamageSheet> {
  final _form = GlobalKey<FormState>();
  late final _reportedBy = TextEditingController(text: widget.userName);
  final _description = TextEditingController();
  String? _assetId;
  String? _employeeId;
  String _employeeName = '';
  String _assetName = '';
  String _serial = '';
  String _allocationId = '';
  DateTime? _damageDate = DateTime.now();
  String? _damageType = 'Physical Damage';
  String? _condition = 'Damaged';
  String _evidence = '';
  bool _saving = false;

  @override
  void dispose() {
    _reportedBy.dispose();
    _description.dispose();
    super.dispose();
  }

  /// `handleDamageAssetSelect`: the asset's details and its active allocation.
  void _onAsset(String? id) {
    setState(() {
      _assetId = id;
      final asset = widget.assets.where((a) => a.assetId == id).firstOrNull;
      if (asset == null) return;
      final alc = widget.allocations.where((a) => a.assetId == id && a.status == 'Active').firstOrNull;
      _assetName = asset.assetName;
      _serial = asset.serialNumber;
      _allocationId = alc?.allocationId.isNotEmpty == true ? alc!.allocationId : 'N/A';
      if (alc != null && alc.employeeId.isNotEmpty) {
        _employeeId = alc.employeeId;
      }
      if (alc != null && alc.employeeName.isNotEmpty) {
        _employeeName = alc.employeeName;
      }
    });
  }

  /// `handleDamageEmployeeSelect`.
  void _onEmployee(String? id) {
    setState(() {
      _employeeId = id;
      final emp = widget.employees.where((e) => e.employeeId == id).firstOrNull;
      if (emp != null) _employeeName = assetEmployeeFullName(emp);
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await _run(
      context,
      () => widget.repo.createAssetDamage(
        damagePayload(
          assetId: _assetId!,
          employeeId: _employeeId!,
          damageType: _damageType!,
          damageDate: _damageDate,
          assetCondition: _condition!,
          description: _description.text,
        ),
      ),
      fallback: 'Failed to create damage report.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(context, 'Damage report created. Assess it before creating a fine.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReadOnlyField(label: 'Damage ID', value: widget.nextDamageId, required: true),
          _gap,
          SearchSelectField(
            label: 'Asset',
            title: 'Select asset',
            hint: 'Select asset',
            value: _assetId,
            required: true,
            requiredMessage: 'Select asset',
            options: [for (final a in widget.assets) ('${a.assetId} — ${a.assetName}', a.assetId)],
            onChanged: _onAsset,
          ),
          _gap,
          SearchSelectField(
            label: 'Employee',
            title: 'Select employee',
            hint: 'Select employee',
            value: _employeeId,
            required: true,
            requiredMessage: 'Select employee',
            options: [for (final e in widget.employees) (assetEmployeeLabel(e), e.employeeId)],
            onChanged: _onEmployee,
          ),
          _gap,
          ReadOnlyField(label: 'Employee Name', value: _employeeName),
          _gap,
          ReadOnlyField(label: 'Asset Name', value: _assetName),
          _gap,
          ReadOnlyField(label: 'Serial Number', value: _serial),
          _gap,
          ReadOnlyField(label: 'Allocation ID', value: _allocationId),
          _gap,
          PanelDateField(
            label: 'Damage Date',
            value: _damageDate,
            required: true,
            onChanged: (d) => setState(() => _damageDate = d),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Damage Type',
            value: _damageType,
            items: damageTypes,
            required: true,
            onChanged: (v) => setState(() => _damageType = v),
          ),
          _gap,
          PanelDropdown<String>(
            label: 'Asset Condition',
            value: _condition,
            items: assetConditions,
            required: true,
            onChanged: (v) => setState(() => _condition = v),
          ),
          _gap,
          _input(_reportedBy, 'Reported By', requiredMessage: 'Please enter Reported By'),
          _gap,
          SingleUploadField(
            label: 'Damage Evidence',
            buttonLabel: 'Upload Evidence',
            fileName: _evidence,
            onChanged: (n) => setState(() => _evidence = n),
          ),
          _gap,
          _input(
            _description,
            'Damage Description',
            requiredMessage: 'Describe damage',
            hint: 'Describe what happened...',
            maxLines: 2,
          ),
          const SizedBox(height: 14),
          _Footer(label: 'Submit Damage Report', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Assess Damage ────────────────────────────────────────────────────────────

class AssessDamageSheet extends StatefulWidget {
  const AssessDamageSheet({super.key, required this.repo, required this.record, required this.userName});
  final HrRepository repo;
  final DamageFineRow record;
  final String userName;

  @override
  State<AssessDamageSheet> createState() => _AssessDamageSheetState();
}

class _AssessDamageSheetState extends State<AssessDamageSheet> {
  final _form = GlobalKey<FormState>();
  late final DamageFineRow _r = widget.record;
  late final _repair = TextEditingController(text: amountText(_r.repairCost));
  late final _replacement = TextEditingController(text: amountText(_r.replacementCost));
  late final _estimate = TextEditingController(text: amountText(_r.estimatedRecoveryAmount));
  late final _assessedBy = TextEditingController(text: _r.assessedBy.isNotEmpty ? _r.assessedBy : widget.userName);
  late final _remarks = TextEditingController(text: _r.assessmentRemarks);
  late String? _responsibility = _r.employeeResponsibility.isNotEmpty
      ? _r.employeeResponsibility
      : 'Under Investigation';
  late DateTime? _date = dayOf(_r.assessmentDate) ?? DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_repair, _replacement, _estimate, _assessedBy, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await _run(
      context,
      () => widget.repo.assessAssetDamageFine(
        _r.id,
        assessmentPayload(
          repairCost: _repair.text,
          replacementCost: _replacement.text,
          estimatedRecoveryAmount: _estimate.text,
          responsibility: _responsibility!,
          remarks: _remarks.text,
        ),
      ),
      fallback: 'Failed to save damage assessment.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(context, 'Damage assessment saved for ${_r.damageId}.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _input(_repair, 'Repair Cost (₹)', requiredMessage: 'Please enter Repair Cost (₹)', number: true),
          _gap,
          _input(
            _replacement,
            'Replacement Cost (₹)',
            requiredMessage: 'Please enter Replacement Cost (₹)',
            number: true,
          ),
          _gap,
          _input(_estimate, 'Est. Recovery (₹)', requiredMessage: 'Please enter Est. Recovery (₹)', number: true),
          _gap,
          PanelDropdown<String>(
            label: 'Responsibility',
            value: _responsibility,
            items: employeeResponsibilities,
            required: true,
            onChanged: (v) => setState(() => _responsibility = v),
          ),
          _gap,
          _input(_assessedBy, 'Assessed By', requiredMessage: 'Please enter Assessed By'),
          _gap,
          PanelDateField(
            label: 'Assessment Date',
            value: _date,
            required: true,
            onChanged: (d) => setState(() => _date = d),
          ),
          _gap,
          _input(_remarks, 'Assessment Remarks', hint: 'Technical / HR assessment notes...', maxLines: 2),
          const SizedBox(height: 14),
          _Footer(label: 'Save Assessment', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Create Fine / Recovery Record ────────────────────────────────────────────

class CreateFineSheet extends StatefulWidget {
  const CreateFineSheet({super.key, required this.repo, required this.record, required this.nextFineId});
  final HrRepository repo;
  final DamageFineRow record;
  final String nextFineId;

  @override
  State<CreateFineSheet> createState() => _CreateFineSheetState();
}

class _CreateFineSheetState extends State<CreateFineSheet> {
  final _form = GlobalKey<FormState>();
  late final DamageFineRow _r = widget.record;
  late final _amount = TextEditingController(text: amountText(_r.estimatedRecoveryAmount));
  late final _monthly = TextEditingController(text: amountText(_r.estimatedRecoveryAmount));
  late final _reason = TextEditingController(text: '${_r.damageType} (${_r.damageId})');
  final _remarks = TextEditingController();
  String? _method = 'Salary Deduction';
  DateTime? _month = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_amount, _monthly, _reason, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    // `assessAssetDamageFine({id: values.damageId, …})` — the damage code.
    final ok = await _run(
      context,
      () => widget.repo.assessAssetDamageFine(
        _r.damageId,
        finePayload(
          approvedRecoveryAmount: _amount.text,
          currentMonthDeduction: _monthly.text,
          recoveryMethod: _method!,
          remarks: _remarks.text,
          fineReason: _reason.text,
        ),
      ),
      fallback: 'Failed to save fine.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    showSnack(context, 'Fine updated in Pending state for HR approval.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReadOnlyField(label: 'Fine ID', value: _r.fineId.isNotEmpty ? _r.fineId : widget.nextFineId, required: true),
          _gap,
          ReadOnlyField(label: 'Damage ID', value: _r.damageId, required: true),
          _gap,
          ReadOnlyField(label: 'Employee', value: _r.employeeName),
          _gap,
          ReadOnlyField(label: 'Asset Name', value: _r.assetName),
          _gap,
          PanelDropdown<String>(
            label: 'Recovery Method',
            value: _method,
            items: recoveryMethods,
            required: true,
            onChanged: (v) => setState(() => _method = v),
          ),
          _gap,
          _input(_amount, 'Recovery Amount (₹)', requiredMessage: 'Please enter Recovery Amount (₹)', number: true),
          _gap,
          _input(
            _monthly,
            'Monthly Deduction (₹)',
            requiredMessage: 'Please enter Monthly Deduction (₹)',
            number: true,
          ),
          _gap,
          MonthField(
            label: 'Payroll Month',
            value: _month,
            required: true,
            onChanged: (m) => setState(() => _month = m),
          ),
          _gap,
          _input(_reason, 'Fine Reason', requiredMessage: 'Please enter Fine Reason', maxLines: 2),
          _gap,
          _input(_remarks, 'Remarks', hint: 'Installment plan or notes...'),
          const SizedBox(height: 14),
          _Footer(label: 'Submit for Approval', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Record Recovery (installment) ────────────────────────────────────────────

class RecordRecoverySheet extends StatefulWidget {
  const RecordRecoverySheet({super.key, required this.repo, required this.record});
  final HrRepository repo;
  final DamageFineRow record;

  @override
  State<RecordRecoverySheet> createState() => _RecordRecoverySheetState();
}

class _RecordRecoverySheetState extends State<RecordRecoverySheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: amountText(defaultInstallment(widget.record)));
  DateTime? _month = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final r = widget.record;
    final amount = clampInstallment(jsNumber(_amount.text), r);
    final key = monthKey(_month ?? DateTime.now());
    Json res = const {};
    final ok = await _run(
      context,
      () async => res = await widget.repo.recordAssetSalaryDeduction(r.id, {'amount': amount, 'month': key}),
      fallback: 'Failed to record deduction recovery.',
      busy: (b) => setState(() => _saving = b),
    );
    if (!ok || !mounted) return;
    final status = str(objectFrom(res), const ['recoveryStatus'], 'Updated');
    showSnack(context, 'Recovered ${m1(amount)} for $key. Status: $status.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonthField(
            label: 'Payroll Month',
            value: _month,
            required: true,
            onChanged: (m) => setState(() => _month = m),
          ),
          _gap,
          _input(_amount, 'Deduction Amount (₹)', requiredMessage: 'Please enter Deduction Amount (₹)', number: true),
          const SizedBox(height: 14),
          _Footer(label: 'Record Deduction', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── Popconfirm ───────────────────────────────────────────────────────────────

/// antd Popconfirm: a title, an optional description, Cancel / OK.
Future<bool> popConfirm(BuildContext context, {required String title, String? description}) async {
  final c = context.panel;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
      ),
      content: description == null
          ? null
          : Text(description, style: AppFonts.panel(size: 14, height: 1.45, color: c.textSecondary)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
