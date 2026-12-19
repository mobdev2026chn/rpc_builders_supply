import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import 'module_kit.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// Vendor lifecycle actions shared by the list (web d5) and detail (web c4e)
// screens. Each returns true when the server accepted the change so the
// caller can refresh. The two web pages word their dialogs differently, so
// the flows take `fromDetail` to pick the detail page's texts.

String _err(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

/// Active ⇄ Inactive (inactive vendors drop out of Create RFQ / Dispatch pickers).
Future<bool> toggleVendorActive(BuildContext context, VendorRecord v) async {
  final goingInactive = v.status != 'inactive';
  final ok = await confirmAction(
    context,
    title: goingInactive ? 'Mark vendor Inactive?' : 'Mark vendor Active?',
    message: goingInactive
        ? 'Inactive vendors are hidden from Create RFQ and Dispatch vendor selection.'
        : 'The vendor will be available again in Create RFQ and Dispatch.',
    confirmLabel: goingInactive ? 'Mark Inactive' : 'Mark Active',
    destructive: goingInactive,
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => VendorRepository.of(context).updateStatus(v.id, goingInactive ? 'inactive' : 'active'),
    success: 'Vendor "${v.companyName}" is now ${goingInactive ? 'Inactive' : 'Active'}.',
  );
}

/// Approve a pending application (status → active). The list asks first; the
/// detail page's "Accept Application" acts straight away.
Future<bool> acceptApplication(BuildContext context, VendorRecord v, {bool fromDetail = false}) async {
  if (!fromDetail) {
    final ok = await confirmAction(
      context,
      title: 'Approve Vendor Application',
      message: 'Approve "${v.companyName}" to activate as an official vendor?',
      confirmLabel: 'Approve',
    );
    if (!ok || !context.mounted) return false;
  }
  return runAction(
    context,
    () => VendorRepository.of(context).updateStatus(v.id, 'active'),
    success: fromDetail
        ? 'Application for "${v.companyName}" accepted successfully!'
        : 'Application for "${v.companyName}" approved! Vendor is now active.',
  );
}

/// Decline a pending application (status → declined).
Future<bool> declineApplication(BuildContext context, VendorRecord v, {bool fromDetail = false}) async {
  if (!fromDetail) {
    final ok = await confirmAction(
      context,
      title: 'Decline Vendor Application',
      message: 'Are you sure you want to decline application for "${v.companyName}"?',
      confirmLabel: 'Decline',
      destructive: true,
    );
    if (!ok || !context.mounted) return false;
  }
  return runAction(
    context,
    () => VendorRepository.of(context).updateStatus(v.id, 'declined'),
    success: 'Application for "${v.companyName}" declined.',
  );
}

Future<bool> deleteVendorFlow(BuildContext context, VendorRecord v) async {
  final ok = await confirmAction(
    context,
    title: 'Delete Vendor',
    message: 'Are you sure you want to delete vendor "${v.companyName}"? It will be moved to Deleted History.',
    confirmLabel: 'Delete Vendor',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => VendorRepository.of(context).deleteVendor(v.id),
    success: 'Vendor "${v.companyName}" deleted. You can restore it from Deleted History.',
  );
}

Future<bool> blockVendorFlow(BuildContext context, VendorRecord v, {bool fromDetail = false}) async {
  final done = await showPanelSheet<bool>(
    context,
    title: fromDetail ? 'Block Vendor Account' : 'Block Vendor',
    builder: (_) => _BlockSheet(vendor: v, repo: VendorRepository.of(context), fromDetail: fromDetail),
  );
  return done == true;
}

Future<bool> unblockVendorFlow(BuildContext context, VendorRecord v, {bool fromDetail = false}) async {
  final done = await showPanelSheet<bool>(
    context,
    title: fromDetail ? 'Unblock Vendor' : 'Unblock Vendor & Restore Active Status',
    builder: (_) => _UnblockSheet(vendor: v, repo: VendorRepository.of(context), fromDetail: fromDetail),
  );
  return done == true;
}

/// "Record RPC Review" (rpc_employee rating). Pass [vendor] to rate one
/// vendor, or [choices] to let the user pick one.
Future<bool> rateVendorFlow(
  BuildContext context, {
  VendorRecord? vendor,
  List<VendorRecord> choices = const [],
}) async {
  final done = await showPanelSheet<bool>(
    context,
    title: vendor == null ? 'Record RPC Review' : 'Record RPC Review: ${vendor.companyName}',
    builder: (_) => _RateSheet(vendor: vendor, choices: choices, repo: VendorRepository.of(context)),
  );
  return done == true;
}

/// Block reasons on the vendor detail page (c4e); the list (d5) uses
/// [vendorBlockReasons].
const _detailBlockReasons = <(String, String)>[
  ('Quality Issues', 'Quality Issues / Substandard Materials'),
  ('Delivery Failures', 'Delivery Delay / Failure'),
  ('Repeated Complaints', 'Repeated Customer Complaints'),
  ('Commercial Misconduct', 'Commercial Misconduct / Overcharging'),
  ('Other', 'Other / Administrative'),
];

// ─── Sheets ──────────────────────────────────────────────────────────────────

class _SheetSubmit extends StatelessWidget {
  const _SheetSubmit({required this.label, required this.saving, required this.onPressed, this.color});
  final String label;
  final bool saving;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color ?? c.action,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: saving ? null : onPressed,
      child: saving
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : Text(label),
    );
  }
}

