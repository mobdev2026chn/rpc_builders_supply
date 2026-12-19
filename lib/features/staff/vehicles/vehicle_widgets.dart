import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../reports/ops_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';

// Cards, sheets and actions shared by the vehicle screens (web: the
// VehicleList / VehicleExpenses / VehicleReminders tables and their modals).

/// Text colour of an antd preset tag colour (`<Tag color="gold">`).
Color antTagColor(PanelColors c, String name) => switch (name) {
  'gold' => const Color(0xFFD48806),
  'orange' => const Color(0xFFD46B08),
  'green' || 'success' => c.success,
  'cyan' => const Color(0xFF08979C),
  'red' || 'error' => c.danger,
  'volcano' => const Color(0xFFD4380D),
  'purple' => const Color(0xFF722ED1),
  'geekblue' => const Color(0xFF2F54EB),
  'blue' || 'processing' => const Color(0xFF1677FF),
  'warning' => c.warning,
  _ => c.textMuted,
};

/// The web's status badge: Active green, Under Maintenance amber, else grey.
Color vehicleStatusColor(PanelColors c, String status) => switch (status) {
  'Active' => c.success,
  'Under Maintenance' => c.warning,
  _ => c.textMuted,
};

Color severityColor(PanelColors c, String s) => antTagColor(c, severityTagColor(s));

/// Number as JS prints it (80, 102.5).
String plainNum(num v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

/// "Insurance: 12 Mar 2027" / "FC: Expired" / "Insurance: -" — the
/// directory's Compliance Status column (expired = date before now).
class ComplianceTag extends StatelessWidget {
  const ComplianceTag({super.key, required this.label, required this.date, required this.color});
  final String label;
  final DateTime? date;

  /// Antd colour of a valid date (blue for insurance, purple for FC).
  final String color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = date;
    if (d == null) return MiniTag('$label: -', color: c.textSubtle, icon: Icons.shield_outlined);
    if (d.isBefore(DateTime.now())) return MiniTag('$label: Expired', color: c.danger, icon: Icons.gpp_bad_outlined);
    return MiniTag('$label: ${Fmt.date(d)}', color: antTagColor(c, color), icon: Icons.verified_user_outlined);
  }
}

/// FASTag balance tag, red at or below the alert threshold.
class FastagTag extends StatelessWidget {
  const FastagTag({super.key, required this.balance, required this.low, this.showLow = false, this.raw = false});
  final num balance;
  final bool low;

  /// Dashboard table: appends "• Low".
  final bool showLow;

  /// Directory cards view: `₹{tollBalance}` without grouping.
  final bool raw;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final amount = raw ? '₹${plainNum(balance)}' : '₹${Fmt.number(balance)}';
    return Pill('$amount${showLow && low ? ' • Low' : ''}', color: low ? c.danger : c.success, dense: true);
  }
}

/// Row-action menu entries of the directory table.
enum VehicleAction { details, expense, edit, delete }

/// One vehicle as the directory's Table view shows it: details, location &
/// owner, driver, mileage & FASTag, compliance and status, plus the four
/// row actions.
class VehicleCard extends StatelessWidget {
  const VehicleCard({super.key, required this.vehicle, required this.onTap, this.onChanged});
  final Vehicle vehicle;
  final VoidCallback onTap;

  /// Called after an edit / expense / delete from the card menu.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vehicle;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.actionLight, borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.local_shipping_outlined, color: c.action),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        v.vehicleName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Pill(v.vehicleNo, color: antTagColor(c, 'geekblue'), dense: true),
                  ],
                ),
                Text(
                  '${v.brand} ${v.model} • ${v.vehicleType} • ${v.fuelType}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                MiniTag(v.location, color: c.textSecondary, icon: Icons.place_outlined),
                Text('Owner: ${v.ownerName}', style: AppFonts.panel(size: 12, color: c.textMuted)),
                const SizedBox(height: 4),
                MiniTag(
                  [
                    v.assignedDriver.isEmpty ? 'Unassigned' : v.assignedDriver,
                    if (v.driverContact.isNotEmpty) v.driverContact,
                  ].join(' · '),
                  color: c.textSecondary,
                  icon: Icons.person_outline_rounded,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${Fmt.number(v.mileageKm)} KM',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('FASTag: ', style: AppFonts.panel(size: 12, color: c.textMuted)),
                        FastagTag(balance: v.tollBalance, low: v.lowToll),
                      ],
                    ),
                    Pill(v.status, color: vehicleStatusColor(c, v.status), dense: true),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    ComplianceTag(label: 'Insurance', date: v.insuranceExpiryDate, color: 'blue'),
                    ComplianceTag(label: 'FC', date: v.fcExpiryDate, color: 'purple'),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<VehicleAction>(
            tooltip: 'Actions',
            icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
            onSelected: (a) => runVehicleAction(context, v, a, onChanged: onChanged, onDetails: onTap),
            itemBuilder: (_) => const [
              PopupMenuItem(value: VehicleAction.details, child: Text('View Details & Timeline Flow')),
              PopupMenuItem(value: VehicleAction.expense, child: Text('Log Fuel / Service / Renewal Expense')),
              PopupMenuItem(value: VehicleAction.edit, child: Text('Edit Vehicle')),
              PopupMenuItem(value: VehicleAction.delete, child: Text('Delete Vehicle')),
            ],
          ),
        ],
      ),
    );
  }
}

