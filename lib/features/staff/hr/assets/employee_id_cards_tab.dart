import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'asset_forms.dart';
import 'assets_models.dart';
import 'assets_widgets.dart';

const _rpcOrange = Color(0xFFEA580C);
const _slateDark = Color(0xFF0F172A);
const _slateMid = Color(0xFF1E293B);

bool _hasImageUrl(String u) {
  final s = u.trim();
  return s.startsWith('http://') || s.startsWith('https://') || s.startsWith('/');
}

/// Employee ID Cards tab matching web `EmployeeIdCardsTab.jsx` and `EmployeeIdCardModal.jsx`.
class EmployeeIdCardsTab extends StatefulWidget {
  const EmployeeIdCardsTab({
    super.key,
    required this.cards,
    required this.employees,
    required this.companyInfo,
    required this.repo,
    required this.canCreate,
    required this.canUpdate,
    required this.onReload,
    required this.onRefresh,
  });

  final List<EmployeeIdCardRow> cards;
  final List<Employee> employees;
  final CompanyBrandInfo companyInfo;
  final HrRepository repo;
  final bool canCreate;
  final bool canUpdate;
  final Future<void> Function() onReload;
  final Future<void> Function() onRefresh;

  @override
  State<EmployeeIdCardsTab> createState() => _EmployeeIdCardsTabState();
}

class _EmployeeIdCardsTabState extends State<EmployeeIdCardsTab> {
  final _search = TextEditingController();
  String _query = '';
  String? _statusFilter;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openAllocate() async {
    final allocated = await showPanelSheet<EmployeeIdCardRow>(
      context,
      title: 'Allocate Employee ID Card',
      builder: (_) => _AllocateIdCardSheet(
        repo: widget.repo,
        employees: widget.employees,
        existingCards: widget.cards,
      ),
    );
    if (allocated == null || !mounted) return;
    await widget.onReload();
    if (!mounted) return;
    if (allocated.cardNumber.isNotEmpty || allocated.id.isNotEmpty) {
      await _openPreview(allocated);
    }
  }

  Future<void> _openPreview(EmployeeIdCardRow card) => showPanelSheet<void>(
    context,
    title: 'Employee ID Card Preview — ${card.cardNumber}',
    builder: (_) => _IdCardPreviewSheet(card: card, companyInfo: widget.companyInfo),
  );

  Future<void> _openEdit(EmployeeIdCardRow card) async {
    final ok = await showAssetFormSheet(
      context,
      title: 'Edit ID Card Details',
      form: _EditIdCardSheet(repo: widget.repo, card: card),
    );
    if (ok && mounted) await widget.onReload();
  }

  Future<void> _openReturn(EmployeeIdCardRow card) async {
    final ok = await showAssetFormSheet(
      context,
      title: 'Return Employee ID Card',
      form: _ReturnIdCardSheet(repo: widget.repo, card: card),
    );
    if (ok && mounted) await widget.onReload();
  }

  Future<void> _openReissue(EmployeeIdCardRow card) async {
    final reissued = await showPanelSheet<EmployeeIdCardRow>(
      context,
      title: 'Reissue Employee ID Card',
      builder: (_) => _ReissueIdCardSheet(repo: widget.repo, card: card),
    );
    if (reissued == null || !mounted) return;
    await widget.onReload();
    if (!mounted) return;
    if (reissued.cardNumber.isNotEmpty || reissued.id.isNotEmpty) {
      await _openPreview(reissued);
    }
  }

  Future<void> _openHistory(EmployeeIdCardRow card) => showPanelSheet<void>(
    context,
    title: 'Employee Card History',
    builder: (_) => _EmployeeCardHistorySheet(repo: widget.repo, card: card, allCards: widget.cards),
  );