class _BlockSheet extends StatefulWidget {
  const _BlockSheet({required this.vendor, required this.repo, required this.fromDetail});
  final VendorRecord vendor;
  final VendorRepository repo;
  final bool fromDetail;

  @override
  State<_BlockSheet> createState() => _BlockSheetState();
}

class _BlockSheetState extends State<_BlockSheet> {
  // Both pages open the dialog on "Quality Issues" with empty remarks.
  String _reason = 'Quality Issues';
  final _remarks = TextEditingController();
  bool _saving = false;
  String? _error;

  List<(String, String)> get _reasons => widget.fromDetail ? _detailBlockReasons : vendorBlockReasons;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repo.block(widget.vendor.id, reason: _reason, remarks: _remarks.text);
      if (!mounted) return;
      final name = widget.vendor.companyName;
      showSnack(context, widget.fromDetail ? 'Vendor "$name" has been blocked.' : 'Vendor "$name" blocked.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final detail = widget.fromDetail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoticeBanner(
          icon: Icons.warning_amber_rounded,
          color: c.warning,
          title: 'Are you sure you want to block "${widget.vendor.companyName}"?',
          message: detail
              ? 'Blocked vendors are restricted from order dispatches and purchase allocations.'
              : 'Blocked vendors are restricted from order allocations and dispatch assignments.',
        ),
        const SizedBox(height: 12),
        if (_error != null) FormErrorBox(_error!),
        PanelDropdown<String>(
          label: detail ? 'Reason for Blocking' : 'Primary Reason',
          value: _reason,
          items: [for (final r in _reasons) r.$1],
          itemLabel: (k) => _reasons.firstWhere((r) => r.$1 == k, orElse: () => (k, k)).$2,
          onChanged: (v) => setState(() => _reason = v ?? _reason),
        ),
        const SizedBox(height: 12),
        PanelTextField(
          controller: _remarks,
          label: detail ? 'Remarks / Audit Note' : 'Remarks & Justification',
          maxLines: 3,
          hint: detail ? 'Internal record regarding this decision...' : 'Provide specific notes and incident details...',
        ),
        const SizedBox(height: 16),
        _SheetSubmit(label: 'Confirm Block', saving: _saving, onPressed: _submit, color: c.danger),
      ],
    );
  }
}

class _UnblockSheet extends StatefulWidget {
  const _UnblockSheet({required this.vendor, required this.repo, required this.fromDetail});
  final VendorRecord vendor;
  final VendorRepository repo;
  final bool fromDetail;

  @override
  State<_UnblockSheet> createState() => _UnblockSheetState();
}

