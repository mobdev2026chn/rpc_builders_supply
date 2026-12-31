import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../data/models/app_user.dart';
import '../../../../state/auth_controller.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../settings/settings_repository.dart';
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'asset_forms.dart';
import 'assets_models.dart';
import 'assets_widgets.dart';
import 'employee_id_cards_tab.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Asset Management (web: hrmanagement/Assets.jsx, route erp/hr/assets).
// Five lists polled every 10 s (assets, requests, allocations, returns,
// damages & fines); search + "Filter Data" conditions + From/To date range;
// five KPI cards over the filtered assets and fines; tabs Asset Master /
// Asset Requests / Asset Return / Damage & Fine / Asset History; Recent
// Activities, Export, and Add Asset / Report Damage.
// ═══════════════════════════════════════════════════════════════════════════

// The web hard-codes all three as `isSuperAdmin || hasPermission(…) || true`.
const _canCreate = true;
const _canUpdate = true;
const _canDelete = true;

const _tabMaster = 0;
const _tabDamageFine = 3;
const _tabIdCards = 5;

class AssetsScreen extends StatefulWidget {
  const AssetsScreen({super.key});

  @override
  State<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends State<AssetsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 6, vsync: this)..addListener(_onTab);
  final _search = TextEditingController();
  Timer? _poll;

  List<HrAsset>? _assets;
  List<AssetRequestRow> _requests = const [];
  List<AssetAllocationRow> _allocations = const [];
  List<AssetReturnRow> _returns = const [];
  List<DamageFineRow> _damages = const [];
  List<EmployeeIdCardRow> _idCards = const [];
  List<Employee> _employees = const [];
  List<String> _dbCategories = const [];
  CompanyBrandInfo _companyInfo = const CompanyBrandInfo();
  final List<String> _sessionCategories = [];
  Object? _error;
  bool _loading = false;
  bool _busy = false;

  String _q = '';
  DateTimeRange? _range;
  List<FilterCondition> _conditions = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load(withLookups: true);
      _poll = Timer.periodic(const Duration(seconds: 10), (_) => _pollTick());
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tabs
      ..removeListener(_onTab)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  /// `pollingInterval: 10000` — skipped while a sheet or another page is on top.
  void _pollTick() {
    if (!mounted || _busy || ModalRoute.of(context)?.isCurrent != true) return;
    _load(silent: true);
  }

  // ─── Data ───────────────────────────────────────────────────────────────────

  Future<void> _load({bool silent = false, bool withLookups = false}) async {
    if (_busy) return;
    _busy = true;
    if (!silent) setState(() => _loading = true);
    final repo = HrRepository.of(context);
    Object? firstError;
    Future<List<Json>?> guard(Future<List<Json>> call) async {
      try {
        return await call;
      } catch (e) {
        firstError ??= e;
        return null;
      }
    }

    final lookups = withLookups ? _loadLookups(repo) : Future<void>.value();
    final res = await Future.wait([
      guard(repo.hrAssets()),
      guard(repo.hrAssetRequests()),
      guard(repo.assetAllocations()),
      guard(repo.assetReturns()),
      guard(repo.assetDamagesFines()),
      guard(repo.employeeIdCards()),
    ]);
    await lookups;
    _busy = false;
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res[0] != null) _assets = res[0]!.map(HrAsset.new).toList();
      if (res[1] != null) _requests = res[1]!.map(AssetRequestRow.new).toList();
      if (res[2] != null) {
        _allocations = res[2]!.map(AssetAllocationRow.new).toList();
      }
      if (res[3] != null) _returns = res[3]!.map(AssetReturnRow.new).toList();
      if (res[4] != null) _damages = res[4]!.map(DamageFineRow.new).toList();
      if (res[5] != null) _idCards = res[5]!.map(EmployeeIdCardRow.new).toList();
      if (_assets == null && res.every((r) => r == null)) {
        _error = firstError;
      } else {
        _error = null;
        _assets ??= const [];
      }
    });
  }

  /// The employee list and the custom asset categories (not polled on the web).
  Future<void> _loadLookups(HrRepository repo) async {
    try {
      _employees = await repo.employees();
    } catch (_) {
      // The pickers just stay empty, as on the web.
    }
    try {
      final opts = await repo.hrCustomOptions();
      final cats = opts['customAssetCategories'];
      _dbCategories = cats is List ? [for (final c in cats) '$c'] : const [];
    } catch (_) {
      // Defaults and the categories already on assets still show.
    }
    try {
      if (mounted) {
        final inv = await SettingsRepository.of(context).invoice();
        _companyInfo = parseCompanyBrandInfo(inv);
      }
    } catch (_) {
      // Falls back to default RPC branding on the ID card preview.
    }
  }

  Future<void> _refresh() => _load(withLookups: true);

  void _reloadSilently() => _load(silent: true);

  // ─── Derived (the page's useMemo hooks) ──────────────────────────────────────

  List<(String, String)> get _employeeOptions => [for (final e in _employees) (assetEmployeeLabel(e), e.employeeId)];

  List<String> get _categories => mergeAssetCategories(
    assets: _assets ?? const [],
    dbCategories: _dbCategories,
    sessionCategories: _sessionCategories,
  );

  List<AssetFilterField> get _fields =>
      assetFilterFields(employeeOptions: _employeeOptions, categoryOptions: _categories);

  List<HrAsset> get _filteredAssets =>
      filterAssets(_assets ?? const [], search: _q, conditions: _conditions, fields: _fields);

  List<AssetHistoryRow> get _history =>
      buildAssetHistory(allocations: _allocations, returns: _returns, damages: _damages, assets: _assets ?? const []);

  String get _userName {
    final user = context.read<AuthController>().user;
    return user == null ? 'HR / Admin' : str(user.raw, const ['fullName', 'name'], 'HR / Admin');
  }

  bool get _canAddCategory {
    final auth = context.read<AuthController>();
    final user = auth.user ?? AppUser.signedOut(SessionType.staff);
    final p = staffPermissions(context, listen: false);
    return canAddAssetCategory(
      isSuperAdmin: p.isSuperAdmin,
      normDesignation: p.normalizedDesignation,
      roleName: user.roleName,
    );
  }

  // ─── Filters ────────────────────────────────────────────────────────────────

  Future<void> _openConditions() async {
    final next = await showAssetConditionsSheet(context, fields: _fields, applied: _conditions);
    if (next != null && mounted) setState(() => _conditions = next);
  }

  void _resetFilters() {
    _search.clear();
    setState(() {
      _q = '';
      _range = null;
      _conditions = const [];
    });
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  Future<void> _afterSheet(Future<bool> sheet) async {
    if (await sheet && mounted) _reloadSilently();
  }

  void _addCategory(String category) {
    final trimmed = category.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'other') return;
    setState(() {
      if (!_sessionCategories.contains(trimmed)) {
        _sessionCategories.add(trimmed);
      }
    });
    final messenger = context;
    HrRepository.of(context).addHrCustomOption({'type': 'assetCategory', 'value': trimmed}).catchError((Object e) {
      if (messenger.mounted) {
        showWebError(messenger, e, 'Could not save asset category to database.');
      }
      return const <String, dynamic>{};
    });
  }

  void _openAsset([HrAsset? record]) {
    final assets = _assets ?? const <HrAsset>[];
    _afterSheet(
      showAssetFormSheet(
        context,
        title: record == null ? 'Add New Asset' : 'Edit Asset — ${record.assetId}',
        form: AssetFormSheet(
          repo: HrRepository.of(context),
          record: record,
          nextAssetId: nextPrefixedCode(assets.map((a) => a.assetId), 'AST'),
          categories: _categories,
          canAddCategory: _canAddCategory,
          onAddCategory: _addCategory,
        ),
      ),
    );
  }

  Future<void> _deleteAsset(HrAsset a) async {
    try {
      await HrRepository.of(context).deleteHrAsset(a.id);
      if (!mounted) return;
      showSnack(context, 'Asset ${a.assetId} deleted.');
      _reloadSilently();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to delete asset.');
    }
  }

  void _openAccept(AssetRequestRow r) {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Accept & Allocate — ${r.requestCode}',
        form: AcceptAllocateSheet(
          repo: HrRepository.of(context),
          request: r,
          availableAssets: (_assets ?? const []).where((a) => a.isAllocatable).toList(),
        ),
      ),
    );
  }

  Future<void> _rejectRequest(AssetRequestRow r) async {
    if (!await popConfirm(context, title: 'Reject Asset Request') || !mounted) {
      return;
    }
    try {
      await HrRepository.of(context).rejectHrAssetRequest(r.id, {'remarks': 'Rejected by HR'});
      if (!mounted) return;
      showSnack(context, 'Request ${r.requestCode} rejected.');
      _reloadSilently();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to reject request.');
    }
  }

  void _openVerify(AssetReturnRow r, String status) {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Verify Asset Return — ${r.returnId}',
        form: VerifyReturnSheet(repo: HrRepository.of(context), record: r, initialStatus: status),
      ),
    );
  }

  void _openDamage() {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Report Asset Damage / Loss',
        form: ReportDamageSheet(
          repo: HrRepository.of(context),
          nextDamageId: nextPrefixedCode(_damages.map((d) => d.damageId), 'DMG'),
          assets: _assets ?? const [],
          allocations: _allocations,
          employees: _employees,
          userName: _userName,
        ),
      ),
    );
  }

  void _openAssess(DamageFineRow r) {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Assess Damage — ${r.damageId}',
        form: AssessDamageSheet(repo: HrRepository.of(context), record: r, userName: _userName),
      ),
    );
  }

  void _openFine(DamageFineRow r) {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Create Fine / Recovery Record',
        form: CreateFineSheet(
          repo: HrRepository.of(context),
          record: r,
          nextFineId: nextPrefixedCode(_damages.map((d) => d.fineId).where((f) => f.isNotEmpty), 'FIN'),
        ),
      ),
    );
  }

  Future<void> _approveFine(DamageFineRow r) async {
    final yes = await popConfirm(
      context,
      title: 'Approve Fine Recovery',
      description: 'Approve ${m1(r.approvedRecoveryAmount)} recovery? Approved records appear in Salary Deductions.',
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).approveAssetDamageFine(r.id, approveFinePayload(r));
      if (!mounted) return;
      showSnack(context, 'Fine ${r.fineId} approved.');
      _reloadSilently();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to approve fine.');
    }
  }

  Future<void> _rejectFine(DamageFineRow r) async {
    if (!await popConfirm(context, title: 'Reject Fine Recovery') || !mounted) {
      return;
    }
    try {
      await HrRepository.of(context).approveAssetDamageFine(r.id, {'approvalStatus': 'Rejected'});
      if (!mounted) return;
      showSnack(context, 'Fine ${r.fineId} rejected.');
      _reloadSilently();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to reject fine.');
    }
  }

  void _openRecovery(DamageFineRow r) {
    _afterSheet(
      showAssetFormSheet(
        context,
        title: 'Record Recovery — ${r.recoveryId}',
        form: RecordRecoverySheet(repo: HrRepository.of(context), record: r),
      ),
    );
  }

  void _openActivities() {
    final items = recentAssetActivities(allocations: _allocations, returns: _returns, damages: _damages);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _ActivitiesSheet(items: items),
    );
  }

  // ─── Export ─────────────────────────────────────────────────────────────────

  Future<void> _export(bool csv) async {
    final q = _q;
    final int count;
    final bool saved;
    switch (_tabs.index) {
      case _tabMaster:
        final rows = _filteredAssets;
        count = rows.length;
        saved = await saveTableExport<HrAsset>(
          csv: csv,
          fileBase: 'asset-master',
          columns: [
            ('Asset ID', (a) => a.assetId),
            ('Asset Name', (a) => a.assetName),
            ('Category', (a) => a.assetCategory),
            ('Brand', (a) => a.brand),
            ('Model', (a) => a.model),
            ('Serial Number', (a) => a.serialNumber),
            ('Stock (Avail / Total)', (a) => '${a.availableCount} / ${a.stockCount}'),
            ('Purchase Date', (a) => a.purchaseDate),
            ('Purchase Cost', (a) => rawText(a.raw, 'purchaseCost')),
            ('Condition', (a) => a.assetCondition),
            ('Status', (a) => a.assetStatus),
          ],
          rows: rows,
        );
      case 1:
        final rows = filterRequests(_requests, q);
        count = rows.length;
        saved = await saveTableExport<AssetRequestRow>(
          csv: csv,
          fileBase: 'asset-requests',
          columns: [
            ('Request ID', (r) => r.requestCode),
            ('Employee ID', (r) => r.employeeId),
            ('Employee Name', (r) => r.employeeName),
            ('Requested Asset', (r) => r.assetName),
            ('Reason', (r) => r.reason),
            ('Request Date', (r) => r.requestDate),
            ('Status', (r) => r.status),
          ],
          rows: rows,
        );
      case 2:
        final rows = filterReturns(_returns, q);
        count = rows.length;
        saved = await saveTableExport<AssetReturnRow>(
          csv: csv,
          fileBase: 'asset-returns',
          columns: [
            ('Return ID', (r) => r.returnId),
            ('Employee Name', (r) => r.employeeName),
            ('Asset Name', (r) => r.assetName),
            ('Return Date', (r) => r.returnDate),
            ('Condition', (r) => r.returnCondition),
            ('Verification', (r) => r.verificationStatus),
          ],
          rows: rows,
        );
      case _tabDamageFine:
        final rows = filterFines(_damages, q);
        count = rows.length;
        saved = await saveTableExport<DamageFineRow>(
          csv: csv,
          fileBase: 'asset-damage-fine',
          columns: [
            ('Fine ID', (f) => f.fineId),
            ('Recovery ID', (f) => f.recoveryId),
            ('Employee', (f) => f.employeeName),
            ('Damage ID', (f) => f.damageId),
            ('Asset', (f) => f.assetName),
            ('Approved Recovery', (f) => rawText(f.raw, 'approvedRecoveryAmount')),
            ('Recovered', (f) => rawText(f.raw, 'amountRecovered')),
            ('Balance', (f) => rawText(f.raw, 'remainingBalance')),
            ('Approval', (f) => f.approvalStatus),
            ('Recovery Status', (f) => f.recoveryStatus),
          ],
          rows: rows,
        );
      case _tabIdCards:
        final rows = filterEmployeeIdCards(_idCards, search: q);
        count = rows.length;
        saved = await saveTableExport<EmployeeIdCardRow>(
          csv: csv,
          fileBase: 'employee-id-cards',
          columns: [
            ('Card Number', (c) => c.cardNumber),
            ('Employee ID', (c) => c.employeeId),
            ('Employee Name', (c) => c.employeeName),
            ('Designation', (c) => c.designation),
            ('Department', (c) => c.department),
            ('Branch', (c) => c.branch),
            ('Issue Date', (c) => h1(c.issueDate)),
            ('Expiry Date', (c) => c.expiryDate == null ? 'No Expiry' : h1(c.expiryDate)),
            ('Issue Type', (c) => c.issueType),
            ('Status', (c) => c.cardStatus),
          ],
          rows: rows,
        );
      default:
        final rows = filterHistory(_history, search: q, allocationRange: _range);
        count = rows.length;
        saved = await saveTableExport<AssetHistoryRow>(
          csv: csv,
          fileBase: 'asset-history',
          columns: [
            ('Asset ID', (h) => h.assetId),
            ('Asset Name', (h) => h.assetName),
            ('Employee', (h) => h.employeeName),
            ('Allocation Date', (h) => h.allocationDate),
            ('Return Date', (h) => h.returnDate.isEmpty ? '—' : h.returnDate),
            ('Damage History', (h) => h.damageHistory),
            ('Recovery Amount', (h) => amountText(h.recoveryAmount)),
            ('Status', (h) => h.assetStatus),
          ],
          rows: rows,
        );
    }
    if (saved && mounted) {
      showSnack(context, 'Exported $count record(s) as ${csv ? 'CSV' : 'EXCEL'}.');
    }
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final assets = _assets;
    final tab = _tabs.index;
    final showFab = _canCreate && assets != null && (tab == _tabMaster || tab == _tabDamageFine);

    // The page's memos, once per build.
    final fields = _fields;
    final filteredAssets = filterAssets(assets ?? const [], search: _q, conditions: _conditions, fields: fields);
    final filteredRequests = filterRequests(_requests, _q);
    final filteredReturns = filterReturns(_returns, _q);
    final filteredDamages = filterDamages(_damages, _q);
    final filteredFines = filterFines(_damages, _q);
    final filteredHistory = filterHistory(_history, search: _q, allocationRange: _range);
    final kpis = AssetKpis.of(filteredAssets, filteredFines);
    final activityCount = recentAssetActivities(allocations: _allocations, returns: _returns, damages: _damages).length;
    final pendingRequests = filteredRequests.where((r) => r.status == 'Pending').length;

    final header = <Widget>[
      AssetFilterBar(
        search: _search,
        onSearch: (v) => setState(() => _q = v),
        range: _range,
        onRange: (r) => setState(() => _range = r),
        conditionCount: _conditions.length,
        onConditions: _openConditions,
        onReset: _resetFilters,
      ),
      StatGrid(
        items: [
          StatItem('Total Assets', '${kpis.totalAssets}', Icons.laptop_mac_outlined, tagBlue),
          StatItem('Available', '${kpis.availableCount}', Icons.check_circle_outline_rounded, tagSuccess),
          StatItem('Allocated', '${kpis.allocatedCount}', Icons.swap_horiz_rounded, tagPurple),
          StatItem('Under Maintenance', '${kpis.maintenanceCount}', Icons.build_outlined, tagWarning),
          StatItem('Pending Recovery', m1(kpis.pendingRecoveryAmount), Icons.currency_rupee_rounded, tagError),
        ],
      ),
    ];

    Widget tabLabel(IconData icon, String text) => Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 17), const SizedBox(width: 6), Text(text)],
      ),
    );

    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.assets,
      title: 'Asset Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Asset Management')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Recent Activities ($activityCount)',
              onPressed: assets == null ? null : _openActivities,
              icon: Badge(
                isLabelVisible: activityCount > 0,
                backgroundColor: c.action,
                label: Text('$activityCount'),
                child: const Icon(Icons.notifications_none_rounded),
              ),
            ),
            ExportMenuButton(onExport: _export, enabled: assets != null),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              tabLabel(Icons.laptop_mac_outlined, 'Asset Master (${filteredAssets.length})'),
              tabLabel(
                Icons.notifications_none_rounded,
                'Asset Requests ($pendingRequests/${filteredRequests.length})',
              ),
              tabLabel(Icons.undo_rounded, 'Asset Return (${filteredReturns.length})'),
              tabLabel(Icons.warning_amber_rounded, 'Damage & Fine (${filteredDamages.length})'),
              tabLabel(Icons.history_rounded, 'Asset History (${filteredHistory.length})'),
              tabLabel(Icons.badge_outlined, 'Employee ID Cards'),
            ],
          ),
        ),
        floatingActionButton: showFab
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: tab == _tabDamageFine ? _openDamage : () => _openAsset(),
                icon: const Icon(Icons.add_rounded),
                label: Text(tab == _tabDamageFine ? 'Report Damage' : 'Add Asset'),
              )
            : null,
        body: assets == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _refresh))
            : TabBarView(
                controller: _tabs,
                children: [
                  PagedCardList<HrAsset>(
                    items: filteredAssets,
                    loading: _loading,
                    onRefresh: _refresh,
                    header: header,
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No assets found'),
                    itemBuilder: (_, a) => _AssetCard(
                      asset: a,
                      actions: [
                        if (_canUpdate) SheetAction(Icons.edit_outlined, 'Edit', () => _openAsset(a)),
                        if (_canDelete)
                          SheetAction(Icons.delete_outline_rounded, 'Delete', () => _deleteAsset(a), destructive: true),
                      ],
                    ),
                  ),
                  PagedCardList<AssetRequestRow>(
                    items: filteredRequests,
                    loading: _loading,
                    onRefresh: _refresh,
                    header: header,
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No employee asset requests found'),
                    itemBuilder: (_, r) => _RequestCard(
                      row: r,
                      onAccept: _canUpdate && r.status == 'Pending' ? () => _openAccept(r) : null,
                      onReject: _canUpdate && r.status == 'Pending' ? () => _rejectRequest(r) : null,
                    ),
                  ),
                  PagedCardList<AssetReturnRow>(
                    items: filteredReturns,
                    loading: _loading,
                    onRefresh: _refresh,
                    header: header,
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No asset returns found'),
                    itemBuilder: (_, r) {
                      final pending = _canUpdate && r.verificationStatus == 'Pending Verification';
                      return _ReturnCard(
                        row: r,
                        onVerify: pending ? () => _openVerify(r, 'Verified') : null,
                        onReject: pending ? () => _openVerify(r, 'Rejected') : null,
                      );
                    },
                  ),
                  _DamageFineTab(
                    header: header,
                    loading: _loading,
                    onRefresh: _refresh,
                    damages: filteredDamages,
                    fines: filteredFines,
                    damageCard: (d) => _DamageCard(
                      row: d,
                      onAssess: _canUpdate ? () => _openAssess(d) : null,
                      onCreateFine: _canCreate && d.damageAssessment == 'Assessed' ? () => _openFine(d) : null,
                    ),
                    fineCard: (f) {
                      final pending = _canUpdate && f.approvalStatus == 'Pending';
                      return _FineCard(
                        row: f,
                        onApprove: pending ? () => _approveFine(f) : null,
                        onReject: pending ? () => _rejectFine(f) : null,
                        onRecover: _canUpdate && f.approvalStatus == 'Approved' && f.remainingBalance > 0
                            ? () => _openRecovery(f)
                            : null,
                      );
                    },
                  ),
                  PagedCardList<AssetHistoryRow>(
                    items: filteredHistory,
                    loading: _loading,
                    onRefresh: _refresh,
                    header: header,
                    empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No asset history found'),
                    itemBuilder: (_, h) => _HistoryCard(row: h),
                  ),
                  EmployeeIdCardsTab(
                    cards: _idCards,
                    employees: _employees,
                    companyInfo: _companyInfo,
                    repo: HrRepository.of(context),
                    canCreate: _canCreate,
                    canUpdate: _canUpdate,
                    onReload: () => _load(silent: true),
                    onRefresh: _refresh,
                  ),
                ],
              ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Row cards
// ═══════════════════════════════════════════════════════════════════════════

/// A labelled tag cell (the table's `<Tag>` columns).
class _TagField extends StatelessWidget {
  const _TagField(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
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
        if (value.isEmpty)
          Text('—', style: AppFonts.panel(size: 13, color: c.textPrimary))
        else
          Pill(value, color: color, dense: true),
      ],
    );
  }
}