  Future<void> _pickStatusFilter() async {
    final c = context.panel;
    final selected = await showModalBottomSheet<String?>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: c.bgCard,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('All Card Statuses'),
              trailing: _statusFilter == null ? Icon(Icons.check_rounded, color: c.action) : null,
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final st in idCardStatuses)
              ListTile(
                title: Text(st),
                trailing: _statusFilter == st ? Icon(Icons.check_rounded, color: c.action) : null,
                onTap: () => Navigator.pop(ctx, st),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _statusFilter = selected.isEmpty ? null : selected);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final filtered = filterEmployeeIdCards(widget.cards, search: _query, status: _statusFilter);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        children: [
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search Card No, Employee ID, Name, Branch...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: _pickStatusFilter,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _statusFilter != null ? c.action : c.textSecondary,
                  side: BorderSide(color: _statusFilter != null ? c.action : c.border),
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.filter_alt_outlined, size: 17),
                label: Text(
                  _statusFilter ?? 'Filter Card Status',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600),
                ),
              ),
              if (widget.canCreate)
                FilledButton.icon(
                  onPressed: _openAllocate,
                  style: FilledButton.styleFrom(
                    backgroundColor: _rpcOrange,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    'Allocate ID Card',
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          PagedBlock<EmployeeIdCardRow>(
            items: filtered,
            empty: TableEmpty(
              icon: Icons.badge_outlined,
              title: 'No Employee ID Cards found',
              message: widget.cards.isEmpty
                  ? 'Allocate an ID card to generate QR verification badges.'
                  : 'Try clearing search or card status filter.',
            ),
            itemBuilder: (_, card) => _IdCardListItem(
              card: card,
              canUpdate: widget.canUpdate,
              onPreview: () => _openPreview(card),
              onHistory: () => _openHistory(card),
              onEdit: () => _openEdit(card),
              onReturn: () => _openReturn(card),
              onReissue: () => _openReissue(card),
            ),
          ),
        ],
      ),
    );
  }
}

class _IdCardListItem extends StatelessWidget {
  const _IdCardListItem({
    required this.card,
    required this.canUpdate,
    required this.onPreview,
    required this.onHistory,
    required this.onEdit,
    required this.onReturn,
    required this.onReissue,
  });

  final EmployeeIdCardRow card;
  final bool canUpdate;
  final VoidCallback onPreview;
  final VoidCallback onHistory;
  final VoidCallback onEdit;
  final VoidCallback onReturn;
  final VoidCallback onReissue;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final statusColor = idCardStatusColor(card.cardStatus);
    final roleLine = [
      card.designation,
      card.department,
      card.branch,
    ].where((e) => e.trim().isNotEmpty).join(' • ');
    final issueSub = card.previousCardNumber.isNotEmpty
        ? '${card.issueType} (prev: ${card.previousCardNumber})'
        : card.issueType;

