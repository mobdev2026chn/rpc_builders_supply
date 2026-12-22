import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/rpc_icons.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../orders/order_widgets.dart' show DateRangeChip;
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'interview_filter_sheet.dart';
import 'interview_import_sheet.dart';
import 'interview_models.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Interviews (web: hrmanagement/Interviews.jsx, route erp/hr/interviews).
// GET /interviews; search, interview date range and "Filter Data"
// conditions; four KPI cards over the filtered rows; the table as cards
// (10 a page) with the inline status select; row menu Edit Candidate /
// Convert to Staff / Delete; Import, Export and Add Candidate.
// ═══════════════════════════════════════════════════════════════════════════

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF16A34A);
const _orange = Color(0xFFEA580C);
const _slate = Color(0xFF64748B);

class InterviewsScreen extends StatefulWidget {
  const InterviewsScreen({super.key});

  @override
  State<InterviewsScreen> createState() => _InterviewsScreenState();
}

class _InterviewsScreenState extends State<InterviewsScreen> {
  final _search = TextEditingController();
  List<Interview>? _rows;
  Object? _error;
  bool _loading = false;
  DateTimeRange? _range;
  List<FilterCondition> _conditions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await HrRepository.of(context).interviews();
      if (!mounted) return;
      setState(() {
        _rows = rows.map(Interview.new).toList();
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
      showWebError(context, e, 'Could not load interview candidates.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Interview> get _filtered =>
      filterInterviews(_rows ?? const [], search: _search.text, range: _range, conditions: _conditions);

  void _reset() {
    _search.clear();
    setState(() {
      _range = null;
      _conditions = [];
    });
  }

  Future<void> _openFilters() async {
    final applied = await showInterviewFilterSheet(context, _conditions);
    if (applied != null && mounted) setState(() => _conditions = applied);
  }

  Future<void> _export(bool csv) async {
    final rows = _filtered;
    final saved = await saveTableExport<Interview>(
      csv: csv,
      fileBase: 'interviews-list',
      columns: interviewExportColumns,
      rows: rows,
    );
    if (saved && mounted) {
      showSnack(context, 'Exported ${rows.length} candidate(s) as ${csv ? 'CSV' : 'EXCEL'}.');
    }
  }

  Future<void> _import() async {
    await showInterviewImportSheet(context);
    if (mounted) _load();
  }

  Future<void> _openForm([Interview? row]) async {
    final saved = row == null
        ? await context.push<bool>('/staff/hr/interviews/new')
        : await context.push<bool>('/staff/hr/interviews/${row.id}/edit');
    if (saved == true && mounted) _load();
  }

  Future<void> _changeStatus(Interview row, String next) async {
    try {
      await HrRepository.of(context).updateInterview(row.id, {'status': next});
      if (!mounted) return;
      showSnack(context, 'Status updated to $next.');
      _load();
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not update candidate status.');
      }
    }
  }

  Future<void> _delete(Interview row) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Candidate',
      message: 'Remove ${row.firstName} ${row.lastName} (${row.candidateId}) from interviews?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deleteInterview(row.id);
      if (!mounted) return;
      showSnack(context, 'Candidate ${row.candidateId} removed.');
      _load();
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not delete interview candidate.');
      }
    }
  }

  /// `handleConvertToStaff`.
  Future<void> _convert(Interview row) async {
    if (row.status != 'Selected') {
      showSnack(context, 'Only Selected candidates can be converted to staff.');
      return;
    }
    if (row.convertedToStaff) {
      showSnack(
        context,
        'Already converted as ${row.convertedEmployeeId.isEmpty ? 'staff' : row.convertedEmployeeId}.',
      );
    } else {
      final yes = await confirmAction(
        context,
        title: 'Convert to Staff',
        message:
            'Create an employee record for ${row.firstName} ${row.lastName}? '
            'Candidate details and resume will be prefilled.',
        confirmLabel: 'Convert',
      );
      if (!yes || !mounted) return;
    }
    await context.push('/staff/hr/employees/new', extra: convertToStaffExtra(row));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    // The web: hr-interviews, or the same right on hr-staff.
    bool can(bool Function(String, [String?, String?]) check) =>
        check(ModuleKeys.hr, HrKeys.interviews) || check(ModuleKeys.hr, HrKeys.staff);
    final canCreate = can(p.canCreate);
    final canUpdate = can(p.canUpdate);
    final canDelete = can(p.canDelete);
    final rows = _rows;
    return RequireAccess(
      module: ModuleKeys.hr,
      title: 'Interviews',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Interviews')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            if (canCreate) IconButton(tooltip: 'Import', icon: const Icon(Icons.upload_rounded), onPressed: _import),
            ExportMenuButton(onExport: _export, enabled: rows != null),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Candidate'),
              )
            : null,
        body: rows == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : Builder(
                builder: (context) {
                  final visible = _filtered;
                  final kpi = InterviewKpis(visible);
                  return PagedCardList<Interview>(
                    items: visible,
                    loading: _loading,
                    onRefresh: _load,
                    header: [
                      _filterBar(context),
                      StatGrid(
                        items: [
                          StatItem('Total Candidates', '${kpi.total}', Icons.groups_2_outlined, _orange),
                          StatItem('Interview Started', '${kpi.started}', Icons.assignment_ind_outlined, _blue),
                          StatItem('Selected', '${kpi.selected}', Icons.check_circle_outline_rounded, _green),
                          StatItem('Rejected', '${kpi.rejected}', Icons.cancel_outlined, _slate),
                        ],
                      ),
                    ],
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No interview candidates yet'),
                    itemBuilder: (context, row) => _InterviewCard(
                      row: row,
                      onStatusChange: canUpdate && !(row.convertedToStaff && row.status == 'Selected')
                          ? (next) => _changeStatus(row, next)
                          : null,
                      actions: [
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Candidate', () => _openForm(row)),
                        if (canCreate)
                          SheetAction(
                            Icons.switch_account_outlined,
                            row.convertedToStaff ? 'Open Staff Form' : 'Convert to Staff',
                            () => _convert(row),
                            subtitle: row.status == 'Selected' ? null : 'Only Selected candidates',
                          ),
                        if (canDelete)
                          SheetAction(Icons.delete_outline_rounded, 'Delete', () => _delete(row), destructive: true),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  /// FilterDataBar: search, the interview date range, "Filter Data" (with
  /// the applied-condition count) and Reset.
  Widget _filterBar(BuildContext context) {
    final c = context.panel;
    final active = _conditions.isNotEmpty;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _search,
            builder: (context, value, _) => TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search name, ID, phone, email, role…',
                prefixIcon: Icon(Icons.search_rounded, color: c.textSubtle),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: DateRangeChip(
              range: _range,
              label: 'Interview From – Interview To',
              onChanged: (r) => setState(() => _range = r),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Badge(
                isLabelVisible: active,
                backgroundColor: c.action,
                label: Text('${_conditions.length}'),
                child: IconButton.outlined(
                  tooltip: 'Filter Data (Advanced Conditions)',
                  onPressed: _openFilters,
                  style: IconButton.styleFrom(
                    backgroundColor: active ? c.action : null,
                    foregroundColor: active ? Colors.white : c.textSecondary,
                    side: BorderSide(color: active ? c.action : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 20),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _reset,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Reset'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One table row: Candidate, Applied For, Contact, Interview, Resume,
/// Status, Staff and the actions menu.
class _InterviewCard extends StatelessWidget {
  const _InterviewCard({required this.row, required this.actions, this.onStatusChange});
  final Interview row;
  final List<SheetAction> actions;
  final ValueChanged<String>? onStatusChange;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = row.fullName;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _orange.withValues(alpha: 0.12),
                  border: Border.all(color: _orange.withValues(alpha: 0.25)),
                ),
                child: Text(
                  name.isEmpty ? 'C' : name[0].toUpperCase(),
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: _orange),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? '—' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      row.candidateId,
                      style: AppFonts.mono(size: 11.5, color: _orange, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (actions.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 4), child: ViewOnlyLabel())
              else
                IconButton(
                  tooltip: 'Actions for ${row.firstName} ${row.lastName}',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () =>
                      showActionsSheet(context, title: name.isEmpty ? row.candidateId : name, actions: actions),
                ),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Applied For', row.appliedFor.isEmpty ? '—' : row.appliedFor),
              CardField(
                'Interview',
                '${row.interviewDate.isEmpty ? '—' : row.interviewDate}\n'
                    '${row.interviewMode.isEmpty ? '—' : row.interviewMode}',
              ),
              _labelled(
                context,
                'Resume',
                row.resumeName.isNotEmpty
                    ? Pill(resumeTagLabel(row.resumeName), color: _blue, dense: true)
                    : Text('Not attached', style: AppFonts.panel(size: 12, color: c.textMuted)),
              ),
              _labelled(
                context,
                'Staff',
                row.convertedToStaff
                    ? const Pill('Converted', color: _green, dense: true)
                    : row.status == 'Selected'
                    ? const Pill('Ready', color: _blue, dense: true)
                    : Text('—', style: AppFonts.panel(size: 12, color: c.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: row.mobileNumber.isEmpty ? null : () => launchUrl(Uri.parse('tel:${row.mobileNumber}')),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(RpcIcons.call, size: 13, color: Color(0xFF16A34A)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              row.mobileNumber.isEmpty ? '—' : row.mobileNumber,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (row.emailAddress.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(RpcIcons.mail, size: 13, color: Color(0xFF0284C7)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              row.emailAddress,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 11.5, color: c.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusMenuPill(
                value: row.status.isEmpty ? '—' : row.status,
                options: interviewStatuses,
                colorOf: interviewStatusColor,
                onChanged: onStatusChange,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _labelled(BuildContext context, String label, Widget child) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
        ),
        const SizedBox(height: 3),
        Align(alignment: Alignment.centerLeft, child: child),
      ],
    );
  }
}
