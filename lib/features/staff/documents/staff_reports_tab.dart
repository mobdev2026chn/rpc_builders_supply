import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'documents_models.dart';
import 'documents_repository.dart';
import 'documents_widgets.dart';

// Staff Reports tab of Document Management (web: StaffReports + StaffReportModal).

class StaffReportsTab extends StatefulWidget {
  const StaffReportsTab({super.key});

  @override
  State<StaffReportsTab> createState() => _StaffReportsTabState();
}

class _StaffReportsTabState extends State<StaffReportsTab> with AutomaticKeepAliveClientMixin {
  static const _pageSize = 12;

  StaffReportStats? _stats;
  List<StaffReport>? _items;
  int _total = 0;
  Object? _error;
  bool _loading = false;
  String _search = '';
  String _type = 'ALL';
  String _status = 'ALL';
  EntityOption? _staff;
  DateTimeRange? _range;
  List<EntityOption> _employees = const [];
  int _page = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    try {
      final list = await DocumentsRepository.of(context).entities('EMPLOYEE');
      if (mounted) setState(() => _employees = list);
    } catch (_) {
      // The web's staff dropdown just stays empty when the lookup fails.
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final repo = DocumentsRepository.of(context);
    try {
      // No page / limit, like the web: the server's first 50 by report date.
      final results = await Future.wait([
        repo.staffReportStats().then<StaffReportStats?>((s) => s, onError: (_) => null),
        repo.staffReports(
          employeeId: _staff?.id,
          reportType: _type == 'ALL' ? null : _type,
          status: _status == 'ALL' ? null : _status,
          search: _search,
          startDate: _range?.start,
          endDate: _range == null ? null : DateTime(_range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59),
        ),
      ]);
      if (!mounted) return;
      final (items, total) = results[1] as (List<StaffReport>, int);
      setState(() {
        _stats = results[0] as StaffReportStats? ?? _stats;
        _items = items;
        _total = total;
        _page = 0;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickStaff() async {
    final res = await showSearchPicker<EntityOption>(
      context,
      title: 'Select Staff',
      items: _employees,
      labelOf: (e) => e.label,
      idOf: (e) => e.id,
      selectedId: _staff?.id,
    );
    if (res == null) return;
    setState(() => _staff = res.item);
    _reload();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final res = await showCompactDateRangePicker(
      context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialRange: _range,
    );
    if (res == null) return;
    setState(() => _range = res.cleared ? null : res.range);
    _reload();
  }

  Future<void> _openForm({StaffReport? report, bool review = false}) async {
    final path = report == null
        ? '/staff/documents/reports/new'
        : '/staff/documents/reports/${report.id}/${review ? 'review' : 'edit'}';
    await context.push<bool>(path, extra: report);
    // The web refetches the list and stats whenever the modal closes.
    if (mounted) _reload();
  }

  Future<void> _delete(StaffReport r) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Report',
      message: 'Are you sure you want to permanently delete "${r.title}"?',
      confirmLabel: 'Delete Report',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await DocumentsRepository.of(context).deleteStaffReport(r.id);
      if (mounted) showSnack(context, 'Staff report deleted successfully');
      _reload();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete report');
    }
  }

  void _onAction(StaffReport r, String action) {
    switch (action) {
      case 'view':
        showStaffReportDetails(context, r);
      case 'review':
        _openForm(report: r, review: true);
      case 'edit':
        _openForm(report: r);
      case 'delete':
        _delete(r);
    }
  }

  void _export(bool csv) => exportDocRows<StaffReport>(
    context,
    rows: _items ?? const [],
    fileBase: 'RPC_Staff_Reports',
    noun: 'Staff reports',
    csv: csv,
    columns: [
      ('Employee', (r) => r.employeeName),
      ('Department', (r) => r.department),
      ('Report Type', (r) => str(r.raw, const ['reportType'])),
      ('Title', (r) => r.title),
      ('Report Date', (r) => docYmd(r.reportDate)),
      ('Status', (r) => str(r.raw, const ['status'])),
      ('Attachments', (r) => r.attachments.length),
    ],
  );

  Widget _chips(List<(String, String)> options, String selected, ValueChanged<String> onSelect) => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final (v, l) in options)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(label: Text(l), selected: selected == v, onSelected: (_) => onSelect(v)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final items = _items;
    if (items == null) {
      if (_error != null) return MessageView.error(_error!, onRetry: _reload);
      return const LoadingView();
    }
    final shown = docPageSlice(items, _page, _pageSize);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'staff-report-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Staff Report'),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
          children: [
            DocToolbar(
              onExport: _export,
            ),
            const SizedBox(height: 12),
            DocKpiRow(
              staffReportKpis(_stats, items),
              icons: const [
                Icons.assignment_turned_in_outlined,
                Icons.schedule_rounded,
                Icons.description_outlined,
                Icons.receipt_long_outlined,
              ],
            ),
            const SizedBox(height: 12),
            PanelCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelSearchField(
                    hint: 'Search title, staff, tasks...',
                    onChanged: (v) {
                      _search = v;
                      _reload();
                    },
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            showCheckmark: false,
                            avatar: Icon(Icons.person_outline_rounded, size: 16, color: _staff != null ? context.panel.action : null),
                            label: Text(_staff?.label ?? 'All Staff Members'),
                            selected: _staff != null,
                            onPressed: _pickStaff,
                            onDeleted: _staff == null
                                ? null
                                : () {
                                    setState(() => _staff = null);
                                    _reload();
                                  },
                          ),
                        ),
                        InputChip(
                          showCheckmark: false,
                          avatar: Icon(Icons.date_range_rounded, size: 16, color: _range != null ? context.panel.action : null),
                          label: Text(
                            _range == null
                                ? 'Start date – End date'
                                : '${_ddMmYyyy(_range!.start)} – ${_ddMmYyyy(_range!.end)}',
                          ),
                          selected: _range != null,
                          onPressed: _pickRange,
                          onDeleted: _range == null
                              ? null
                              : () {
                                  setState(() => _range = null);
                                  _reload();
                                },
                        ),
                      ],
                    ),
                  ),
                  _chips(
                    [('ALL', 'All Types'), ...staffReportTypeFilters],
                    _type,
                    (v) {
                      setState(() => _type = v);
                      _reload();
                    },
                  ),
                  _chips(
                    [('ALL', 'All Status'), for (final s in staffReportStatuses) (s, staffReportStatusLabel(s))],
                    _status,
                    (v) {
                      setState(() => _status = v);
                      _reload();
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
                    child: Row(
                      children: [
                        Text('Showing ${items.length} of $_total', style: AppFonts.panel(size: 12, color: c.textMuted)),
                        const Spacer(),
                        if (_loading)
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                  ),
                  if (items.isEmpty)
                    const DocEmpty(
                      icon: Icons.assignment_turned_in_outlined,
                      title: 'No staff reports found',
                      hint: 'Adjust filters above or create a new staff report.',
                    )
                  else
                    for (final r in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _StaffReportCard(
                          report: r,
                          onTap: () => showStaffReportDetails(context, r),
                          onAction: (a) => _onAction(r, a),
                        ),
                      ),
                  DocPager(
                    page: _page,
                    count: items.length,
                    pageSize: _pageSize,
                    onPage: (p) => setState(() => _page = p),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `DD/MM/YYYY` (the range picker's format).
String _ddMmYyyy(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

class _StaffReportCard extends StatelessWidget {
  const _StaffReportCard({required this.report, required this.onTap, required this.onAction});
  final StaffReport report;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = report;
    final (statusLabel, statusColor) = staffReportStatusTag(r.status);
    final files = r.attachments.length;
    PopupMenuItem<String> item(String v, IconData icon, String label, Color color) => PopupMenuItem(
      value: v,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Text(label, style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: color)),
        ],
      ),
    );
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0x1A0284C7),
            child: Text(
              r.employeeName.isEmpty ? 'S' : r.employeeName.substring(0, 1).toUpperCase(),
              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: const Color(0xFF0284C7)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.employeeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  r.department.isEmpty ? 'Staff' : r.department,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  r.title,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: const Color(0xFF0284C7)),
                ),
                if (r.summary.isNotEmpty)
                  Text(
                    r.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12, color: c.textSecondary),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DocTag(staffReportTypeLabel(r.reportType), staffReportTypeColor(r.reportType)),
                    DocTag(statusLabel, statusColor),
                    MiniTag(
                      r.reportDate == null ? '—' : docLocaleDate(r.reportDate),
                      color: c.textSecondary,
                      icon: Icons.event_outlined,
                    ),
                    if (files > 0) DocTag('$files file${files == 1 ? '' : 's'}', 'blue'),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Actions',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: onAction,
            itemBuilder: (_) => [
              item('view', Icons.visibility_outlined, 'View Details', const Color(0xFF0284C7)),
              item('review', Icons.check_circle_outline_rounded, 'Review / Approve', const Color(0xFF16A34A)),
              item('edit', Icons.edit_outlined, 'Edit Report', const Color(0xFFEA580C)),
              const PopupMenuDivider(),
              item('delete', Icons.delete_outline_rounded, 'Delete Report', const Color(0xFFEF4444)),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Staff Report Details" drawer.
Future<void> showStaffReportDetails(BuildContext context, StaffReport r) {
  return showPanelSheet<void>(
    context,
    title: 'Staff Report Details',
    builder: (ctx) {
      final c = ctx.panel;
      final (statusLabel, statusColor) = staffReportStatusTag(r.status);
      Widget heading(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
      );
      Widget row(String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted))),
            Expanded(child: value),
          ],
        ),
      );
      Widget bullets(List<String> lines) => Container(
        decoration: BoxDecoration(border: Border.all(color: c.border), borderRadius: BorderRadius.circular(8)),
        child: Column(
          children: [
            for (final (i, l) in lines.indexed) ...[
              if (i > 0) Divider(height: 1, color: c.borderSubtle),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('• $l', style: AppFonts.panel(size: 13, color: c.textSecondary)),
                ),
              ),
            ],
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            'Staff Member',
            Text.rich(
              TextSpan(
                text: r.employeeName,
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                children: [
                  TextSpan(
                    text: ' (${r.department.isEmpty ? 'General' : r.department})',
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
                ],
              ),
            ),
          ),
          row(
            'Report Type',
            Align(
              alignment: Alignment.centerLeft,
              child: DocTag(staffReportTypeLabel(r.reportType), staffReportTypeColor(r.reportType)),
            ),
          ),
          row('Date', Text(docLocaleDate(r.reportDate), style: AppFonts.panel(size: 13, color: c.textPrimary))),
          row('Status', Align(alignment: Alignment.centerLeft, child: DocTag(statusLabel, statusColor))),
          if (r.reviewedByName.isNotEmpty)
            row(
              'Reviewed By',
              Text(
                '${r.reviewedByName}${r.reviewedAt == null ? '' : ' at ${docLocaleDateTime(r.reviewedAt)}'}',
                style: AppFonts.panel(size: 13, color: c.textPrimary),
              ),
            ),
          heading('Summary'),
          Text(
            r.summary.isEmpty ? 'No summary provided.' : r.summary,
            style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.4),
          ),
          if (r.tasksCompleted.isNotEmpty) ...[heading('Tasks Completed'), bullets(r.tasksCompleted)],
          if (r.plannedTasks.isNotEmpty) ...[heading('Planned Tasks'), bullets(r.plannedTasks)],
          if (r.orderSheet.isNotEmpty) ...[
            heading('Order Sheet Line Items'),
            for (final o in r.orderSheet)
              PanelCard(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            o.orderId,
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          Text(o.clientName, style: AppFonts.panel(size: 12, color: c.textSecondary)),
                          Text(o.status, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                        ],
                      ),
                    ),
                    Text(
                      '₹${Fmt.number(o.amount)}',
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ],
                ),
              ),
          ],
          if (r.attachments.isNotEmpty) ...[
            heading('Attached Files'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in r.attachments)
                  OutlinedButton.icon(
                    onPressed: () => openFileUrl(ctx, f.fileUrl),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: Text(f.fileName, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ],
          if (r.feedback.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.infoLight, borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Supervisor Feedback:',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.info),
                  ),
                  const SizedBox(height: 4),
                  Text(r.feedback, style: AppFonts.panel(size: 13, color: c.textPrimary)),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// New / edit / review staff report — POST / PUT /staff-reports
// ═══════════════════════════════════════════════════════════════════════════

class StaffReportFormScreen extends StatefulWidget {
  const StaffReportFormScreen({super.key, this.existing, this.review = false});
  final StaffReport? existing;

  /// Review / Approve mode: only status and remarks are editable.
  final bool review;

  @override
  State<StaffReportFormScreen> createState() => _StaffReportFormScreenState();
}

class _StaffReportFormScreenState extends State<StaffReportFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _summary;
  late final TextEditingController _done;
  late final TextEditingController _planned;
  late final TextEditingController _feedback;
  String? _employeeId;
  String _type = 'DAILY_REPORT';
  DateTime _date = DateTime.now();
  String _status = 'SUBMITTED';
  List<OrderLine> _orders = [];
  List<DocFile> _existingFiles = [];
  List<PickedUpload> _newFiles = [];
  List<EntityOption> _employees = const [];
  bool _loadingEmployees = true;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;
  bool get _review => widget.review && _editing;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _title = TextEditingController(text: r?.title ?? '');
    _summary = TextEditingController(text: r?.summary ?? '');
    _done = TextEditingController(text: r?.tasksCompleted.join('\n') ?? '');
    _planned = TextEditingController(text: r?.plannedTasks.join('\n') ?? '');
    _feedback = TextEditingController(text: r?.feedback ?? '');
    if (r != null) {
      _employeeId = r.employeeId.isEmpty ? null : r.employeeId;
      _type = r.reportType;
      _date = r.reportDate ?? DateTime.now();
      _status = r.status.isEmpty ? 'SUBMITTED' : r.status;
      _orders = r.orderSheet;
      _existingFiles = r.attachments;
    }
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    try {
      final list = await DocumentsRepository.of(context).entities('EMPLOYEE');
      if (mounted) setState(() => _employees = list);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load staff list.');
    } finally {
      if (mounted) setState(() => _loadingEmployees = false);
    }
  }

  @override
  void dispose() {
    for (final t in [_title, _summary, _done, _planned, _feedback]) {
      t.dispose();
    }
    super.dispose();
  }

  List<String> _lines(TextEditingController t) =>
      t.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = DocumentsRepository.of(context);
    try {
      final uploaded = <DocFile>[];
      for (final f in _newFiles) {
        uploaded.add(await repo.uploadFile(f, category: 'staff-reports'));
      }
      final emp = _employees.where((e) => e.id == _employeeId).firstOrNull;
      final body = <String, dynamic>{
        'employeeId': _employeeId,
        'employeeName': emp != null ? emp.name : 'Staff Member',
        'department': emp?.department ?? '',
        'reportType': _type,
        'reportDate': _date.toUtc().toIso8601String(),
        'title': _title.text.trim(),
        'summary': _summary.text.trim(),
        'tasksCompleted': _type == 'ORDER_SHEET' ? <String>[] : _lines(_done),
        'plannedTasks': _type == 'ORDER_SHEET' ? <String>[] : _lines(_planned),
        'orderSheetData': _type == 'ORDER_SHEET' ? [for (final o in _orders) o.toJson()] : <Object>[],
        'attachments': [
          for (final f in [..._existingFiles, ...uploaded]) f.toJson(),
        ],
        'status': _status,
        'feedback': _feedback.text.trim(),
      };
      if (_editing) {
        await repo.updateStaffReport(widget.existing!.id, body);
      } else {
        await repo.createStaffReport(body);
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'Staff report updated successfully!' : 'Staff report created successfully!');
      context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to save staff report.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final ro = _review;
    final types = [for (final t in staffReportTypes) t.$1];
    if (!types.contains(_type)) types.add(_type);
    final statuses = [...staffReportStatuses];
    if (!statuses.contains(_status)) statuses.add(_status);
    return RequireAccess(
      module: ModuleKeys.documents,
      title: 'Staff Report',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Text(
              ro
                  ? 'Review Staff Report'
                  : _editing
                  ? 'Edit Staff Report'
                  : 'Submit Staff Report / Schedule / Order Sheet',
            ),
          ),
flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: SubmitBar(
          label: ro
              ? 'Save Review'
              : _editing
              ? 'Update Report'
              : 'Submit Report',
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
                title: 'Report Details',
                icon: Icons.assignment_outlined,
                children: [
                  SearchPickerField<EntityOption>(
                    label: 'Staff Member / Employee',
                    hint: 'Select employee',
                    required: true,
                    enabled: !ro,
                    loading: _loadingEmployees,
                    items: _employees,
                    value: _employeeId,
                    labelOf: (e) => e.label,
                    idOf: (e) => e.id,
                    icon: Icons.person_outline_rounded,
                    onChanged: (e) => setState(() => _employeeId = e?.id),
                  ),
                  PanelDropdown<String>(
                    label: 'Report Category',
                    required: true,
                    value: _type,
                    items: types,
                    itemLabel: (v) => staffReportTypes.where((t) => t.$1 == v).firstOrNull?.$2 ?? v,
                    onChanged: ro ? null : (v) => setState(() => _type = v ?? _type),
                  ),
                  PanelTextField(
                    controller: _title,
                    label: 'Report Title / Subject *',
                    hint: 'e.g. Daily Site Inspection & Material Dispatch Report',
                    enabled: !ro,
                    validator: (v) => v.isEmpty ? 'Please enter report title' : null,
                  ),
                  if (ro)
                    InfoRow('Report Date', docLocaleDate(_date), icon: Icons.event_outlined)
                  else
                    PanelDateField(
                      label: 'Report Date',
                      value: _date,
                      clearable: false,
                      onChanged: (d) {
                        if (d == null) return;
                        // A picked day keeps the current time, like the web's date picker.
                        final now = DateTime.now();
                        setState(() => _date = DateTime(d.year, d.month, d.day, now.hour, now.minute, now.second));
                      },
                    ),
                  PanelTextField(
                    controller: _summary,
                    label: 'Executive Summary / Work Overview',
                    hint: 'Brief summary of work done or scheduled...',
                    enabled: !ro,
                    maxLines: 2,
                  ),
                ],
              ),
              if (_type != 'ORDER_SHEET')
                FormSection(
                  title: 'Tasks',
                  icon: Icons.checklist_rounded,
                  children: [
                    PanelTextField(
                      controller: _done,
                      label: 'Tasks Completed (1 per line)',
                      hint: '• Site A foundation inspection completed\n• Concrete mix tested with lab',
                      enabled: !ro,
                      maxLines: 3,
                    ),
                    PanelTextField(
                      controller: _planned,
                      label: "Next Tasks / Tomorrow's Plan (1 per line)",
                      hint: '• Follow up with vendor for rebar delivery\n• Arrange dispatch vehicle',
                      enabled: !ro,
                      maxLines: 3,
                    ),
                  ],
                )
              else
                FormSection(
                  title: 'Order Sheet Line Items',
                  icon: Icons.receipt_long_outlined,
                  trailing: ro
                      ? null
                      : TextButton.icon(
                          onPressed: () => setState(() => _orders = [..._orders, OrderLine()]),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add Order Row'),
                        ),
                  children: [
                    if (_orders.isEmpty)
                      Text(
                        'No order items added. Click "+ Add Order Row" above.',
                        style: AppFonts.panel(size: 13, color: c.textMuted),
                      ),
                    for (final (i, o) in _orders.indexed)
                      _OrderRowEditor(
                        key: ObjectKey(o),
                        line: o,
                        readOnly: ro,
                        onRemove: () => setState(() => _orders = [..._orders]..removeAt(i)),
                      ),
                  ],
                ),
              FormSection(
                title: 'Attachments & Supporting Docs',
                icon: Icons.attach_file_rounded,
                children: [
                  if (ro)
                    if (_existingFiles.isEmpty)
                      Text('—', style: AppFonts.panel(size: 13, color: c.textMuted))
                    else
                      for (final f in _existingFiles)
                        InkWell(
                          onTap: () => openFileUrl(context, f.fileUrl),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('📄 ${f.fileName}', style: AppFonts.panel(size: 13, color: c.action)),
                          ),
                        )
                  else
                    FilePickField(
                      label: 'Attach Files (PDF, Excel, Images)',
                      picked: _newFiles,
                      onPicked: (f) => setState(() => _newFiles = f),
                      existingUrls: [for (final f in _existingFiles) f.fileUrl],
                      onRemoveExisting: (url) => setState(
                        () => _existingFiles = _existingFiles.where((f) => f.fileUrl != url).toList(),
                      ),
                    ),
                ],
              ),
              if (_editing)
                FormSection(
                  title: 'Supervisor Review & Approval',
                  icon: Icons.fact_check_outlined,
                  children: [
                    PanelDropdown<String>(
                      label: 'Report Status',
                      value: _status,
                      items: statuses,
                      itemLabel: staffReportStatusLabel,
                      onChanged: (v) => setState(() => _status = v ?? _status),
                    ),
                    PanelTextField(
                      controller: _feedback,
                      label: 'Manager Remarks / Feedback',
                      hint: 'Add comments or approval note...',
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

class _OrderRowEditor extends StatefulWidget {
  const _OrderRowEditor({super.key, required this.line, required this.onRemove, this.readOnly = false});
  final OrderLine line;
  final VoidCallback onRemove;
  final bool readOnly;

  @override
  State<_OrderRowEditor> createState() => _OrderRowEditorState();
}

class _OrderRowEditorState extends State<_OrderRowEditor> {
  late final _orderId = TextEditingController(text: widget.line.orderId);
  late final _client = TextEditingController(text: widget.line.clientName);
  late final _amount = TextEditingController(text: '${widget.line.amount}');

  @override
  void dispose() {
    _orderId.dispose();
    _client.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final ro = widget.readOnly;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: PanelTextField(
                  controller: _orderId,
                  label: 'Order ID / Ref',
                  enabled: !ro,
                  onChanged: (v) => widget.line.orderId = v,
                ),
              ),
              if (!ro)
                IconButton(
                  tooltip: 'Remove row',
                  onPressed: widget.onRemove,
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                ),
            ],
          ),
          const SizedBox(height: 8),
          PanelTextField(
            controller: _client,
            label: 'Client / Customer Name',
            enabled: !ro,
            onChanged: (v) => widget.line.clientName = v,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PanelTextField(
                  controller: _amount,
                  label: 'Amount (₹)',
                  enabled: !ro,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (v) => widget.line.amount = num.tryParse(v.trim()) ?? 0,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PanelDropdown<String>(
                  label: 'Status',
                  value: orderLineStatuses.contains(widget.line.status) ? widget.line.status : null,
                  items: orderLineStatuses,
                  onChanged: ro ? null : (v) => setState(() => widget.line.status = v ?? widget.line.status),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