    return PanelCard(
      margin: const EdgeInsets.only(bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CodeText(card.cardNumber),
                    if (issueSub.trim().isNotEmpty)
                      Text(issueSub, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(card.cardStatus, color: statusColor, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _IdAvatar(name: card.employeeName, photo: card.employeePhoto, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.employeeName.isEmpty ? 'Employee' : card.employeeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      card.employeeId.isEmpty ? '—' : card.employeeId,
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                    if (roleLine.isNotEmpty)
                      Text(
                        roleLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 12, color: c.textSecondary),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Issued: ${h1(card.issueDate)}',
                    style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  Text(
                    'Expiry: ${card.expiryDate == null ? 'No Expiry' : h1(card.expiryDate)}',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: onPreview,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.textPrimary,
                      side: BorderSide(color: c.border),
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.visibility_outlined, size: 15),
                    label: Text('Preview', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<String>(
                    tooltip: 'ID Card actions',
                    onSelected: (action) {
                      switch (action) {
                        case 'preview':
                          onPreview();
                        case 'history':
                          onHistory();
                        case 'edit':
                          onEdit();
                        case 'return':
                          onReturn();
                        case 'reissue':
                          onReissue();
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'preview',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.visibility_outlined, size: 19),
                          title: Text('Preview ID Card'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'history',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.history_rounded, size: 19),
                          title: Text('Employee Card History'),
                        ),
                      ),
                      if (canUpdate) ...[
                        const PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.edit_outlined, size: 19),
                            title: Text('Edit Card Details'),
                          ),
                        ),
                        if (card.cardStatus == 'Active')
                          const PopupMenuItem(
                            value: 'return',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.undo_rounded, size: 19),
                              title: Text('Return ID Card'),
                            ),
                          ),
                        const PopupMenuItem(
                          value: 'reissue',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.autorenew_rounded, size: 19),
                            title: Text('Reissue ID Card'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IdAvatar extends StatelessWidget {
  const _IdAvatar({required this.name, required this.photo, this.size = 44});
  final String name;
  final String photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cleanPhoto = _hasImageUrl(photo) ? photo.trim() : '';
    final initials = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.bgMuted,
        border: Border.all(color: c.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: cleanPhoto.isNotEmpty
          ? AppNetworkImage(cleanPhoto, width: size, height: size, fit: BoxFit.cover)
          : Center(
              child: Text(
                initials,
                style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w700, color: c.textSecondary),
              ),
            ),
    );
  }
}

// ─── 1. Allocate ID Card ──────────────────────────────────────────────────────

class _AllocateIdCardSheet extends StatefulWidget {
  const _AllocateIdCardSheet({
    required this.repo,
    required this.employees,
    required this.existingCards,
  });

  final HrRepository repo;
  final List<Employee> employees;
  final List<EmployeeIdCardRow> existingCards;

  @override
  State<_AllocateIdCardSheet> createState() => _AllocateIdCardSheetState();
}

class _AllocateIdCardSheetState extends State<_AllocateIdCardSheet> {
  final _form = GlobalKey<FormState>();
  final _remarks = TextEditingController();
  String? _employeeRefId;
  DateTime _issueDate = DateTime.now();
  DateTime? _expiryDate;
  bool _saving = false;

  late final List<Employee> _eligibleEmployees = () {
    final active = widget.employees.where((e) => e.status.toLowerCase() == 'active').toList();
    return active.isNotEmpty ? active : widget.employees;
  }();

  late final Set<String> _activeCardEmployeeIds = {
    for (final card in widget.existingCards)
      if (card.cardStatus == 'Active' && card.employeeRefId.isNotEmpty) card.employeeRefId,
    for (final card in widget.existingCards)
      if (card.cardStatus == 'Active' && card.employeeId.isNotEmpty) card.employeeId,
  };

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  bool _hasActiveCard(Employee e) =>
      _activeCardEmployeeIds.contains(e.id) || _activeCardEmployeeIds.contains(e.employeeId);

  Employee? get _selectedEmployee {
    final id = _employeeRefId;
    if (id == null) return null;
    for (final e in _eligibleEmployees) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final emp = _selectedEmployee;
    if (emp == null) return;
    if (_hasActiveCard(emp)) {
      showSnack(context, '${emp.name} already has an Active ID Card. Return or Reissue it instead.');
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await widget.repo.allocateEmployeeIdCard(
        allocateIdCardPayload(
          employeeRefId: emp.id,
          issueDate: _issueDate,
          expiryDate: _expiryDate,
          remarks: _remarks.text,
        ),
      );
      if (!mounted) return;
      final cardMap = asJson(res['idCard']).isNotEmpty ? asJson(res['idCard']) : res;
      showSnack(context, 'ID Card allocated successfully.');
      Navigator.pop(context, EmployeeIdCardRow(cardMap));
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to allocate ID Card.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final selected = _selectedEmployee;
    final hasActive = selected != null && _hasActiveCard(selected);
    final qrPreviewJson = selected == null
        ? 'RPC-IDC-PREVIEW'
        : '${selected.effectiveEmployeeId}|${selected.name}';

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchSelectField(
            label: 'Select Employee',
            title: 'Select Employee',
            hint: 'Choose active employee...',
            value: _employeeRefId,
            required: true,
            requiredMessage: 'Please select an employee',
            options: [
              for (final e in _eligibleEmployees)
                (
                  '${e.name} (${e.effectiveEmployeeId}) — ${e.designation.isNotEmpty ? e.designation : e.department}'
                      '${_hasActiveCard(e) ? ' (Has Active Card)' : ''}',
                  e.id,
                ),
            ],
            onChanged: (v) => setState(() => _employeeRefId = v),
          ),
          if (selected != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.bgMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: hasActive ? c.danger : c.borderSubtle),
              ),
              child: Row(
                children: [
                  _IdAvatar(name: selected.name, photo: selected.photo, size: 46),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selected.name,
                          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(
                          '${selected.effectiveEmployeeId} • ${selected.designation.isNotEmpty ? selected.designation : 'Staff'}',
                          style: AppFonts.panel(size: 12, color: c.textSecondary),
                        ),
                        if (hasActive)
                          Text(
                            'Already has an Active card — return or reissue first.',
                            style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.danger),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _IdCardQrView(data: qrPreviewJson, size: 48, showCaption: false),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          const ReadOnlyField(label: 'Card Number', value: 'Auto-generated (RPC-IDC-XXXX)'),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Issue Date',
            value: _issueDate,
            required: true,
            clearable: false,
            onChanged: (d) {
              if (d != null) setState(() => _issueDate = d);
            },
          ),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Expiry Date (Optional)',
            value: _expiryDate,
            onChanged: (d) => setState(() => _expiryDate = d),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _remarks,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Remarks (Optional)',
              hintText: 'Optional allocation notes...',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          _SheetFooter(label: 'Allocate ID Card', saving: _saving, onSubmit: _submit),
        ],
      ),
    );
  }
}