/// Bold name over a muted sub line (the tables' two-line cells).
class _TwoLine extends StatelessWidget {
  const _TwoLine(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
        ),
        if (subtitle.trim().isNotEmpty) Text(subtitle, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
      ],
    );
  }
}

/// Small solid / outlined action button of a card footer.
class _CardButton extends StatelessWidget {
  const _CardButton({required this.label, required this.icon, required this.onPressed, this.color, this.solid = false});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = color ?? c.textPrimary;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
    const pad = EdgeInsets.symmetric(horizontal: 12);
    final text = Text(label, style: AppFonts.panel(size: 13, weight: FontWeight.w600));
    if (solid) {
      return FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: tone,
          minimumSize: const Size(0, 36),
          padding: pad,
          shape: shape,
        ),
        icon: Icon(icon, size: 16),
        label: text,
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: tone,
        side: BorderSide(color: color ?? c.border),
        minimumSize: const Size(0, 36),
        padding: pad,
        shape: shape,
      ),
      icon: Icon(icon, size: 16),
      label: text,
    );
  }
}

/// The danger icon-only button (the web's `<Button danger icon={<StopOutlined/>}>`).
class _StopButton extends StatelessWidget {
  const _StopButton({required this.tooltip, required this.onPressed});
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return IconButton.outlined(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: c.danger,
        side: BorderSide(color: c.danger.withValues(alpha: 0.6)),
        minimumSize: const Size(36, 36),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: const Icon(Icons.block_rounded, size: 17),
    );
  }
}