/// One vehicle as the directory's Cards view shows it (name, number and type
/// tags, status, location, driver, mileage, FASTag) with its three actions.
class VehicleGridCard extends StatelessWidget {
  const VehicleGridCard({super.key, required this.vehicle, required this.onTap, this.onChanged});
  final Vehicle vehicle;
  final VoidCallback onTap;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vehicle;
    Widget action(String label, IconData icon, VehicleAction a) => TextButton.icon(
      onPressed: () => runVehicleAction(context, v, a, onChanged: onChanged, onDetails: onTap),
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.vehicleName,
                      style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pill(v.vehicleNo, color: antTagColor(c, 'geekblue'), dense: true),
                        Pill(v.vehicleType, color: antTagColor(c, 'orange'), dense: true),
                      ],
                    ),
                  ],
                ),
              ),
              Pill(v.status, color: v.status == 'Active' ? c.success : c.warning, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          MiniTag(v.location, color: c.textMuted, icon: Icons.place_outlined),
          const SizedBox(height: 4),
          MiniTag(
            'Driver: ${v.assignedDriver.isEmpty ? 'Unassigned' : v.assignedDriver}',
            color: c.textMuted,
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Mileage: ', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
              Text(
                '${Fmt.number(v.mileageKm)} KM',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const Spacer(),
              Text('FASTag: ', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
              // The cards view compares with a flat ₹500, not the vehicle's threshold.
              FastagTag(balance: v.tollBalance, low: v.tollBalance <= 500, raw: true),
            ],
          ),
          const Divider(height: 18),
          Wrap(
            alignment: WrapAlignment.spaceAround,
            children: [
              action('Details & Timeline', Icons.visibility_outlined, VehicleAction.details),
              action('Expense', Icons.account_balance_wallet_outlined, VehicleAction.expense),
              action('Edit', Icons.edit_outlined, VehicleAction.edit),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> runVehicleAction(
  BuildContext context,
  Vehicle v,
  VehicleAction a, {
  VoidCallback? onChanged,
  VoidCallback? onDetails,
}) async {
  final bool changed;
  switch (a) {
    case VehicleAction.details:
      onDetails?.call();
      return;
    case VehicleAction.expense:
      changed = await logVehicleExpense(context, vehicleId: v.id);
    case VehicleAction.edit:
      changed = await context.push<bool>('/staff/vehicles/${v.id}/edit', extra: v) == true;
    case VehicleAction.delete:
      changed = await deleteVehicle(context, v);
  }
  if (changed) onChanged?.call();
}

/// One row of the Expense Tracker table: date, vehicle, category, title &
/// details, odometer, payment mode, amount and receipt, with view / edit /
/// delete actions.
class ExpenseCard extends StatelessWidget {
  const ExpenseCard({super.key, required this.expense, required this.onTap, this.onChanged});
  final VehicleExpense expense;
  final VoidCallback onTap;

  /// Called after an edit / delete from the card menu.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = expense;
    final muted = AppFonts.panel(size: 12, color: c.textMuted);
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.title,
                        style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    Text(
                      Fmt.inr(e.amount),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: c.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(e.expenseType, color: antTagColor(c, expenseTypeTagColor(e.expenseType)), dense: true),
                    Text(e.vehicleNo, style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary)),
                    if (e.vehicleName.isNotEmpty) Text(e.vehicleName, style: muted),
                  ],
                ),
                if (e.fuelLiters > 0)
                  Text(
                    '${plainNum(e.fuelLiters)} Litres @ ₹${plainNum(e.fuelRatePerLiter)}/L • '
                    '${e.fuelStation.isEmpty ? 'Station' : e.fuelStation}',
                    style: muted,
                  ),
                if (e.serviceCenter.isNotEmpty) Text('${e.serviceCategory} • ${e.serviceCenter}', style: muted),
                if (e.notes.isNotEmpty)
                  Text('Note: ${e.notes}', style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    MiniTag(Fmt.date(e.expenseDate), color: c.textMuted, icon: Icons.event_outlined),
                    MiniTag(
                      e.odometerKm != 0 ? '${Fmt.number(e.odometerKm)} KM' : '-',
                      color: c.textMuted,
                      icon: Icons.speed_rounded,
                    ),
                    if (e.paymentMode.isNotEmpty)
                      MiniTag(e.paymentMode, color: c.textMuted, icon: Icons.payments_outlined),
                    if (e.receiptDocument.isNotEmpty)
                      InkWell(
                        onTap: () => openFileUrl(context, e.receiptDocument),
                        child: MiniTag('Bill', color: antTagColor(c, 'blue'), icon: Icons.download_rounded),
                      ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Actions',
            icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
            onSelected: (a) async {
              final bool changed;
              if (a == 'view') {
                onTap();
                return;
              } else if (a == 'edit') {
                changed = await editVehicleExpense(context, e);
              } else {
                changed = await deleteVehicleExpense(context, e);
              }
              if (changed) onChanged?.call();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'view', child: Text('View Full Details')),
              PopupMenuItem(value: 'edit', child: Text('Edit Expense')),
              PopupMenuItem(value: 'delete', child: Text('Delete Expense')),
            ],
          ),
        ],
      ),
    );
  }
}