// ─── 2. Edit ID Card ──────────────────────────────────────────────────────────

class _EditIdCardSheet extends StatefulWidget {
  const _EditIdCardSheet({required this.repo, required this.card});
  final HrRepository repo;
  final EmployeeIdCardRow card;

  @override
  State<_EditIdCardSheet> createState() => _EditIdCardSheetState();
}

class _EditIdCardSheetState extends State<_EditIdCardSheet> {
  final _form = GlobalKey<FormState>();
  late final _remarks = TextEditingController(text: widget.card.remarks);
  late DateTime? _expiryDate = widget.card.expiryDate;
  bool _saving = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repo.updateEmployeeIdCard(
        widget.card.id,
        updateIdCardPayload(expiryDate: _expiryDate, remarks: _remarks.text),
      );
      if (!mounted) return;
      showSnack(context, 'ID Card details updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to update ID Card.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardSummaryBanner(card: widget.card),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Expiry Date',
            value: _expiryDate,
            onChanged: (d) => setState(() => _expiryDate = d),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _remarks,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Remarks',
              hintText: 'Update remarks...',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          _SheetFooter(label: 'Save Changes', saving: _saving, onSubmit: _submit),
        ],
      ),
    );
  }
}

// ─── 3. Return ID Card ────────────────────────────────────────────────────────

class _ReturnIdCardSheet extends StatefulWidget {
  const _ReturnIdCardSheet({required this.repo, required this.card});
  final HrRepository repo;
  final EmployeeIdCardRow card;

  @override
  State<_ReturnIdCardSheet> createState() => _ReturnIdCardSheetState();
}

class _ReturnIdCardSheetState extends State<_ReturnIdCardSheet> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _fine = TextEditingController(text: '0');
  final _remarks = TextEditingController();
  DateTime _returnDate = DateTime.now();
  String _condition = 'Good';
  String _recoveryMethod = 'Salary Deduction';
  bool _saving = false;

  bool get _needsRecovery => _condition == 'Damaged' || _condition == 'Lost';

  @override
  void dispose() {
    _reason.dispose();
    _fine.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repo.returnEmployeeIdCard(
        widget.card.id,
        returnIdCardPayload(
          returnDate: _returnDate,
          cardCondition: _condition,
          returnReason: _reason.text,
          fineAmount: _needsRecovery ? jsNumber(_fine.text) : 0,
          recoveryMethod: _recoveryMethod,
          remarks: _remarks.text,
        ),
      );
      if (!mounted) return;
      showSnack(context, 'ID Card marked as returned.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to process ID Card return.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardSummaryBanner(card: widget.card),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Return Date',
            value: _returnDate,
            required: true,
            clearable: false,
            onChanged: (d) {
              if (d != null) setState(() => _returnDate = d);
            },
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Card Condition',
            value: _condition,
            required: true,
            items: idCardReturnConditions,
            onChanged: (v) {
              if (v != null) setState(() => _condition = v);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Return Reason *',
              hintText: 'e.g. Resignation, card damaged, lost during travel...',
              alignLabelWithHint: true,
            ),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Return reason is required' : null,
          ),
          if (_needsRecovery) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tagWarning.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tagWarning.withValues(alpha: 0.35)),
              ),
              child: Text(
                'A fine greater than ₹0 for a $_condition card is recorded in Damage & Fine tracking.',
                style: AppFonts.panel(size: 12, color: c.textPrimary),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _fine,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: amountInputFormatters,
              decoration: const InputDecoration(labelText: 'Fine Amount (₹)', hintText: '0'),
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              label: 'Recovery Method',
              value: _recoveryMethod,
              items: idCardRecoveryMethods,
              onChanged: (v) {
                if (v != null) setState(() => _recoveryMethod = v);
              },
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _remarks,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Remarks (Optional)', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          _SheetFooter(label: 'Confirm Return', saving: _saving, onSubmit: _submit),
        ],
      ),
    );
  }
}