/// Muted "By …" / status line shown when a row has no actions left.
class _DoneNote extends StatelessWidget {
  const _DoneNote(this.text, [this.remarks = '']);
  final String text;
  final String remarks;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: AppFonts.panel(size: 12, color: c.textMuted)),
        if (remarks.isNotEmpty)
          Text(
            remarks,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 11, color: c.textSubtle),
          ),
      ],
    );
  }
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.asset, required this.actions});
  final HrAsset asset;
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = asset;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(a.assetId)),
              if (a.assetStatus.isNotEmpty) Pill(a.assetStatus, color: assetStatusColor(a.assetStatus), dense: true),
              IconButton(
                tooltip: 'Actions',
                visualDensity: VisualDensity.compact,
                onPressed: () => showActionsSheet(context, title: a.assetName, subtitle: a.assetId, actions: actions),
                icon: const Icon(Icons.more_vert_rounded),
              ),
            ],
          ),
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tagOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.laptop_mac_outlined, size: 20, color: tagOrange),
              ),
              const SizedBox(width: 10),
              Expanded(child: _TwoLine(a.assetName, '${a.brand} · ${a.model}')),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              _TagField('Category', a.assetCategory, tagBlue),
              CardField('Serial No.', a.serialNumber.isEmpty ? '—' : a.serialNumber),
              _TagField(
                'Stock (Avail / Total)',
                a.allocatedCount > 0
                    ? '${a.availableCount}/${a.stockCount} (${a.allocatedCount} out)'
                    : '${a.availableCount}/${a.stockCount}',
                a.availableCount > 0 ? tagSuccess : tagOrange,
              ),
              CardField('Purchase Cost', m1(a.purchaseCost)),
              CardField('Warranty Expiry', h1(a.warrantyExpiryDate)),
              CardField('Condition', a.assetCondition.isEmpty ? '—' : a.assetCondition),
            ],
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.row, required this.onAccept, required this.onReject});
  final AssetRequestRow row;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = row;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(r.requestCode.isEmpty ? '—' : r.requestCode)),
              if (r.status.isNotEmpty) Pill(r.status, color: requestStatusColor(r.status), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          _TwoLine(r.employeeName, '${r.employeeId} · ${r.roleLabel}'),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Requested Asset', r.assetName.isEmpty ? '—' : r.assetName),
              CardField('Request Date', h1(r.requestDate)),
            ],
          ),
          const SizedBox(height: 8),
          CardField('Reason', r.reason.isEmpty ? '—' : r.reason),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 10),
          if (onAccept != null)
            Row(
              children: [
                _CardButton(
                  label: 'Accept & Allocate',
                  icon: Icons.check_rounded,
                  color: tagSuccess,
                  solid: true,
                  onPressed: onAccept!,
                ),
                const SizedBox(width: 8),
                _StopButton(tooltip: 'Reject', onPressed: onReject!),
              ],
            )
          else
            _DoneNote(r.reviewedBy.isNotEmpty ? 'By ${r.reviewedBy}' : (r.status.isEmpty ? '—' : r.status)),
        ],
      ),
    );
  }
}

