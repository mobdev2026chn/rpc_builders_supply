import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';
import 'vehicle_widgets.dart';

class _DetailData {
  _DetailData(this.vehicle, this.expenses, this.reminders);
  final Vehicle vehicle;
  final List<VehicleExpense> expenses;
  final List<VehicleReminder> reminders;

  /// "Total Expenses": the sum of this vehicle's listed expenses.
  num get totalExpenses => expenses.fold<num>(0, (s, e) => s + e.amount);
}

/// /staff/vehicles/:id (web: the Inspect drawer, c7). Pops `true` when
/// something changed so the list refreshes.
class VehicleDetailScreen extends StatefulWidget {
  const VehicleDetailScreen({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  State<VehicleDetailScreen> createState() => _VehicleDetailScreenState();
}

class _VehicleDetailScreenState extends State<VehicleDetailScreen> {
  final _key = GlobalKey<AsyncBuilderState<_DetailData>>();
  bool _changed = false;

  Future<_DetailData> _load() async {
    final repo = VehiclesRepository.of(context);
    final r = await Future.wait([
      repo.vehicle(widget.vehicleId),
      repo.expenses(vehicleId: widget.vehicleId),
      repo.reminders(vehicleId: widget.vehicleId),
    ]);
    return _DetailData(
      (r[0] as VehicleDetail).vehicle,
      r[1] as List<VehicleExpense>,
      r[2] as List<VehicleReminder>,
    );
  }

  Future<void> _reload() async {
    _changed = true;
    await _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.vehicles,
      title: 'Vehicle',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: AsyncBuilder<_DetailData>(
          key: _key,
          load: _load,
          frame: (child) => Scaffold(
            appBar: AppBar(title: const LiveTitle(Text('Vehicle')), flexibleSpace: const AppBarSkyline()),
            body: child,
          ),
          builder: (context, data, reload) => _VehicleDetailView(
            data: data,
            onChanged: _reload,
            onDeleted: () {
              _changed = true;
              Navigator.of(context).pop(true);
            },
          ),
        ),
      ),
    );
  }
}

class _VehicleDetailView extends StatelessWidget {
  const _VehicleDetailView({required this.data, required this.onChanged, required this.onDeleted});
  final _DetailData data;
  final Future<void> Function() onChanged;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = data.vehicle;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(v.vehicleNo.isEmpty ? v.vehicleName : v.vehicleNo)),