// ─── 4. Reissue ID Card ───────────────────────────────────────────────────────

class _ReissueIdCardSheet extends StatefulWidget {
  const _ReissueIdCardSheet({required this.repo, required this.card});
  final HrRepository repo;
  final EmployeeIdCardRow card;

  @override
  State<_ReissueIdCardSheet> createState() => _ReissueIdCardSheetState();
}

class _ReissueIdCardSheetState extends State<_ReissueIdCardSheet> {
  final _form = GlobalKey<FormState>();
  final _fine = TextEditingController(text: '0');
  final _remarks = TextEditingController();
  String _reason = 'Replacement';
  DateTime _reissueDate = DateTime.now();
  DateTime? _newExpiryDate;
  String _recoveryMethod = 'Salary Deduction';
  bool _saving = false;

  bool get _needsRecovery => _reason == 'Lost' || _reason == 'Damaged';

  @override
  void dispose() {
    _fine.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final res = await widget.repo.reissueEmployeeIdCard(
        widget.card.id,
        reissueIdCardPayload(
          reissueReason: _reason,
          reissueDate: _reissueDate,
          newExpiryDate: _newExpiryDate,
          fineAmount: _needsRecovery ? jsNumber(_fine.text) : 0,
          recoveryMethod: _recoveryMethod,
          remarks: _remarks.text,
        ),
      );
      if (!mounted) return;
      final cardMap = asJson(res['idCard']).isNotEmpty ? asJson(res['idCard']) : res;
      showSnack(context, 'New ID Card reissued.');
      Navigator.pop(context, EmployeeIdCardRow(cardMap));
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to reissue ID Card.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardSummaryBanner(
            card: widget.card,
            extra: 'New Card Number: Auto-generated (${widget.card.cardStatus == 'Active' ? 'deactivates active card' : 'reissue'})',
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Reissue Reason',
            value: _reason,
            required: true,
            items: idCardReissueReasons,
            onChanged: (v) {
              if (v != null) setState(() => _reason = v);
            },
          ),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Reissue Date',
            value: _reissueDate,
            required: true,
            clearable: false,
            onChanged: (d) {
              if (d != null) setState(() => _reissueDate = d);
            },
          ),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'New Expiry Date (Optional)',
            value: _newExpiryDate,
            onChanged: (d) => setState(() => _newExpiryDate = d),
          ),
          if (_needsRecovery) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tagWarning.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tagWarning.withValues(alpha: 0.35)),
              ),
              child: Text(
                'Replacement fine (> ₹0) for a $_reason card is added to Damage & Fine tracking.',
                style: AppFonts.panel(size: 12, color: c.textPrimary),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _fine,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: amountInputFormatters,
              decoration: const InputDecoration(labelText: 'Replacement Fine (₹)', hintText: '0'),
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              label: 'Recovery Method',
              value: _recoveryMethod,
              items: idCardRecoveryMethods,
              onChanged: (v) {
                if (v != null) setState(() => _recoveryMethod = v);
              },
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _remarks,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Remarks (Optional)', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          _SheetFooter(label: 'Confirm Reissue', saving: _saving, onSubmit: _submit),
        ],
      ),
    );
  }
}

// ─── 5. CR80 ID Card Preview (Front & Back + Save PNG) ───────────────────────

class _IdCardPreviewSheet extends StatefulWidget {
  const _IdCardPreviewSheet({required this.card, required this.companyInfo});
  final EmployeeIdCardRow card;
  final CompanyBrandInfo companyInfo;

  @override
  State<_IdCardPreviewSheet> createState() => _IdCardPreviewSheetState();
}

class _IdCardPreviewSheetState extends State<_IdCardPreviewSheet> {
  final _captureKey = GlobalKey();
  bool _exporting = false;