/// One row of the Reminders & Alerts table: vehicle, alert type, details,
/// severity and status; open alerts get Log Renewal and Resolve.
class ReminderCard extends StatelessWidget {
  const ReminderCard({super.key, required this.reminder, this.onChanged});
  final VehicleReminder reminder;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = reminder;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill(r.vehicleNo, color: antTagColor(c, 'geekblue'), dense: true),
              if (r.vehicleName.isNotEmpty)
                Text(r.vehicleName, style: AppFonts.panel(size: 12, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_icon(r.reminderType), size: 18, color: antTagColor(c, reminderTypeTagColor(r.reminderType))),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.title,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
            ],
          ),
          if (r.description.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(r.description, style: AppFonts.panel(size: 13, color: c.textSecondary)),
          ],
          if (r.dueDate != null) ...[
            const SizedBox(height: 4),
            MiniTag('Due Date: ${Fmt.date(r.dueDate)}', color: c.textMuted, icon: Icons.event_outlined),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Pill(
                r.reminderType.replaceAll('_', ' '),
                color: antTagColor(c, reminderTypeTagColor(r.reminderType)),
                dense: true,
              ),
              Pill(r.severity, color: severityColor(c, r.severity), dense: true),
              Pill(
                r.status,
                color: r.status == 'Resolved'
                    ? c.success
                    : r.status == 'Overdue'
                    ? c.danger
                    : c.warning,
                dense: true,
              ),
            ],
          ),
          if (r.status != 'Resolved') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      // The web opens the expense modal for this vehicle with its
                      // usual defaults (category Petrol / Fuel).
                      if (await logVehicleExpense(context, vehicleId: r.vehicleId)) onChanged?.call();
                    },
                    child: const Text('Log Renewal'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (await resolveReminder(context, r)) onChanged?.call();
                    },
                    icon: const Icon(Icons.task_alt_rounded, size: 18),
                    label: const Text('Resolve'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static IconData _icon(String type) => switch (type) {
    'INSURANCE_EXPIRY' || 'FC_EXPIRY' => Icons.verified_user_outlined,
    'LOW_TOLL_BALANCE' => Icons.account_balance_wallet_outlined,
    'NEXT_SERVICE_DUE' => Icons.build_outlined,
    _ => Icons.warning_amber_rounded,
  };
}

/// Client-side pages like the web tables: "1-10 of 42", page sizes
/// 10 / 25 / 50 / 100.
class ListPager extends StatelessWidget {
  const ListPager({
    super.key,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.onPage,
    this.onPageSize,
  });
  final int total;
  final int page;
  final int pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onPageSize;

  static int pages(int total, int size) => total == 0 ? 1 : (total / size).ceil();