class _UnblockSheetState extends State<_UnblockSheet> {
  final _action = TextEditingController();
  final _remarks = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _action.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final detail = widget.fromDetail;
    if (_action.text.trim().isEmpty || _remarks.text.trim().isEmpty) {
      setState(
        () => _error = detail
            ? 'Please fill in corrective action and review remarks.'
            : 'Please enter corrective action and review remarks.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // Both pages send newRating 4. The list sends managementApproval true;
      // the detail page omits it (the server requires it), so it is sent here too.
      await widget.repo.unblock(
        widget.vendor.id,
        correctiveAction: _action.text.trim(),
        reviewRemarks: _remarks.text.trim(),
        newRating: 4,
        managementApproval: true,
      );
      if (!mounted) return;
      final name = widget.vendor.companyName;
      showSnack(
        context,
        detail ? 'Vendor "$name" has been unblocked.' : 'Vendor "$name" unblocked successfully.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final detail = widget.fromDetail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) FormErrorBox(_error!),
        PanelTextField(
          controller: _action,
          label: 'Corrective Action Taken',
          required: true,
          maxLines: 2,
          hint: detail
              ? 'Vendor replaced damaged batch, updated QC process...'
              : 'e.g. Supplier audited quality batch, replaced defective stock...',
        ),
        const SizedBox(height: 12),
        PanelTextField(
          controller: _remarks,
          label: detail ? 'Review Remarks' : 'Management Review Remarks',
          required: true,
          maxLines: 2,
          hint: detail
              ? 'Inspection results confirming compliance...'
              : 'e.g. Approved by Procurement Head following inspection.',
        ),
        const SizedBox(height: 16),
        _SheetSubmit(
          label: detail ? 'Approve & Restore' : 'Approve Unblock',
          saving: _saving,
          onPressed: _submit,
          color: c.success,
        ),
      ],
    );
  }
}

class _RateSheet extends StatefulWidget {
  const _RateSheet({this.vendor, required this.choices, required this.repo});
  final VendorRecord? vendor;
  final List<VendorRecord> choices;
  final VendorRepository repo;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  final _comment = TextEditingController();
  late VendorRecord? _vendor = widget.vendor;
  // c4e sends every score, including deliveryService, which it never shows.
  final _scores = <String, int>{
    'rating': 5,
    'qualityOfMaterial': 5,
    'deliveryService': 5,
    'onTimeDelivery': 5,
    'communication': 5,
    'overallExperience': 5,
  };
  bool _saving = false;
  String? _error;

  static const _criteria = [
    ('qualityOfMaterial', 'Material Quality (1-5)'),
    ('onTimeDelivery', 'On-Time Delivery (1-5)'),
    ('communication', 'Communication (1-5)'),
    ('overallExperience', 'Overall Experience (1-5)'),
  ];

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickVendor() async {
    final options = widget.choices.where((v) => !v.isBlocked).toList();
    final r = await pickOne<VendorRecord>(
      context,
      title: 'Select vendor',
      options: options,
      label: (v) => v.companyName,
      subtitle: (v) => [v.code, v.district].where((s) => s.isNotEmpty).join(' • '),
      selected: _vendor,
    );
    if (r != null && r.value != null) setState(() => _vendor = r.value);
  }

  Future<void> _submit() async {
    if (_vendor == null) {
      setState(() => _error = 'Please select a vendor to rate.');
      return;
    }
    if (_comment.text.trim().isEmpty) {
      setState(() => _error = 'Please enter a review comment.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repo.rate(_vendor!.id, {..._scores, 'comment': _comment.text, 'ratingSource': 'rpc_employee'});
      if (!mounted) return;
      showSnack(context, 'Internal review recorded successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) FormErrorBox(_error!),
        if (widget.vendor == null) ...[
          PickerField(
            label: 'Vendor',
            required: true,
            icon: Icons.storefront_outlined,
            value: _vendor?.companyName ?? '',
            onTap: _pickVendor,
          ),
          const SizedBox(height: 12),
        ],
        StarInput(
          label: 'Overall Rating Score (1-5)',
          big: true,
          value: _scores['rating']!,
          onChanged: (v) => setState(() => _scores['rating'] = v),
        ),
        const Divider(height: 20),
        for (final (k, label) in _criteria)
          StarInput(label: label, value: _scores[k]!, onChanged: (v) => setState(() => _scores[k] = v)),
        const SizedBox(height: 12),
        PanelTextField(
          controller: _comment,
          label: 'Reviewer Comments / Findings',
          required: true,
          maxLines: 3,
          hint: 'e.g. Verified aggregate quality, batch dispatch promptness, GST compliance verified.',
        ),
        const SizedBox(height: 16),
        _SheetSubmit(label: 'Submit Review', saving: _saving, onPressed: _submit),
      ],
    );
  }
}