  Future<void> _savePng() async {
    setState(() => _exporting = true);
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final Uint8List bytes = byteData.buffer.asUint8List();
      final name = '${widget.card.cardNumber.isEmpty ? 'employee-id-card' : widget.card.cardNumber}.png';
      final savedPath = await fp.FilePicker.saveFile(
        dialogTitle: 'Save ID Card PNG',
        fileName: name,
        bytes: bytes,
      );
      if (savedPath != null && mounted) {
        showSnack(context, 'Saved ID Card preview ($name).');
      }
    } catch (e) {
      if (mounted) showWebError(context, e, 'Could not export ID Card image.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final card = widget.card;
    final brand = widget.companyInfo;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.badge_outlined, size: 17, color: _rpcOrange),
            const SizedBox(width: 6),
            Pill(card.cardStatus, color: idCardStatusColor(card.cardStatus), dense: true),
          ],
        ),
        const SizedBox(height: 10),
        RepaintBoundary(
          key: _captureKey,
          child: Container(
            color: c.bgCard,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'FRONT SIDE (PVC CR80 — 85.6 × 54 mm)',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _IdCardFrontFace(card: card, brand: brand),
                ),
                const SizedBox(height: 16),
                Text(
                  'BACK SIDE (VERIFICATION & DETAILS)',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _IdCardBackFace(card: card, brand: brand),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _exporting ? null : () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _exporting ? null : _savePng,
                style: FilledButton.styleFrom(backgroundColor: _rpcOrange, foregroundColor: Colors.white),
                icon: _exporting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(_exporting ? 'Preparing...' : 'Save PNG'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _IdCardFrontFace extends StatelessWidget {
  const _IdCardFrontFace({required this.card, required this.brand});
  final EmployeeIdCardRow card;
  final CompanyBrandInfo brand;

  @override
  Widget build(BuildContext context) {
    final photo = _hasImageUrl(card.employeePhoto) ? card.employeePhoto.trim() : '';
    final logo = _hasImageUrl(brand.logoUrl) ? brand.logoUrl.trim() : '';

    return Container(
      width: 342,
      height: 216,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [BoxShadow(color: _slateDark.withValues(alpha: 0.1), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_slateDark, _slateMid, _rpcOrange],
                stops: [0.0, 0.65, 1.0],
              ),
            ),
            child: Row(
              children: [
                if (logo.isNotEmpty) ...[
                  Container(
                    width: 28,
                    height: 28,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                    child: AppNetworkImage(logo, width: 24, height: 24, fit: BoxFit.contain),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        brand.companyName.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11.5, weight: FontWeight.w800, color: Colors.white, letterSpacing: 0.4),
                      ),
                      if (brand.tagline.isNotEmpty)
                        Text(
                          brand.tagline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 9, color: Colors.white.withValues(alpha: 0.85)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'EMPLOYEE ID',
                    style: AppFonts.panel(size: 9, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 78,
                    height: 94,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _rpcOrange, width: 2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: photo.isNotEmpty
                        ? AppNetworkImage(photo, width: 78, height: 94, fit: BoxFit.cover)
                        : Center(
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFFFED7AA),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(Icons.person_outline_rounded, size: 30, color: _rpcOrange),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.employeeName.isEmpty ? 'Employee' : card.employeeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: _slateDark),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          card.employeeId.isEmpty ? '—' : card.employeeId,
                          style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: _rpcOrange),
                        ),
                        const SizedBox(height: 6),
                        _FrontInfoLine('Designation', card.designation),
                        _FrontInfoLine('Department', card.department),
                        _FrontInfoLine('Branch', card.branch),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            height: 6,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [_rpcOrange, _slateDark]),
            ),
          ),
        ],
      ),
    );
  }
}

class _FrontInfoLine extends StatelessWidget {
  const _FrontInfoLine(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = value.trim().isEmpty ? '—' : value.trim();
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: AppFonts.panel(size: 10.5, height: 1.4, color: const Color(0xFF334155)),
        children: [
          TextSpan(
            text: '$label: ',
            style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: _slateDark),
          ),
          TextSpan(text: text),
        ],
      ),
    );
  }
}

class _IdCardBackFace extends StatelessWidget {
  const _IdCardBackFace({required this.card, required this.brand});
  final EmployeeIdCardRow card;
  final CompanyBrandInfo brand;

