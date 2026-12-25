import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/uploads.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'hr_settings_models.dart';
import 'hr_settings_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Payslip Template Tab & Live Preview (HrSettings.jsx + PayslipTemplatePreview.jsx)
// ═══════════════════════════════════════════════════════════════════════════

const _colorSwatches = [
  '#0b3b60',
  '#084c8d',
  '#1e293b',
  '#0f766e',
  '#7c2d12',
  '#ea580c',
  '#4338ca',
  '#be123c',
];

Color parseHexColor(String hex, Color fallback) {
  final cleaned = hex.trim().replaceFirst('#', '');
  if (cleaned.length == 6) {
    final val = int.tryParse('ff$cleaned', radix: 16);
    if (val != null) return Color(val);
  } else if (cleaned.length == 8) {
    final val = int.tryParse(cleaned, radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

class PayslipTemplateTab extends StatefulWidget {
  const PayslipTemplateTab({
    super.key,
    required this.initial,
    required this.canUpdate,
    required this.refreshing,
    required this.onRefresh,
    required this.onSaved,
  });

  final PayslipTemplateConfig initial;
  final bool canUpdate;
  final bool refreshing;
  final VoidCallback onRefresh;
  final ValueChanged<PayslipTemplateConfig> onSaved;

  @override
  State<PayslipTemplateTab> createState() => _PayslipTemplateTabState();
}

class _PayslipTemplateTabState extends State<PayslipTemplateTab> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _companyName = TextEditingController(text: widget.initial.companyName);
  late final TextEditingController _payslipTitle = TextEditingController(text: widget.initial.payslipTitle);
  late final TextEditingController _tagline = TextEditingController(text: widget.initial.tagline);
  late final TextEditingController _signatoryTitle = TextEditingController(text: widget.initial.signatoryTitle);
  late final TextEditingController _departmentEmail = TextEditingController(text: widget.initial.departmentEmail);
  late final TextEditingController _notes = TextEditingController(text: widget.initial.notes);

  late String _primaryColor = widget.initial.primaryColor;
  late String _accentColor = widget.initial.accentColor;
  late String _logoUrl = widget.initial.logoUrl;
  late String _signatureUrl = widget.initial.authorizedSignatureUrl;
  late bool _showAttendanceSummary = widget.initial.showAttendanceSummary;
  late bool _showBankDetails = widget.initial.showBankDetails;
  late bool _showAmountInWords = widget.initial.showAmountInWords;

  String? _uploadingField;
  bool _saving = false;

  @override
  void didUpdateWidget(covariant PayslipTemplateTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initial != widget.initial && _uploadingField == null && !_saving) {
      _applyConfig(widget.initial);
    }
  }

  void _applyConfig(PayslipTemplateConfig cfg) {
    _companyName.text = cfg.companyName;
    _payslipTitle.text = cfg.payslipTitle;
    _tagline.text = cfg.tagline;
    _signatoryTitle.text = cfg.signatoryTitle;
    _departmentEmail.text = cfg.departmentEmail;
    _notes.text = cfg.notes;
    _primaryColor = cfg.primaryColor;
    _accentColor = cfg.accentColor;
    _logoUrl = cfg.logoUrl;
    _signatureUrl = cfg.authorizedSignatureUrl;
    _showAttendanceSummary = cfg.showAttendanceSummary;
    _showBankDetails = cfg.showBankDetails;
    _showAmountInWords = cfg.showAmountInWords;
  }

  @override
  void dispose() {
    for (final c in [_companyName, _payslipTitle, _tagline, _signatoryTitle, _departmentEmail, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  PayslipTemplateConfig _currentConfig() => PayslipTemplateConfig(
    companyName: _companyName.text.trim(),
    payslipTitle: _payslipTitle.text.trim(),
    tagline: _tagline.text.trim(),
    logoUrl: _logoUrl,
    authorizedSignatureUrl: _signatureUrl,
    signatoryTitle: _signatoryTitle.text.trim(),
    departmentEmail: _departmentEmail.text.trim(),
    primaryColor: _primaryColor,
    accentColor: _accentColor,
    showAttendanceSummary: _showAttendanceSummary,
    showAmountInWords: _showAmountInWords,
    showBankDetails: _showBankDetails,
    notes: _notes.text,
  );

  Future<void> _uploadAsset(String fieldName) async {
    if (!widget.canUpdate || _uploadingField != null) return;
    bool? camera;
    await showActionsSheet(
      context,
      title: fieldName == 'logoUrl' ? 'Company Logo' : 'Authorized Signature',
      actions: [
        SheetAction(Icons.photo_library_outlined, 'Gallery', () => camera = false),
        SheetAction(Icons.photo_camera_outlined, 'Camera', () => camera = true),
      ],
    );
    if (camera == null || !mounted) return;

    List<PickedUpload> files;
    try {
      files = await pickImages(camera: camera!);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open image picker: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;

    final file = files.first;
    final bytesLen = await file.length();
    if (!mounted) return;
    if (bytesLen > 2 * 1024 * 1024) {
      showSnack(context, 'Image must be smaller than 2 MB.');
      return;
    }

    setState(() => _uploadingField = fieldName);
    try {
      final uploaded = await HrRepository.of(context).uploadPayslipAsset(file);
      if (!mounted) return;
      final url = '${uploaded['url'] ?? ''}'.trim();
      if (url.isEmpty) {
        showSnack(context, 'Upload succeeded but no URL returned.');
      } else {
        setState(() {
          if (fieldName == 'logoUrl') {
            _logoUrl = url;
          } else {
            _signatureUrl = url;
          }
        });
        showSnack(context, 'Image uploaded to S3 successfully.');
      }
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to upload image.');
    } finally {
      if (mounted) setState(() => _uploadingField = null);
    }
  }

  Future<void> _pickColor({required String title, required String current, required ValueChanged<String> onPicked}) async {
    final hexController = TextEditingController(text: current);
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final preview = parseHexColor(hexController.text, const Color(0xFF0B3B60));
          return AlertDialog(
            title: Text(title, style: AppFonts.panel(size: 16, weight: FontWeight.w700)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final hex in _colorSwatches)
                      InkWell(
                        onTap: () => setDialog(() => hexController.text = hex),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: parseHexColor(hex, Colors.blueGrey),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: hexController.text.toLowerCase() == hex.toLowerCase()
                                  ? Colors.black
                                  : Colors.black12,
                              width: hexController.text.toLowerCase() == hex.toLowerCase() ? 2.5 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: hexController,
                  onChanged: (_) => setDialog(() {}),
                  decoration: InputDecoration(
                    labelText: 'Hex Color',
                    hintText: '#0b3b60',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(10),
                      child: CircleAvatar(radius: 10, backgroundColor: preview),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(hexController.text.trim()),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    hexController.dispose();
    if (selected != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(selected) && mounted) {
      setState(() => onPicked(selected));
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!widget.canUpdate || _saving) return;
    if (!_form.currentState!.validate()) return;
    final cfg = _currentConfig();
    setState(() => _saving = true);
    try {
      await HrRepository.of(context).updatePayslipTemplate(cfg.toJson());
      if (!mounted) return;
      widget.onSaved(cfg);
      showSnack(context, 'Payslip template saved and applied.');
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save payslip template.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openPreview() async {
    await showPanelSheet<void>(
      context,
      title: 'Payslip Template Live Preview',
      builder: (_) => PayslipPreviewSheet(config: _currentConfig()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final enabled = widget.canUpdate && !_saving;
    return RefreshIndicator(
      onRefresh: () async => widget.onRefresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payslip Settings & Template Configuration',
                  style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.refreshing ? null : widget.onRefresh,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Refresh'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openPreview,
                      icon: const Icon(Icons.visibility_outlined, size: 17),
                      label: const Text('Live Preview'),
                    ),
                    if (widget.canUpdate)
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                        icon: _saving
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Form(
            key: _form,
            child: Column(
              children: [
                PanelCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionTitle(icon: Icons.verified_user_outlined, title: 'Company & Payslip Branding'),
                      const SizedBox(height: 12),
                      FieldPair(
                        SettingsTextField(
                          controller: _companyName,
                          label: 'Company Name (Header Title)',
                          hint: 'e.g. RPC BUILDERS SUPPLY',
                          requiredMessage: 'Company name is required',
                          enabled: enabled,
                        ),
                        SettingsTextField(
                          controller: _payslipTitle,
                          label: 'Payslip Title',
                          hint: 'e.g. SALARY PAYSLIP',
                          requiredMessage: 'Payslip title is required',
                          enabled: enabled,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SettingsTextField(
                        controller: _tagline,
                        label: 'Tagline / Business Subtitle',
                        hint: 'e.g. Premium Quality | Accurate Quantity | Trusted Supply',
                        enabled: enabled,
                      ),
                      const SizedBox(height: 12),
                      FieldPair(
                        _ColorTile(
                          label: 'Header Primary Color',
                          hex: _primaryColor,
                          onTap: enabled
                              ? () => _pickColor(
                                  title: 'Header Primary Color',
                                  current: _primaryColor,
                                  onPicked: (v) => _primaryColor = v,
                                )
                              : null,
                        ),
                        _ColorTile(
                          label: 'Header Accent Color',
                          hex: _accentColor,
                          onTap: enabled
                              ? () => _pickColor(
                                  title: 'Header Accent Color',
                                  current: _accentColor,
                                  onPicked: (v) => _accentColor = v,
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _AssetUploadBlock(
                        label: 'Company Logo (S3 Upload)',
                        helper: 'Leave blank to use default company logo. Uploaded image appears on generated Payslip PDFs.',
                        imageUrl: _logoUrl,
                        emptyButtonLabel: 'Upload Logo Image',
                        changeButtonLabel: 'Change Logo Image',
                        removeButtonLabel: 'Remove Logo',
                        uploading: _uploadingField == 'logoUrl',
                        enabled: enabled,
                        onUpload: () => _uploadAsset('logoUrl'),
                        onRemove: () => setState(() => _logoUrl = ''),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                PanelCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionTitle(icon: Icons.tune_rounded, title: 'Signatory & Section Visibility'),
                      const SizedBox(height: 12),
                      SettingsTextField(
                        controller: _signatoryTitle,
                        label: 'Authorized Signatory Title',
                        hint: 'Authorized Signatory',
                        enabled: enabled,
                      ),
                      const SizedBox(height: 12),
                      SettingsTextField(
                        controller: _departmentEmail,
                        label: 'Department & Contact Footer Line',
                        hint: 'HR & Payroll Department | info@rpcbuildersupply.in',
                        enabled: enabled,
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Show Attendance', style: AppFonts.panel(size: 13.5, weight: FontWeight.w600)),
                        value: _showAttendanceSummary,
                        onChanged: enabled ? (v) => setState(() => _showAttendanceSummary = v) : null,
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Show Bank A/C', style: AppFonts.panel(size: 13.5, weight: FontWeight.w600)),
                        value: _showBankDetails,
                        onChanged: enabled ? (v) => setState(() => _showBankDetails = v) : null,
                      ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Show Amount Words', style: AppFonts.panel(size: 13.5, weight: FontWeight.w600)),
                        value: _showAmountInWords,
                        onChanged: enabled ? (v) => setState(() => _showAmountInWords = v) : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                PanelCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionTitle(
                        icon: Icons.description_outlined,
                        title: 'Authorized Signature & Notes / Declaration',
                      ),
                      const SizedBox(height: 12),
                      _AssetUploadBlock(
                        label: 'Authorized Signature Image (S3 Upload)',
                        helper: 'Uploaded signature image appears above Authorized Signatory on generated Payslip PDFs.',
                        imageUrl: _signatureUrl,
                        emptyButtonLabel: 'Upload Signature Image',
                        changeButtonLabel: 'Change Signature Image',
                        removeButtonLabel: 'Remove Signature',
                        uploading: _uploadingField == 'authorizedSignatureUrl',
                        enabled: enabled,
                        onUpload: () => _uploadAsset('authorizedSignatureUrl'),
                        onRemove: () => setState(() => _signatureUrl = ''),
                      ),
                      const SizedBox(height: 14),
                      SettingsTextField(
                        controller: _notes,
                        label: 'Notes & Declaration (Enter each note on a separate line)',
                        hint: '1. This is a computer-generated salary payslip and does not require a physical signature.',
                        maxLines: 4,
                        enabled: enabled,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Icon(icon, size: 19, color: c.action),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
        ),
      ],
    );
  }
}

class _ColorTile extends StatelessWidget {
  const _ColorTile({required this.label, required this.hex, this.onTap});
  final String label;
  final String hex;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final swatch = parseHexColor(hex, const Color(0xFF0B3B60));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, isDense: true),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.borderCard),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(hex.toUpperCase(), style: AppFonts.mono(size: 12.5, color: c.textPrimary)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssetUploadBlock extends StatelessWidget {
  const _AssetUploadBlock({
    required this.label,
    required this.helper,
    required this.imageUrl,
    required this.emptyButtonLabel,
    required this.changeButtonLabel,
    required this.removeButtonLabel,
    required this.uploading,
    required this.enabled,
    required this.onUpload,
    required this.onRemove,
  });

  final String label;
  final String helper;
  final String imageUrl;
  final String emptyButtonLabel;
  final String changeButtonLabel;
  final String removeButtonLabel;
  final bool uploading;
  final bool enabled;
  final VoidCallback onUpload;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        const SizedBox(height: 3),
        Text(helper, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: enabled && !uploading ? onUpload : null,
              icon: uploading
                  ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.upload_rounded, size: 17),
              label: Text(imageUrl.isNotEmpty ? changeButtonLabel : emptyButtonLabel),
            ),
            if (imageUrl.isNotEmpty)
              OutlinedButton.icon(
                onPressed: enabled ? onRemove : null,
                style: OutlinedButton.styleFrom(foregroundColor: c.danger, side: BorderSide(color: c.danger)),
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: Text(removeButtonLabel),
              ),
          ],
        ),
        if (imageUrl.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.borderCard),
            ),
            child: Image.network(
              imageUrl,
              height: 56,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Text('Preview unavailable', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ),
          ),
        ],
      ],
    );
  }
}

/// Faithful Flutter render of `PayslipTemplatePreview.jsx`.
class PayslipPreviewSheet extends StatelessWidget {
  const PayslipPreviewSheet({super.key, required this.config});
  final PayslipTemplateConfig config;

  @override
  Widget build(BuildContext context) {
    final primary = parseHexColor(config.primaryColor, const Color(0xFF0B3B60));
    final accent = parseHexColor(config.accentColor, const Color(0xFF084C8D));
    final noteLines = config.notes.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    Widget kvRow(String k, String v, {bool strong = true}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: AppFonts.panel(size: 11.5, color: const Color(0xFF64748B))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              v,
              textAlign: TextAlign.right,
              style: AppFonts.panel(
                size: 11.5,
                weight: strong ? FontWeight.w700 : FontWeight.w500,
                color: const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );

    Widget moneyRow(String k, String v, {Color? valueColor}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(k, style: AppFonts.panel(size: 11.5, color: const Color(0xFF475569)))),
          Text(v, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: valueColor ?? const Color(0xFF0F172A))),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Pill('Sample Render', color: tagOrange, dense: true),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: LinearGradient(colors: [primary, accent])),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                          child: config.logoUrl.isNotEmpty
                              ? Image.network(
                                  config.logoUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Icon(Icons.apartment_rounded, color: primary),
                                )
                              : Icon(Icons.apartment_rounded, color: primary),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                config.payslipTitle.isEmpty ? 'SALARY PAYSLIP' : config.payslipTitle,
                                style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: Colors.white),
                              ),
                              Text(
                                config.companyName.isEmpty ? 'RPC BUILDERS SUPPLY' : config.companyName,
                                style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: const Color(0xFFDBEAFE)),
                              ),
                              if (config.tagline.isNotEmpty)
                                Text(config.tagline, style: AppFonts.panel(size: 10, color: const Color(0xFFBFDBFE))),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PAYSLIP NO · PS-2026-001', style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: Colors.white)),
                            Text('Pay Period: December 2026', style: AppFonts.panel(size: 10.5, color: const Color(0xFFDBEAFE))),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(4)),
                          child: Text('PAID', style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('EMPLOYEE DETAILS', style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: accent)),
                          const SizedBox(height: 6),
                          kvRow('Name', 'Karthikeyan Subramanian'),
                          kvRow('Employee ID', 'EMP-001'),
                          kvRow('Designation', 'Sales Executive'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PAYMENT & ATTENDANCE', style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: accent)),
                          const SizedBox(height: 6),
                          kvRow('Payment Mode', 'Bank Transfer'),
                          if (config.showBankDetails) kvRow('Bank A/C', 'HDFC Bank (XXXX1122)'),
                          if (config.showAttendanceSummary) kvRow('Attendance', '25/26 Days (Paid Leave: 1)'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Container(
                            color: primary,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            child: Row(
                              children: [
                                Expanded(child: Text('EARNINGS', style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: Colors.white))),
                                Expanded(child: Text('DEDUCTIONS', style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: Colors.white))),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    children: [
                                      moneyRow('Basic Salary', 'Rs. 26,000.00'),
                                      moneyRow('Allowances', 'Rs. 16,000.00'),
                                      moneyRow('Incentives', 'Rs. 6,500.00'),
                                      moneyRow('Bonus & OT', 'Rs. 2,000.00'),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    children: [
                                      moneyRow('PF', 'Rs. 1,800.00'),
                                      moneyRow('ESI / TDS', 'Rs. 0.00'),
                                      moneyRow('Advance / Fines', 'Rs. 0.00'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            color: const Color(0xFFF1F5F9),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            child: Row(
                              children: [
                                Expanded(child: moneyRow('Total Earnings', 'Rs. 50,500.00')),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: moneyRow(
                                    'Total Deductions',
                                    'Rs. 1,800.00',
                                    valueColor: const Color(0xFFDC2626),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('NET SALARY PAYABLE', style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: const Color(0xFFDBEAFE))),
                          Text('Rs. 48,700.00', style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: Colors.white)),
                        ],
                      ),
                    ),
                    if (config.showAmountInWords) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          'Amount in Words: Forty Eight Thousand Seven Hundred Rupees Only',
                          style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: accent),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: Color(0xFFE2E8F0)),
                    const SizedBox(height: 10),
                    Text('Notes & Declaration', style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: const Color(0xFF0F172A))),
                    const SizedBox(height: 3),
                    for (final line in noteLines)
                      Text(line, style: AppFonts.panel(size: 10.5, height: 1.45, color: const Color(0xFF475569))),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'For ${config.companyName.isEmpty ? 'RPC BUILDERS SUPPLY' : config.companyName}',
                            style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: accent),
                          ),
                          if (config.authorizedSignatureUrl.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Image.network(
                                config.authorizedSignatureUrl,
                                height: 36,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const SizedBox(height: 24),
                              ),
                            )
                          else
                            const SizedBox(height: 24),
                          Text(
                            config.signatoryTitle.isEmpty ? 'Authorized Signatory' : config.signatoryTitle,
                            style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: const Color(0xFF0F172A)),
                          ),
                          if (config.departmentEmail.isNotEmpty)
                            Text(config.departmentEmail, style: AppFonts.panel(size: 10, color: const Color(0xFF64748B))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 5, color: primary),
            ],
          ),
        ),
      ],
    );
  }
}