  /// The rows of [page] (clamped to the last page).
  static List<T> slice<T>(List<T> items, int page, int size) {
    final p = page.clamp(0, pages(items.length, size) - 1);
    return items.skip(p * size).take(size).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final last = pages(total, pageSize) - 1;
    final p = page.clamp(0, last);
    final start = total == 0 ? 0 : p * pageSize + 1;
    final end = (p * pageSize + pageSize).clamp(0, total);
    return Row(
      children: [
        Text('$start-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        const Spacer(),
        if (onPageSize != null)
          PopupMenuButton<int>(
            tooltip: 'Rows per page',
            onSelected: onPageSize,
            itemBuilder: (_) => [
              for (final s in const [10, 25, 50, 100]) PopupMenuItem(value: s, child: Text('$s / page')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(
                '$pageSize / page',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ),
          ),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 0 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          '${p + 1}',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
        ),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < last ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Antd `Statistic` card: muted title over a large coloured value.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.title, required this.value, required this.color, this.icon});
  final String title;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 2, style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.textMuted)),
          const SizedBox(height: 4),
          Row(
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: color), const SizedBox(width: 6)],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: color)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Section header with the web card's title and grey subtitle.
class TitledSection extends StatelessWidget {
  const TitledSection({super.key, required this.title, this.subtitle, this.trailing, required this.child});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (subtitle != null) Text(subtitle!, style: AppFonts.panel(size: 12, color: c.textMuted)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

// ─── Actions ─────────────────────────────────────────────────────────────────

/// Opens the expense form; returns true when an expense was recorded.
Future<bool> logVehicleExpense(BuildContext context, {String? vehicleId, String? expenseType}) async {
  final q = <String, String>{'vehicleId': ?vehicleId, 'type': ?expenseType};
  final uri = Uri(path: '/staff/vehicles/expenses/new', queryParameters: q.isEmpty ? null : q);
  return await context.push<bool>(uri.toString()) == true;
}

Future<bool> editVehicleExpense(BuildContext context, VehicleExpense e) async =>
    await context.push<bool>('/staff/vehicles/expenses/${e.id}/edit', extra: e) == true;

Future<bool> deleteVehicle(BuildContext context, Vehicle v) async {
  final ok = await confirmAction(
    context,
    title: 'Delete Vehicle',
    message: 'Delete this vehicle and its full record?',
    confirmLabel: 'Yes, Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return _run(
    context,
    () => VehiclesRepository.of(context).deleteVehicle(v.id),
    success: 'Vehicle removed successfully',
    failure: 'Failed to delete vehicle',
  );
}

Future<bool> deleteVehicleExpense(BuildContext context, VehicleExpense e) async {
  final ok = await confirmAction(
    context,
    title: 'Delete Expense',
    message: 'Delete this expense record?',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return _run(
    context,
    () => VehiclesRepository.of(context).deleteExpense(e.id),
    success: 'Expense record removed successfully',
    failure: 'Failed to delete expense',
  );
}

/// "Resolve / Dismiss Reminder": the alert, optional resolution notes, then
/// PATCH status Resolved.
Future<bool> resolveReminder(BuildContext context, VehicleReminder r) async {
  final notes = TextEditingController();
  final ok = await showPanelSheet<bool>(
    context,
    title: 'Resolve / Dismiss Reminder',
    builder: (ctx) {
      final c = ctx.panel;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                if (r.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(r.description, style: AppFonts.panel(size: 12, color: c.textMuted)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: notes,
            label: 'Resolution Notes / Remarks',
            hint: 'e.g. Policy renewed / Fastag recharged by staff / Inspected at workshop',
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mark as Resolved')),
        ],
      );
    },
  );
  final text = notes.text.trim();
  notes.dispose();
  if (ok != true || !context.mounted) return false;
  return _run(
    context,
    () => VehiclesRepository.of(context).updateReminder(r.id, status: 'Resolved', resolutionNotes: text),
    success: 'Reminder marked as resolved!',
    failure: 'Failed to update reminder',
  );
}

/// POST /vehicles/reminders/sync. The dashboard and the reminders tab show
/// different success toasts, so the caller passes its own.
Future<bool> syncVehicleExpiries(BuildContext context, {required String success}) async {
  try {
    await VehiclesRepository.of(context).syncReminders();
    if (context.mounted) showSnack(context, success);
    return true;
  } catch (_) {
    if (context.mounted) showSnack(context, 'Failed to sync reminders');
    return false;
  }
}

/// Runs [action]; shows [success], or the server message / [failure].
Future<bool> _run(
  BuildContext context,
  Future<void> Function() action, {
  required String success,
  required String failure,
}) async {
  try {
    await action();
    if (context.mounted) showSnack(context, success);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.message.isEmpty ? failure : e.message);
    return false;
  } catch (_) {
    if (context.mounted) showSnack(context, failure);
    return false;
  }
}

/// "Expense Details" (web: ExpenseDetailModal). Returns true when the
/// expense was edited from it.
Future<bool> showExpenseDetail(BuildContext context, VehicleExpense e) async {
  return await showPanelSheet<bool>(
        context,
        title: 'Expense Details',
        builder: (_) => _ExpenseDetail(expense: e),
      ) ==
      true;
}

class _ExpenseDetail extends StatelessWidget {
  const _ExpenseDetail({required this.expense});
  final VehicleExpense expense;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = expense;
    final raw = e.raw;
    String s(String key) => str(raw, [key]);
    num n(String key) => numOr(raw, [key]);
    const section = EdgeInsets.fromLTRB(2, 14, 2, 6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Pill(e.expenseType, color: antTagColor(c, expenseTypeTagColor(e.expenseType))),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'ID: ${str(raw, const ['expenseId', '_id'])}',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.actionLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.actionBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('EXPENSE TITLE', style: AppFonts.panel(size: 11, color: c.textMuted)),
                    Text(e.title, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
                    Text(
                      '${e.vehicleNo} ${e.vehicleName.isEmpty ? '' : '(${e.vehicleName})'}',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('TOTAL AMOUNT', style: AppFonts.panel(size: 11, color: c.textMuted)),
                  Text(
                    '₹${Fmt.number(e.amount)}',
                    style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.action),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        InfoRow('Expense Date', Fmt.date(e.expenseDate), icon: Icons.event_outlined),
        InfoRow('Odometer Reading', n('odometerKm') != 0 ? '${Fmt.number(n('odometerKm'))} KM' : 'Not recorded'),
        InfoRow('Payment Mode', s('paymentMode').isEmpty ? 'Online Transfer / UPI' : s('paymentMode')),
        InfoRow('Invoice / Bill No.', s('invoiceNumber').isEmpty ? 'N/A' : s('invoiceNumber')),
        InfoRow('Logged By', s('createdBy').isEmpty ? 'Admin' : s('createdBy')),
        InfoRow(
          'Receipt Document',
          e.receiptDocument.isEmpty ? 'No attachment' : 'View Attached Bill',
          onTap: e.receiptDocument.isEmpty ? null : () => openFileUrl(context, e.receiptDocument),
        ),
        if (e.isFuel) ...[
          const PanelSectionTitle('Fuel Details', padding: section),
          InfoRow('Fuel Quantity', n('fuelLiters') != 0 ? '${plainNum(n('fuelLiters'))} Litres' : '-'),
          InfoRow('Rate / Litre', n('fuelRatePerLiter') != 0 ? '₹${plainNum(n('fuelRatePerLiter'))}' : '-'),
          InfoRow('Fuel Station', s('fuelStation').isEmpty ? 'Not specified' : s('fuelStation')),
        ],
        if (e.isService) ...[
          const PanelSectionTitle('Service & Workshop Details', padding: section),
          InfoRow('Service Category', s('serviceCategory').isEmpty ? 'Routine Maintenance' : s('serviceCategory')),
          InfoRow('Service Center / Workshop', s('serviceCenter').isEmpty ? 'Not specified' : s('serviceCenter')),
          InfoRow(
            'Next Service Due (KM)',
            n('nextServiceKmDue') != 0 ? '${Fmt.number(n('nextServiceKmDue'))} KM' : '-',
          ),
          InfoRow('Next Service Due Date', e.nextServiceDateDue == null ? '-' : Fmt.date(e.nextServiceDateDue)),
        ],
        if (e.isRenewal) ...[
          const PanelSectionTitle('Renewal Validity Details', padding: section),
          InfoRow('Renewal Category', e.expenseType),
          InfoRow('New Expiry Date', e.newValidUntilDate == null ? '-' : Fmt.date(e.newValidUntilDate)),
        ],
        if (e.notes.isNotEmpty) ...[
          const PanelSectionTitle('Notes & Remarks:', padding: section),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.bgMuted,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.border),
            ),
            child: Text(e.notes, style: AppFonts.panel(size: 13, color: c.textSecondary)),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  final changed = await editVehicleExpense(context, e);
                  if (changed && context.mounted) Navigator.pop(context, true);
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit Expense'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