flexibleSpace: const AppBarSkyline(),
          actions: [
            // The web drawer's only action; edit / delete are the directory row
            // actions, kept here for the phone.
            IconButton(
              tooltip: 'Log Expense',
              onPressed: () async {
                if (await logVehicleExpense(context, vehicleId: v.id)) onChanged();
              },
              icon: const Icon(Icons.add_card_rounded),
            ),
            PopupMenuButton<VehicleAction>(
              tooltip: 'Actions',
              onSelected: (a) async {
                if (a == VehicleAction.delete) {
                  if (await deleteVehicle(context, v)) onDeleted();
                } else {
                  await runVehicleAction(context, v, a, onChanged: onChanged);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: VehicleAction.edit, child: Text('Edit Vehicle')),
                PopupMenuItem(value: VehicleAction.delete, child: Text('Delete Vehicle')),
              ],
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: c.action,
            tabs: [
              const Tab(text: 'Vehicle Details'),
              const Tab(text: 'Audit Timeline Flow'),
              Tab(text: 'Expenses (${data.expenses.length})'),
              Tab(text: 'Reminders (${data.reminders.length})'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Overview(data: data, onChanged: onChanged),
            _TimelineTab(vehicle: v),
            _ExpensesTab(data: data, onChanged: onChanged),
            _RemindersTab(data: data, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Drawer header and the four summary statistics.
class _Header extends StatelessWidget {
  const _Header({required this.data});
  final _DetailData data;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = data.vehicle;
    Widget stat(String title, String value, Color color, {double size = 17}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: AppFonts.panel(size: size, weight: FontWeight.w700, color: color)),
        ),
      ],
    );
    return PanelCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFEA580C), Color(0xFFF97316)]),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.local_shipping_outlined, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          v.vehicleName,
                          style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary),
                        ),
                        Pill(v.vehicleNo, color: antTagColor(c, 'geekblue'), dense: true),
                      ],
                    ),
                    Text(
                      '${v.brand.isNotEmpty ? '${v.brand} ${v.model}' : v.vehicleType} • ${v.fuelType}',
                      style: AppFonts.panel(size: 13, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: stat('Current Mileage', '${Fmt.number(v.mileageKm)} KM', c.textPrimary)),
              Expanded(
                child: stat('FASTag Balance', '₹${Fmt.number(v.tollBalance)}', v.lowToll ? c.danger : c.success),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: stat('Total Expenses', '₹${Fmt.number(data.totalExpenses)}', c.action)),
              Expanded(
                child: stat(
                  'Status',
                  str(v.raw, const ['status'], 'Active'),
                  v.status == 'Active' ? c.success : c.action,
                  size: 14,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.data, required this.onChanged});
  final _DetailData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final v = data.vehicle;
    String or(String s, [String dash = '-']) => s.isEmpty ? dash : s;
    return RefreshIndicator(
      onRefresh: onChanged,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          _Header(data: data),
          const PanelSectionTitle('Compliance & Validity Status'),
          _ValidityCard(
            title: 'Insurance Validity',
            expiry: v.insuranceExpiryDate,
            footnote: v.insurancePolicyNo.isEmpty
                ? ''
                : 'Policy: ${v.insurancePolicyNo} (${or(v.insuranceProvider, 'Provider')})',
          ),
          const SizedBox(height: 8),
          _ValidityCard(
            title: 'Fitness Certificate (FC)',
            expiry: v.fcExpiryDate,
            footnote: v.fcCertificateNo.isEmpty ? '' : 'Certificate: ${v.fcCertificateNo}',
          ),
          const PanelSectionTitle('Vehicle Specifications & Registry'),
          PanelCard(
            child: Column(
              children: [
                InfoRow('Vehicle Name', v.vehicleName),
                InfoRow('Registration No.', v.vehicleNo),
                InfoRow('Brand & Model', '${or(v.brand)} ${v.model}'.trim()),
                InfoRow('Vehicle Type', v.vehicleType),
                InfoRow('Fuel Type', v.fuelType),
                InfoRow('Current Location', v.location, icon: Icons.place_outlined),
                InfoRow('Owner Name', v.ownerName),
                InfoRow(
                  'Assigned Driver',
                  [
                    v.assignedDriver.isEmpty ? 'Unassigned' : v.assignedDriver,
                    if (v.driverContact.isNotEmpty) '(${v.driverContact})',
                  ].join(' '),
                  icon: Icons.person_outline_rounded,
                  onTap: v.driverContact.isEmpty
                      ? null
                      : () => openContact(context, Uri(scheme: 'tel', path: v.driverContact)),
                ),
                InfoRow('Purchased Date', v.purchaseDate == null ? '-' : Fmt.date(v.purchaseDate)),
                InfoRow('Purchased From', or(v.purchasedFrom)),
                InfoRow('Purchase Price', v.purchasePrice != 0 ? '₹${Fmt.number(v.purchasePrice)}' : '-'),
                InfoRow('Invoice No.', or(v.invoiceNumber)),
                InfoRow('FASTag ID', or(v.fastagId)),
                InfoRow('Min Toll Balance Alert', '₹${plainNum(v.tollBalanceMinAlert)}'),
                InfoRow('Last Service KM', v.lastServiceKm != 0 ? '${Fmt.number(v.lastServiceKm)} KM' : '-'),
                InfoRow(
                  'Next Service Due',
                  v.nextServiceKm != 0
                      ? '${Fmt.number(v.nextServiceKm)} KM'
                      : v.nextServiceDate != null
                      ? Fmt.date(v.nextServiceDate)
                      : '-',
                ),
              ],
            ),
          ),
          const PanelSectionTitle('Document Vault'),
          PanelCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              children: [
                _VaultRow('RC Document', v.rcDocument, const Color(0xFF16A34A)),
                _VaultRow('Insurance Policy', v.insuranceDocument, const Color(0xFF2563EB)),
                _VaultRow('FC Certificate', v.fcDocument, const Color(0xFFEA580C)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ValidityCard extends StatelessWidget {
  const _ValidityCard({required this.title, required this.expiry, required this.footnote});
  final String title;
  final DateTime? expiry;
  final String footnote;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = daysUntil(expiry);
    final color = d == null
        ? c.textMuted
        : d <= 0
        ? c.danger
        : d <= 30
        ? const Color(0xFFF97316)
        : c.success;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              Pill(
                d == null
                    ? 'Not Set'
                    : d <= 0
                    ? 'Expired'
                    : '$d days left',
                color: color,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            expiry == null ? 'No expiry date set' : 'Expires: ${Fmt.date(expiry)}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: validityPercent(d) / 100,
              minHeight: 7,
              backgroundColor: c.bgMuted,
              color: color,
            ),
          ),
          if (footnote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(footnote, style: AppFonts.panel(size: 11, color: c.textMuted)),
          ],
        ],
      ),
    );
  }
}