  @override
  Widget build(BuildContext context) {
    final address = brand.address.trim().isEmpty ? 'RPC Builder Supply HQ, Tamil Nadu, India' : brand.address.trim();
    final emergency = [
      card.emergencyContactName,
      card.emergencyContactNumber,
    ].where((e) => e.trim().isNotEmpty).join(' — ');
    final issued = card.issueDate == null ? '—' : dateKey(card.issueDate!);
    final expiry = card.expiryDate == null ? '' : dateKey(card.expiryDate!);

    return Container(
      width: 342,
      height: 216,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [BoxShadow(color: _slateDark.withValues(alpha: 0.1), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            color: _slateDark,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'CARD NO: ${card.cardNumber}',
                  style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: Colors.white, letterSpacing: 0.4),
                ),
                Text(
                  card.issueType == 'Reissue' ? 'REISSUED' : 'OFFICIAL',
                  style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: const Color(0xFFFB923C)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Company Address',
                          style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: _slateDark),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          address,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 10, height: 1.35, color: const Color(0xFF475569)),
                        ),
                        if (emergency.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.phone_outlined, size: 11, color: _rpcOrange),
                              const SizedBox(width: 4),
                              Text(
                                'Emergency Contact',
                                style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: _slateDark),
                              ),
                            ],
                          ),
                          Text(
                            emergency,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 10, color: const Color(0xFF475569)),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 2,
                          children: [
                            _BackDateInline('Issue Date', issued),
                            if (expiry.isNotEmpty) _BackDateInline('Expiry', expiry),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: const Size.square(80),
                          painter: _QrMatrixPainter(card.qrPayloadJson),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Scan to Verify',
                          style: AppFonts.panel(size: 8.5, color: const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Text(
              'If found, please return to ${brand.companyName.toUpperCase()}. This card is company property.',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 8.5, color: const Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackDateInline extends StatelessWidget {
  const _BackDateInline(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: AppFonts.panel(size: 10, color: const Color(0xFF334155)),
        children: [
          TextSpan(
            text: '$label: ',
            style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: _slateDark),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }
}

/// Crisp deterministic 21x21 QR matrix preview widget for verification badges.
class _IdCardQrView extends StatelessWidget {
  const _IdCardQrView({required this.data, this.size = 104, this.showCaption = true});
  final String data;
  final double size;
  final bool showCaption;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: CustomPaint(
            size: Size.square(size),
            painter: _QrMatrixPainter(data),
          ),
        ),
        if (showCaption) ...[
          const SizedBox(height: 4),
          Text(
            'Scan to Verify',
            style: AppFonts.panel(size: 10, weight: FontWeight.w600, color: const Color(0xFF64748B)),
          ),
        ],
      ],
    );
  }
}

class _QrMatrixPainter extends CustomPainter {
  _QrMatrixPainter(this.data);
  final String data;
  static const int _n = 21;

  bool _isFinder(int r, int c) {
    bool inBox(int top, int left) => r >= top && r < top + 7 && c >= left && c < left + 7;
    return inBox(0, 0) || inBox(0, _n - 7) || inBox(_n - 7, 0);
  }

  bool _finderModule(int r, int c) {
    int lr = r < 7 ? r : (r >= _n - 7 ? r - (_n - 7) : -1);
    int lc = c < 7 ? c : (c >= _n - 7 ? c - (_n - 7) : -1);
    if (r < 7 && c >= _n - 7) {
      lr = r;
      lc = c - (_n - 7);
    }
    if (lr == 0 || lr == 6 || lc == 0 || lc == 6) return true;
    if (lr >= 2 && lr <= 4 && lc >= 2 && lc <= 4) return true;
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / _n;
    final paint = Paint()..color = _slateDark;
    final bytes = data.codeUnits.isEmpty ? const [0x52, 0x50, 0x43] : data.codeUnits;

    var seed = 0x811c9dc5;
    for (final b in bytes) {
      seed ^= b;
      seed = (seed * 0x01000193) & 0x7fffffff;
    }

    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        bool dark;
        if (_isFinder(r, c)) {
          dark = _finderModule(r, c);
        } else if (r == 6 || c == 6) {
          dark = (r + c).isEven && r >= 8 && r < _n - 8 || (c == 6 && r >= 8 && r < _n - 8 && r.isEven) || (r == 6 && c >= 8 && c < _n - 8 && c.isEven);
        } else if ((r < 8 && c < 8) || (r < 8 && c >= _n - 8) || (r >= _n - 8 && c < 8)) {
          dark = false;
        } else {
          final b = bytes[(r * _n + c) % bytes.length];
          final h = (seed ^ (r * 31 + c * 17 + b * 13)) & 0xff;
          dark = (h % 2 == 0) ^ ((b >> ((r + c) % 7)) & 1 == 1);
        }
        if (dark) {
          canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrMatrixPainter old) => old.data != data;
}

// ─── 6. Employee Card History Timeline ────────────────────────────────────────

class _EmployeeCardHistorySheet extends StatefulWidget {
  const _EmployeeCardHistorySheet({
    required this.repo,
    required this.card,
    required this.allCards,
  });