class _ReturnCard extends StatelessWidget {
  const _ReturnCard({required this.row, required this.onVerify, required this.onReject});
  final AssetReturnRow row;
  final VoidCallback? onVerify;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = row;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(r.returnId)),
              if (r.verificationStatus.isNotEmpty)
                Pill(r.verificationStatus, color: verificationColor(r.verificationStatus), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          _TwoLine(r.employeeName, '${r.employeeId} · ${r.allocationId}'),
          const SizedBox(height: 8),
          _TwoLine(r.assetName, '${r.assetId} · ${r.serialNumber}'),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Return Date', h1(r.returnDate)),
              _TagField('Condition', r.returnCondition, returnConditionColor(r.returnCondition)),
            ],
          ),
          const SizedBox(height: 8),
          CardField('Reason', r.returnReason.isEmpty ? '—' : r.returnReason),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 10),
          if (onVerify != null)
            Row(
              children: [
                _CardButton(
                  label: 'Verify',
                  icon: Icons.check_rounded,
                  color: tagSuccess,
                  solid: true,
                  onPressed: onVerify!,
                ),
                const SizedBox(width: 8),
                _StopButton(tooltip: 'Reject', onPressed: onReject!),
              ],
            )
          else
            _DoneNote(
              r.verifiedBy.isNotEmpty
                  ? 'By ${r.verifiedBy}'
                  : (r.verificationStatus.isEmpty ? '—' : r.verificationStatus),
              r.verificationRemarks,
            ),
        ],
      ),
    );
  }
}

