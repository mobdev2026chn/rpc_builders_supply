import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart' show ApiException;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../hr/hr_widgets.dart';
import '../orders/order_widgets.dart' show DateRangeChip;
import '../staff_nav.dart';
import '../users/user_form_screen.dart' show PickerOption, showSearchPicker;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'accounts_models.dart';
import 'accounts_repository.dart';
import 'accounts_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Accounts › Company (live web: AccountCompanies.jsx at /admin/erp/accounts/company)
// Company list with search / company / status / date filters, three KPI
// cards, details, company-wise order details and create / edit / delete.
// ═══════════════════════════════════════════════════════════════════════════

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF16A34A);
const _orange = Color(0xFFEA580C);
const _amber = Color(0xFFD97706);

const companyStatuses = ['Active', 'Inactive'];

/// The web's WX: `₹` + en-IN digits.
String _money(num v) => rupees(v);

/// Outstanding / balance: orange while something is due, green when settled.
Color _dueColor(num v) => v > 0 ? _orange : _green;

class AccountCompaniesScreen extends StatefulWidget {
  const AccountCompaniesScreen({super.key});

  @override
  State<AccountCompaniesScreen> createState() => _AccountCompaniesScreenState();
}

class _AccountCompaniesScreenState extends State<AccountCompaniesScreen> {
  late final AccountsRepository _repo = AccountsRepository.of(context);
  final _search = TextEditingController();

  List<AccountCompany>? _rows;
  Object? _error;
  bool _loading = false;

  String? _companyId;
  String? _status;
  DateTimeRange? _range;
  int _page = 1;
  int _size = 10;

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
      final rows = await _repo.companies(range: _range);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The filtered rows (the web's `we`): company, status, then the search.
  List<AccountCompany> get _filtered => [
    for (final r in _rows ?? const <AccountCompany>[])
      if ((_companyId == null || r.id == _companyId) &&
          (_status == null || r.status == _status) &&
          r.matches(_search.text))
        r,
  ];

  /// Every filter change sends the table back to page 1.
  void _filter(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  void _setRange(DateTimeRange? r) {
    _filter(() => _range = r);
    _load();
  }

  void _reset() {
    _search.clear();
    final reload = _range != null;
    _filter(() {
      _companyId = null;
      _status = null;
      _range = null;
    });
    if (reload) _load();
  }

  /// `user.userType === 'accounts' && !!user.accountCompanyId` — a company's
  /// own accounts login only looks.
  bool get _companyLogin {
    final raw =
        context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
    final linked = raw['accountCompanyId'];
    return str(raw, const ['userType']) == 'accounts' &&
        linked != null &&
        linked != false &&
        linked != '' &&
        linked != 0;
  }

  Future<void> _export({
    required bool csv,
  }) => exportAccountsRows<AccountCompany>(
    context,
    fileBase: 'accounts-companies',
    csv: csv,
    rows: _filtered,
    success:
        'Exported ${_filtered.length} company record(s) as ${csv ? 'CSV' : 'EXCEL'}.',
    columns: [
      ('Company ID', (r) => r.code.isEmpty ? '—' : r.code),
      ('Company Name', (r) => r.name),
      ('Company Email', (r) => r.email),
      ('Phone Number', (r) => r.phone),
      ('GST Number', (r) => r.gst),
      ('Contact Person', (r) => r.contact),
      ('City', (r) => r.city),
      ('Address', (r) => r.address),
      ('Total Amount', (r) => jsNum(r.totalAmount)),
      ('Receivable Amount', (r) => jsNum(r.receivableAmount)),
      ('Total Outstanding', (r) => jsNum(r.totalOutstanding)),
      ('Status', (r) => r.statusLabel),
      ('Description', (r) => r.description),
    ],
  );

  Future<void> _pickCompany() async {
    final picked = await showSearchPicker(
      context,
      title: 'Filter by Company',
      allowClear: _companyId != null,
      options: [
        for (final r in _rows ?? const <AccountCompany>[])
          PickerOption(id: r.id, title: r.name),
      ],
    );
    if (picked == null) return;
    _filter(() => _companyId = picked.isEmpty ? null : picked);
  }

  Future<void> _pickStatus() async {
    final picked = await pickFromList(
      context,
      title: 'Filter by Status',
      options: companyStatuses,
      selected: _status,
    );
    if (picked != null) _filter(() => _status = picked);
  }

  Future<void> _edit([AccountCompany? company]) async {
    final message = await showPanelSheet<String>(
      context,
      title: company == null
          ? 'Create Company'
          : 'Edit Company — ${company.name}',
      builder: (_) => _CompanyForm(
        repo: _repo,
        initial: company,
        nextCode: AccountCompany.nextCode(_rows ?? const []),
      ),
    );
    if (message == null || !mounted) return;
    showSnack(context, message);
    _load();
  }

  Future<void> _delete(AccountCompany r) async {
    if (r.totalOutstanding > 0) {
      showSnack(
        context,
        'Cannot delete "${r.name}". Settle the outstanding balance (${_money(r.totalOutstanding)}) first.',
      );
      return;
    }
    final yes = await confirmAction(
      context,
      title: 'Delete Company',
      message: 'Delete "${r.name}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await _repo.deleteCompany(r.id);
      if (!mounted) return;
      showSnack(context, 'Company "${r.name}" deleted.');
      _load();
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          e is ApiException && e.message.isNotEmpty
              ? e.message
              : 'Failed to delete company.',
        );
      }
    }
  }