class _VaultRow extends StatelessWidget {
  const _VaultRow(this.label, this.url, this.color);
  final String label;
  final String url;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ListTile(
      dense: true,
      leading: Icon(Icons.description_outlined, color: url.isEmpty ? c.textSubtle : color),
      title: Text(label),
      subtitle: Text(url.isEmpty ? 'Not Uploaded' : 'View / Download'),
      trailing: url.isEmpty ? null : const Icon(Icons.download_rounded, size: 18),
      onTap: url.isEmpty ? null : () => openFileUrl(context, url),
    );
  }
}

class _TimelineTab extends StatefulWidget {
  const _TimelineTab({required this.vehicle});
  final Vehicle vehicle;

  @override
  State<_TimelineTab> createState() => _TimelineTabState();
}

class _TimelineTabState extends State<_TimelineTab> with AutomaticKeepAliveClientMixin {
  final _key = GlobalKey<AsyncBuilderState<List<VehicleTimelineEntry>>>();

  @override
  bool get wantKeepAlive => true;

  Future<void> _addNote() async {
    final title = TextEditingController();
    final details = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showPanelSheet<bool>(
      context,
      title: 'Add Log Note',
      builder: (ctx) => Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelTextField(
              controller: title,
              label: 'Note Title',
              hint: 'e.g. Battery replaced / Site transfer',
              required: true,
            ),
            const SizedBox(height: 12),
            PanelTextField(
              controller: details,
              label: 'Remarks / Details',
              hint: 'Add detailed observation or audit note...',
              maxLines: 2,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Save Note'),
            ),
          ],
        ),
      ),
    );
    final t = title.text.trim();
    final d = details.text.trim();
    title.dispose();
    details.dispose();
    if (ok != true || !mounted) return;
    try {
      await VehiclesRepository.of(
        context,
      ).addTimelineNote(widget.vehicle.id, title: t, description: d, vehicleNo: widget.vehicle.vehicleNo);
      if (!mounted) return;
      showSnack(context, 'Timeline note logged successfully');
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) showSnack(context, e is ApiException ? e.message : 'Failed to add note');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    return AsyncBuilder<List<VehicleTimelineEntry>>(
      key: _key,
      load: () => VehiclesRepository.of(context).timeline(widget.vehicle.id),
      builder: (context, items, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Chronological Activity & Change History',
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textSecondary),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _addNote,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Log Note'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (items.isEmpty)
              const MessageView(icon: Icons.timeline_rounded, title: 'No timeline events recorded yet.')
            else
              for (final (i, e) in items.indexed) TimelineTile(entry: e, last: i == items.length - 1),
          ],
        ),
      ),
    );
  }
}

/// One audit-timeline event: icon and colour by action type, title, time,
/// description and "Logged by".
class TimelineTile extends StatelessWidget {
  const TimelineTile({super.key, required this.entry, this.last = false});
  final VehicleTimelineEntry entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = entry;
    final (icon, color) = switch (e.actionType) {
      'VEHICLE_CREATED' => (Icons.local_shipping_outlined, const Color(0xFF16A34A)),
      'FUEL_LOGGED' => (Icons.account_balance_wallet_outlined, const Color(0xFFEAB308)),
      'SERVICE_RECORDED' => (Icons.build_outlined, const Color(0xFFEA580C)),
      'INSURANCE_RENEWED' || 'FC_RENEWED' => (Icons.check_circle_outline_rounded, const Color(0xFF2563EB)),
      'TOLL_RECHARGED' => (Icons.account_balance_wallet_outlined, const Color(0xFF0284C7)),
      'STATUS_CHANGED' => (Icons.warning_amber_rounded, const Color(0xFFDC2626)),
      'MILEAGE_UPDATED' => (Icons.speed_rounded, const Color(0xFF7C3AED)),
      _ => (Icons.history_rounded, const Color(0xFF64748B)),
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(icon, size: 16, color: color),
              ),
              if (!last) Expanded(child: Container(width: 2, color: c.borderSubtle)),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                  Text(Fmt.dateTime(e.timestamp), style: AppFonts.panel(size: 11, color: c.textMuted)),
                  if (e.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(e.description, style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.35)),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    'Logged by: ${e.performedBy.isEmpty ? 'Admin' : e.performedBy}',
                    style: AppFonts.panel(size: 11, color: c.textSubtle),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Expenses Logged for this Vehicle": total, then pages of five rows (date,
/// category, title / details, odometer, amount, receipt).
class _ExpensesTab extends StatefulWidget {
  const _ExpensesTab({required this.data, required this.onChanged});
  final _DetailData data;
  final Future<void> Function() onChanged;