class _DamageCard extends StatelessWidget {
  const _DamageCard({required this.row, required this.onAssess, required this.onCreateFine});
  final DamageFineRow row;
  final VoidCallback? onAssess;
  final VoidCallback? onCreateFine;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = row;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(d.damageId)),
              if (d.damageType.isNotEmpty) Pill(d.damageType, color: tagError, dense: true),
            ],
          ),
          const SizedBox(height: 6),
          _TwoLine(d.employeeName, '${d.employeeId}${d.allocationId.isNotEmpty ? ' · ${d.allocationId}' : ''}'),
          const SizedBox(height: 8),
          _TwoLine(d.assetName, '${d.assetId}${d.serialNumber.isNotEmpty ? ' · ${d.serialNumber}' : ''}'),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Damage Date', h1(d.damageDate)),
              _TagField('Assessment', d.damageAssessment, d.damageAssessment == 'Assessed' ? tagSuccess : tagWarning),
              CardField('Responsibility', d.employeeResponsibility.isEmpty ? '—' : d.employeeResponsibility),
              CardField('Est. Recovery', m1(d.estimatedRecoveryAmount)),
            ],
          ),
          if (onAssess != null || onCreateFine != null) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onAssess != null) _CardButton(label: 'Assess', icon: Icons.build_outlined, onPressed: onAssess!),
                if (onCreateFine != null)
                  _CardButton(
                    label: 'Create Fine',
                    icon: Icons.currency_rupee_rounded,
                    color: tagOrange,
                    solid: true,
                    onPressed: onCreateFine!,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FineCard extends StatelessWidget {
  const _FineCard({required this.row, required this.onApprove, required this.onReject, required this.onRecover});
  final DamageFineRow row;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final f = row;
    final hasActions = onApprove != null || onRecover != null;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText('${f.fineId} / ${f.recoveryId}')),
              if (f.approvalStatus.isNotEmpty)
                Pill(f.approvalStatus, color: approvalColor(f.approvalStatus), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          _TwoLine(f.employeeName, '${f.employeeId} · ${f.damageId}'),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Asset', f.assetName.isEmpty ? '—' : f.assetName),
              CardField('Approved Amt', m1(f.approvedRecoveryAmount)),
              CardField('Recovered', m1(f.amountRecovered)),
              CardField(
                'Balance',
                m1(f.remainingBalance),
                bold: true,
                valueColor: f.remainingBalance > 0 ? tagError : tagSuccess,
              ),
              CardField('Method', f.recoveryMethod.isEmpty ? '—' : f.recoveryMethod),
              _TagField('Recovery Status', f.recoveryStatus, recoveryStatusColor(f.recoveryStatus)),
            ],
          ),
          if (hasActions) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onApprove != null) ...[
                  _CardButton(
                    label: 'Approve',
                    icon: Icons.check_rounded,
                    color: tagSuccess,
                    solid: true,
                    onPressed: onApprove!,
                  ),
                  _StopButton(tooltip: 'Reject', onPressed: onReject!),
                ],
                if (onRecover != null)
                  _CardButton(label: 'Recover', icon: Icons.currency_rupee_rounded, onPressed: onRecover!),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.row});
  final AssetHistoryRow row;

  @override
  Widget build(BuildContext context) {
    final h = row;
    String dash(String v) => v.isEmpty ? '—' : v;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: CodeText(h.assetId)),
              if (h.assetStatus.isNotEmpty) Pill(h.assetStatus, color: assetStatusColor(h.assetStatus), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          _TwoLine(h.assetName, h.employeeName),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Allocation Date', h1(h.allocationDate)),
              CardField('Return Date', h1(h.returnDate)),
              CardField('Previous Employee', dash(h.previousEmployee)),
              CardField('Current Employee', dash(h.currentEmployee)),
              CardField('Alloc. Cond.', dash(h.allocationCondition)),
              CardField('Return Cond.', dash(h.returnCondition)),
              _TagField(
                'Damage History',
                h.damageHistory.isEmpty ? 'None' : h.damageHistory,
                h.hasDamage ? tagError : tagDefault,
              ),
              CardField('Recovery Amt', m1(h.recoveryAmount)),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Damage & Fine tab (two tables of six rows a page)
// ═══════════════════════════════════════════════════════════════════════════

class _DamageFineTab extends StatelessWidget {
  const _DamageFineTab({
    required this.header,
    required this.loading,
    required this.onRefresh,
    required this.damages,
    required this.fines,
    required this.damageCard,
    required this.fineCard,
  });

  final List<Widget> header;
  final bool loading;
  final Future<void> Function() onRefresh;
  final List<DamageFineRow> damages;
  final List<DamageFineRow> fines;
  final Widget Function(DamageFineRow) damageCard;
  final Widget Function(DamageFineRow) fineCard;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget divider(String text) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Row(
        children: [
          SizedBox(width: 18, child: Divider(color: c.border)),
          const SizedBox(width: 8),
          Text(
            text,
            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(color: c.border)),
        ],
      ),
    );
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        children: [
          for (final w in header) ...[w, const SizedBox(height: 10)],
          if (loading) const LinearProgressIndicator(minHeight: 2),
          const InfoAlert(
            message:
                'Damage reports require explicit assessment and fine approval. Only Approved recovery records '
                'appear in Salary Management → Deductions.',
          ),
          const SizedBox(height: 14),
          divider('Damage Reports & Assessment (${damages.length})'),
          PagedBlock<DamageFineRow>(
            items: damages,
            pageSize: 6,
            itemBuilder: (_, d) => damageCard(d),
            empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No damage reports found'),
          ),
          const SizedBox(height: 18),
          divider('Fine & Recovery Tracking (${fines.length})'),
          PagedBlock<DamageFineRow>(
            items: fines,
            pageSize: 6,
            itemBuilder: (_, f) => fineCard(f),
            empty: const TableEmpty(icon: Icons.inbox_outlined, title: 'No fine/recovery records found'),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Recent Asset Activities (the web's drawer + Timeline)
// ═══════════════════════════════════════════════════════════════════════════

class _ActivitiesSheet extends StatelessWidget {
  const _ActivitiesSheet({required this.items});
  final List<AssetActivity> items;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        children: [
          Row(
            children: [
              Icon(Icons.notifications_none_rounded, color: c.action),
              const SizedBox(width: 8),
              Text(
                'Recent Asset Activities',
                style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (items.isEmpty)
            const TableEmpty(icon: Icons.inbox_outlined, title: 'No recent asset activities')
          else
            for (final (i, a) in items.indexed)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 18,
                      child: Column(
                        children: [
                          const SizedBox(height: 4),
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.bgCard,
                              border: Border.all(color: a.color, width: 2),
                            ),
                          ),
                          if (i < items.length - 1) Expanded(child: Container(width: 2, color: c.borderSubtle)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Pill(a.type, color: a.color, dense: true),
                                const SizedBox(width: 6),
                                Text(h1(a.date), style: AppFonts.panel(size: 12, color: c.textMuted)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(a.text, style: AppFonts.panel(size: 13, height: 1.4, color: c.textPrimary)),
                          ],
                        ),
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