  void _orders(AccountCompany r) => showPanelSheet<void>(
    context,
    title: '${r.name.isEmpty ? 'Company' : r.name} — Order Details',
    builder: (_) =>
        _CompanyOrders(repo: _repo, company: r, initialRange: _range),
  );

  Future<void> _details(AccountCompany r) async {
    final openOrders = await showPanelSheet<bool>(
      context,
      title: r.name.isEmpty ? 'Company Details' : r.name,
      builder: (_) => _CompanyDetails(company: r),
    );
    if (openOrders == true && mounted) _orders(r);
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final own = _companyLogin;
    bool allowed(bool Function(String, [String?, String?]) can) =>
        !own &&
        (p.isSuperAdmin ||
            can(ModuleKeys.accounts, AccountsKeys.company) ||
            can(
              ModuleKeys.accounts,
              AccountsKeys.company,
              AccountsKeys.companyList,
            ));
    final canCreate = allowed(p.canCreate);
    final canUpdate = allowed(p.canUpdate);
    final canDelete = allowed(p.canDelete);

    return RequireAccess(
      module: ModuleKeys.accounts,
      submodule: AccountsKeys.company,
      title: 'Company',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Company')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            PopupMenuButton<bool>(
              tooltip: 'Export',
              icon: const Icon(Icons.download_rounded),
              onSelected: (csv) => _export(csv: csv),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: false,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.table_chart_outlined),
                    title: Text('Export Excel'),
                  ),
                ),
                PopupMenuItem(
                  value: true,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.description_outlined),
                    title: Text('Export CSV'),
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Company'),
              )
            : null,
        body: _body(canUpdate: canUpdate, canDelete: canDelete),
      ),
    );
  }

  Widget _body({required bool canUpdate, required bool canDelete}) {
    final c = context.panel;
    if (_rows == null && _error != null && !_loading) {
      return MessageView.error(_error!, onRetry: _load);
    }
    final rows = _filtered;
    final pages = AccountsPager.pageCount(rows.length, _size);
    final page = _page.clamp(1, pages);
    final visible = rows.sublist(
      ((page - 1) * _size).clamp(0, rows.length),
      (page * _size).clamp(0, rows.length),
    );
    num sum(num Function(AccountCompany) f) =>
        rows.fold<num>(0, (t, r) => t + f(r));
    final companyName = _companyId == null
        ? null
        : (_rows ?? const <AccountCompany>[])
              .where((r) => r.id == _companyId)
              .map((r) => r.name)
              .firstOrNull;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          Text(
            'Manage company accounts, contact details, GSTIN, and track company-wise receivables & outstanding.',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          PanelCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SearchBox(
                  controller: _search,
                  hint: 'Search company name, code, phone, GST, city...',
                  onChanged: () => _filter(() {}),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SelectBox(
                        placeholder: 'Filter by Company',
                        value: companyName,
                        icon: Icons.apartment_outlined,
                        onTap: _pickCompany,
                        onClear: () => _filter(() => _companyId = null),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SelectBox(
                        placeholder: 'Filter by Status',
                        value: _status,
                        icon: Icons.toggle_on_outlined,
                        onTap: _pickStatus,
                        onClear: () => _filter(() => _status = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: DateRangeChip(
                          range: _range,
                          label: 'Start Date – End Date',
                          onChanged: _setRange,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _reset,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          StatGrid(
            items: [
              StatItem(
                'Total Amount',
                _money(sum((r) => r.totalAmount)),
                Icons.account_balance_wallet_outlined,
                _blue,
                caption: '${rows.length} Companies',
              ),
              StatItem(
                'Receivable Amount',
                _money(sum((r) => r.receivableAmount)),
                Icons.check_circle_outline_rounded,
                _green,
                caption: 'Collected',
              ),
              StatItem(
                'Total Outstanding',
                _money(sum((r) => r.totalOutstanding)),
                Icons.hourglass_bottom_rounded,
                _orange,
                caption: 'Pending',
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_rows == null)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: LoadingView(),
            )
          else if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: MessageView(
                icon: Icons.apartment_outlined,
                title: 'No companies found',
              ),
            )
          else ...[
            for (final r in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CompanyCard(
                  company: r,
                  onTap: () => _details(r),
                  onOrders: () => _orders(r),
                  onEdit: canUpdate ? () => _edit(r) : null,
                  onDelete: canDelete ? () => _delete(r) : null,
                ),
              ),
            AccountsPager(
              total: rows.length,
              page: page,
              pageSize: _size,
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _size = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Filters ──────────────────────────────────────────────────────────────────

class _SearchBox extends StatelessWidget {
  const _SearchBox({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: (_) => onChanged(),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                ),
        ),
      ),
    );
  }
}

/// A web Select filter: placeholder until chosen, then the choice and a clear ×.
class _SelectBox extends StatelessWidget {
  const _SelectBox({
    required this.placeholder,
    required this.value,
    required this.icon,
    required this.onTap,
    required this.onClear,
  });
  final String placeholder;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = value != null;
    return Material(
      color: active ? c.action.withValues(alpha: 0.07) : c.bgInput,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: active ? c.action : c.borderInput,
          width: active ? 1.3 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 46,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: active ? c.action : c.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value ?? placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 13,
                    weight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? c.textPrimary : c.textSubtle,
                  ),
                ),
              ),
              if (active)
                IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close_rounded, size: 17, color: c.textMuted),
                  onPressed: onClear,
                )
              else ...[
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: c.textMuted,
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Company card ─────────────────────────────────────────────────────────────

/// Active → green tag; anything else → grey (antd `success` / `default`).
class _StatusTag extends StatelessWidget {
  const _StatusTag(this.status);
  final String status;

  @override
  Widget build(BuildContext context) => Pill(
    status,
    color: status == 'Active' ? context.panel.success : context.panel.textMuted,
    dense: true,
  );
}

class _CodeText extends StatelessWidget {
  const _CodeText(this.code, {this.size = 12.5});
  final String code;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    code.isEmpty ? '—' : code,
    style: AppFonts.mono(size: size, weight: FontWeight.w700, color: _orange),
  );
}

class _CompanyCard extends StatelessWidget {
  const _CompanyCard({
    required this.company,
    required this.onTap,
    required this.onOrders,
    this.onEdit,
    this.onDelete,
  });
  final AccountCompany company;
  final VoidCallback onTap;
  final VoidCallback onOrders;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = company;
    final due = r.totalOutstanding > 0;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(
              children: [
                const AccountsRowIcon(Icons.apartment_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CodeText(r.code),
                      const SizedBox(height: 1),
                      Text(
                        r.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(
                          size: 14.5,
                          weight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StatusTag(r.statusLabel),
              ],
            ),
          ),
          if (r.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              r.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ],
          const SizedBox(height: 6),
          MetaLine(
            Icons.person_outline_rounded,
            r.contact.isEmpty ? '—' : r.contact,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: AccountsAmountStrip([
              ('TOTAL AMOUNT', _money(r.totalAmount), null),
              ('RECEIVABLE', _money(r.receivableAmount), _green),
              (
                'OUTSTANDING',
                _money(r.totalOutstanding),
                _dueColor(r.totalOutstanding),
              ),
            ]),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onOrders,
                style: TextButton.styleFrom(
                  foregroundColor: c.action,
                  visualDensity: VisualDensity.compact,
                  textStyle: AppFonts.panel(size: 13, weight: FontWeight.w700),
                ),
                child: const Text('₹ Order Details'),
              ),
              if (onEdit != null)
                IconButton(
                  tooltip: 'Edit',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: c.textSecondary,
                  ),
                  onPressed: onEdit,
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: due
                      ? 'Settle outstanding balance (${_money(r.totalOutstanding)}) before deleting'
                      : 'Delete',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: due ? c.textSubtle : c.danger,
                  ),
                  onPressed: due ? null : onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Small amount cards (details and order dialogs) ───────────────────────────

typedef _Amount = (String label, num value, Color color);

class _AmountCards extends StatelessWidget {
  const _AmountCards(this.cells);
  final List<_Amount> cells;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        for (final (i, (label, value, color)) in cells.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: c.bgCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppFonts.panel(size: 11, color: c.textMuted),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _money(value),
                      style: AppFonts.panel(
                        size: 16,
                        weight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ─── Company details ──────────────────────────────────────────────────────────

/// Pops `true` for "₹ Order Details".
class _CompanyDetails extends StatelessWidget {
  const _CompanyDetails({required this.company});
  final AccountCompany company;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = company;
    String dash(String v) => v.isEmpty ? '—' : v;
    Widget field(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 2),
          value,
        ],
      ),
    );
    Widget text(
      String v, {
      IconData? icon,
      bool strong = false,
      Color? color,
    }) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 15, color: c.textSubtle),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            dash(v),
            style: AppFonts.panel(
              size: 14,
              weight: strong ? FontWeight.w700 : FontWeight.w400,
              color: color ?? c.textPrimary,
            ),
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.code.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(r.code, color: _orange, dense: true),
          ),
          const SizedBox(height: 12),
        ],
        _AmountCards([
          ('Total Amount', r.totalAmount, _blue),
          ('Receivable Amount', r.receivableAmount, _green),
          ('Total Outstanding', r.totalOutstanding, _amber),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field('Company ID', text(r.code, strong: true, color: _orange)),
              field(
                'Status',
                Align(
                  alignment: Alignment.centerLeft,
                  child: _StatusTag(r.statusLabel),
                ),
              ),
              field('Company Name', text(r.name, strong: true)),
              field(
                'Contact Person',
                text(r.contact, icon: Icons.person_outline_rounded),
              ),
              field('Phone Number', text(r.phone, icon: Icons.phone_outlined)),
              field(
                'Company Email',
                text(r.email, icon: Icons.mail_outline_rounded),
              ),
              field('GST Number', text(r.gst)),
              field('City', text(r.city, icon: Icons.location_on_outlined)),
              field('Address', text(r.address)),
              field('Description', text(r.description)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('₹ Order Details'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Company order details ────────────────────────────────────────────────────

class _CompanyOrders extends StatefulWidget {
  const _CompanyOrders({
    required this.repo,
    required this.company,
    this.initialRange,
  });
  final AccountsRepository repo;
  final AccountCompany company;

  /// The list's date range: the dialog starts with it.
  final DateTimeRange? initialRange;

  @override
  State<_CompanyOrders> createState() => _CompanyOrdersState();
}

class _CompanyOrdersState extends State<_CompanyOrders> {
  late DateTimeRange? _range = widget.initialRange;
  String _query = '';
  List<CompanyOrder>? _orders;
  Object? _error;
  bool _loading = false;
  int _page = 1;
  int _size = 10;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await widget.repo.companyOrders(
        widget.company.id,
        range: _range,
      );
      if (!mounted) return;
      setState(() {
        _orders = list;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rows = [
      for (final o in _orders ?? const <CompanyOrder>[])
        if (o.matches(_query)) o,
    ];
    num sum(num Function(CompanyOrder) f) =>
        rows.fold<num>(0, (t, o) => t + f(o));
    final balance = sum((o) => o.balanceAmount);
    final pages = AccountsPager.pageCount(rows.length, _size);
    final page = _page.clamp(1, pages);
    final visible = rows.sublist(
      ((page - 1) * _size).clamp(0, rows.length),
      (page * _size).clamp(0, rows.length),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.company.code.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(widget.company.code, color: c.textMuted, dense: true),
          ),
          const SizedBox(height: 12),
        ],
        _AmountCards([
          ('Total Amount', sum((o) => o.totalAmount), _blue),
          ('Receivable (Paid)', sum((o) => o.paidAmount), _green),
          ('Balance (Outstanding)', balance, _dueColor(balance)),
        ]),
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() {
            _query = v;
            _page = 1;
          }),
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Search by order #, customer name, phone, status...',
            prefixIcon: Icon(Icons.search_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: DateRangeChip(
            range: _range,
            label: 'From Date – To Date',
            onChanged: (r) {
              setState(() {
                _range = r;
                _page = 1;
              });
              _load();
            },
          ),
        ),
        const SizedBox(height: 10),
        if (_orders == null && _error != null && !_loading)
          MessageView.error(_error!, onRetry: _load)
        else if (_orders == null || (_loading && rows.isEmpty))
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: LoadingView(),
          )
        else if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: MessageView(
              icon: Icons.receipt_long_outlined,
              title: 'No orders found for this company',
            ),
          )
        else ...[
          for (final o in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _OrderRow(order: o),
            ),
          AccountsPager(
            total: rows.length,
            page: page,
            pageSize: _size,
            onPage: (p) => setState(() => _page = p),
            onPageSize: (s) => setState(() {
              _size = s;
              _page = 1;
            }),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});
  final CompanyOrder order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _CodeText(o.orderNumber, size: 13)),
              Text(
                webDate(o.createdAt),
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.customerName.isEmpty ? '—' : o.customerName,
                      style: AppFonts.panel(
                        size: 13,
                        weight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    if (o.customerPhone.isNotEmpty)
                      Text(
                        o.customerPhone,
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(
                o.status.isEmpty ? 'Pending' : o.status,
                color: c.textMuted,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          AccountsAmountStrip([
            ('TOTAL', _money(o.totalAmount), null),
            ('PAID', _money(o.paidAmount), _green),
            ('BALANCE', _money(o.balanceAmount), _dueColor(o.balanceAmount)),
          ]),
        ],
      ),
    );
  }
}

// ─── Create / edit ────────────────────────────────────────────────────────────

/// Saves through the API and pops the success message.
class _CompanyForm extends StatefulWidget {
  const _CompanyForm({
    required this.repo,
    required this.nextCode,
    this.initial,
  });
  final AccountsRepository repo;
  final String nextCode;
  final AccountCompany? initial;

  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm> {
  final _form = GlobalKey<FormState>();
  late final AccountCompany? _i = widget.initial;
  late final _code = TextEditingController(
    text: _i == null ? widget.nextCode : (_i.code.isEmpty ? '—' : _i.code),
  );
  late final _name = TextEditingController(text: _i?.name ?? '');
  late final _email = TextEditingController(text: _i?.email ?? '');
  late final _phone = TextEditingController(text: _i?.phone ?? '');
  late final _gst = TextEditingController(text: _i?.gst ?? '');
  late final _contact = TextEditingController(text: _i?.contact ?? '');
  late final _city = TextEditingController(text: _i?.city ?? '');
  late final _address = TextEditingController(text: _i?.address ?? '');
  late final _description = TextEditingController(text: _i?.description ?? '');
  late String? _status = _i == null ? 'Active' : _i.statusLabel;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _code,
      _name,
      _email,
      _phone,
      _gst,
      _contact,
      _city,
      _address,
      _description,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final body = <String, dynamic>{
      'companyName': _name.text.trim(),
      'companyEmail': _email.text.trim(),
      'phoneNumber': _phone.text.replaceAll(RegExp(r'\D'), '').trim(),
      'gstNumber': _gst.text.trim().toUpperCase(),
      'contactPerson': _contact.text.trim(),
      'address': _address.text.trim(),
      'city': _city.text.trim(),
      'status': _status ?? 'Active',
      'description': _description.text.trim(),
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final i = _i;
      if (i != null) {
        await widget.repo.updateCompany(i.id, body);
      } else {
        await widget.repo.createCompany(body);
      }
      if (!mounted) return;
      Navigator.pop(
        context,
        'Company "${body['companyName']}" ${i != null ? 'updated' : 'created'} successfully.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException && e.message.isNotEmpty
            ? e.message
            : 'Failed to save company.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    const gap = SizedBox(height: 12);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(
            controller: _code,
            label: 'Company ID',
            readOnly: true,
            icon: Icons.tag_rounded,
          ),
          gap,
          PanelTextField(
            controller: _name,
            label: 'Company Name',
            hint: 'Enter company name',
            icon: Icons.apartment_outlined,
            required: true,
          ),
          gap,
          PanelTextField(
            controller: _email,
            label: 'Company Email',
            hint: 'Enter company email',
            icon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: Validators.email,
          ),
          gap,
          PanelTextField(
            controller: _phone,
            label: 'Phone Number',
            hint: 'Enter 10-digit phone number',
            icon: Icons.phone_outlined,
            required: true,
            maxLength: 10,
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^\d{10}$').hasMatch(v)
                ? null
                : 'Enter a valid 10-digit phone number',
          ),
          gap,
          PanelTextField(
            controller: _gst,
            label: 'GST Number',
            hint: 'e.g. 33AABCU9603R1ZM',
            maxLength: 15,
          ),
          gap,
          PanelTextField(
            controller: _contact,
            label: 'Contact Person',
            hint: 'Enter contact person name',
            icon: Icons.person_outline_rounded,
            required: true,
          ),
          gap,
          PanelTextField(
            controller: _city,
            label: 'City',
            hint: 'Enter city',
            icon: Icons.location_on_outlined,
          ),
          gap,
          PanelDropdown<String>(
            label: 'Status',
            hint: 'Select status',
            value: _status,
            items: companyStatuses,
            required: true,
            onChanged: (v) => setState(() => _status = v),
          ),
          gap,
          PanelTextField(
            controller: _address,
            label: 'Address',
            hint: 'Enter full company address',
            maxLines: 2,
          ),
          gap,
          PanelTextField(
            controller: _description,
            label: 'Description',
            hint: 'Optional notes or company description',
            maxLines: 2,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: AppFonts.panel(size: 13, color: c.danger)),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    // The web's edt: orange #ea580c.
                    backgroundColor: c.action,
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_i == null ? 'Create Company' : 'Update Company'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