  @override
  State<_ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<_ExpensesTab> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final items = widget.data.expenses;
    return RefreshIndicator(
      onRefresh: widget.onChanged,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Expenses Logged for this Vehicle',
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              Text(
                'Total: ₹${Fmt.number(widget.data.totalExpenses)}',
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.action),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const MessageView(icon: Icons.receipt_long_outlined, title: 'No data')
          else ...[
            for (final e in ListPager.slice(items, _page, 5))
              Padding(padding: const EdgeInsets.only(bottom: 8), child: _ExpenseRow(expense: e)),
            ListPager(total: items.length, page: _page, pageSize: 5, onPage: (p) => setState(() => _page = p)),
          ],
        ],
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({required this.expense});
  final VehicleExpense expense;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = expense;
    final muted = AppFonts.panel(size: 12, color: c.textMuted);
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(e.title, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
              ),
              Text(
                '₹${Fmt.number(e.amount)}',
                style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
              ),
            ],
          ),
          if (e.fuelLiters > 0)
            Text(
              '${plainNum(e.fuelLiters)} L @ ₹${plainNum(e.fuelRatePerLiter)}/L • ${e.fuelStation}',
              style: muted,
            ),
          if (e.serviceCenter.isNotEmpty) Text('${e.serviceCategory} • ${e.serviceCenter}', style: muted),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill(
                e.expenseType,
                color: antTagColor(c, expenseTypeTagColor(e.expenseType, withToll: false)),
                dense: true,
              ),
              MiniTag(Fmt.date(e.expenseDate), color: c.textMuted, icon: Icons.event_outlined),
              MiniTag(
                e.odometerKm != 0 ? '${Fmt.number(e.odometerKm)} KM' : '-',
                color: c.textMuted,
                icon: Icons.speed_rounded,
              ),
              if (e.receiptDocument.isNotEmpty)
                InkWell(
                  onTap: () => openFileUrl(context, e.receiptDocument),
                  child: MiniTag('Bill', color: antTagColor(c, 'blue'), icon: Icons.download_rounded),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The vehicle's reminders (every status), coloured by severity.
class _RemindersTab extends StatelessWidget {
  const _RemindersTab({required this.data, required this.onChanged});
  final _DetailData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final items = data.reminders;
    return RefreshIndicator(
      onRefresh: onChanged,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          if (items.isEmpty)
            const MessageView(icon: Icons.notifications_none_rounded, title: 'No active reminders for this vehicle.')
          else
            for (final r in items)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border(
                    left: BorderSide(
                      width: 4,
                      color: r.severity == 'Critical'
                          ? const Color(0xFFEF4444)
                          : r.severity == 'High'
                          ? const Color(0xFFF97316)
                          : const Color(0xFFEAB308),
                    ),
                  ),
                ),
                child: PanelCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title,
                              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                            ),
                            if (r.description.isNotEmpty)
                              Text(r.description, style: AppFonts.panel(size: 13, color: c.textSecondary)),
                            if (r.dueDate != null)
                              Text(
                                'Due Date: ${Fmt.date(r.dueDate)}',
                                style: AppFonts.panel(size: 12, color: c.textMuted),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        r.status,
                        color: r.status == 'Overdue'
                            ? c.danger
                            : r.status == 'Due Soon'
                            ? antTagColor(c, 'orange')
                            : antTagColor(c, 'blue'),
                        dense: true,
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