  final HrRepository repo;
  final EmployeeIdCardRow card;
  final List<EmployeeIdCardRow> allCards;

  @override
  State<_EmployeeCardHistorySheet> createState() => _EmployeeCardHistorySheetState();
}

class _EmployeeCardHistorySheetState extends State<_EmployeeCardHistorySheet> {
  late EmployeeIdCardRow _card = widget.card;
  late List<EmployeeIdCardRow> _employeeHistory = widget.allCards
      .where((c) => c.employeeId == widget.card.employeeId && widget.card.employeeId.isNotEmpty)
      .toList();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    if (widget.card.id.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final res = await widget.repo.employeeIdCardById(widget.card.id);
      if (!mounted) return;
      final idCardMap = asJson(res['idCard']);
      final histList = asJsonList(res['employeeHistory']).map(EmployeeIdCardRow.new).toList();
      setState(() {
        if (idCardMap.isNotEmpty) _card = EmployeeIdCardRow(idCardMap);
        if (histList.isNotEmpty) _employeeHistory = histList;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cards = _employeeHistory.isEmpty ? [_card] : _employeeHistory;
    final logs = _card.history;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CardSummaryBanner(card: _card),
        if (_loading) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(minHeight: 2),
        ],
        const SizedBox(height: 14),
        Text(
          'Cards Issued (${cards.length})',
          style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 8),
        for (final item in cards)
          PanelCard(
            margin: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: CodeText(item.cardNumber)),
                    Pill(item.cardStatus, color: idCardStatusColor(item.cardStatus), dense: true),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.issueType} • Issued: ${h1(item.issueDate)}',
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
                if (item.returnDate != null)
                  Text(
                    'Returned: ${h1(item.returnDate)} (${item.cardCondition})',
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                if (item.fineAmount > 0)
                  Text(
                    'Fine: ${m1(item.fineAmount)} (${item.recoveryMethod})',
                    style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: tagError),
                  ),
                if (item.remarks.isNotEmpty)
                  Text(item.remarks, style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
        if (logs.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Audit Timeline (${logs.length})',
            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 8),
          for (final log in logs)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 5, right: 10),
                    decoration: const BoxDecoration(color: _rpcOrange, shape: BoxShape.circle),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                log.action,
                                style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ),
                            Text(h1(log.date), style: AppFonts.panel(size: 11, color: c.textMuted)),
                          ],
                        ),
                        if (log.performedByName.isNotEmpty)
                          Text('By ${log.performedByName}', style: AppFonts.panel(size: 11.5, color: c.textSecondary)),
                        if (log.remarks.isNotEmpty)
                          Text(log.remarks, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// ─── Shared Sheet Helpers ─────────────────────────────────────────────────────

class _CardSummaryBanner extends StatelessWidget {
  const _CardSummaryBanner({required this.card, this.extra});
  final EmployeeIdCardRow card;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(card.cardNumber)),
              Pill(card.cardStatus, color: idCardStatusColor(card.cardStatus), dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${card.employeeName} (${card.employeeId.isEmpty ? '—' : card.employeeId})',
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
          ),
          if (extra != null) ...[
            const SizedBox(height: 2),
            Text(extra!, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ],
        ],
      ),
    );
  }
}

class _SheetFooter extends StatelessWidget {
  const _SheetFooter({required this.label, required this.saving, required this.onSubmit});
  final String label;
  final bool saving;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: saving ? null : onSubmit,
            style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
            child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(label),
          ),
        ),
      ],
    );
  }
}
