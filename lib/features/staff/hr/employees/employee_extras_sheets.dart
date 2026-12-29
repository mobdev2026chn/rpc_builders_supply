import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/json.dart';
import '../../../../data/models/app_user.dart';
import '../../../../widgets/common.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_widgets.dart';
import 'employee_models.dart';
import 'employee_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Employee Management extras ported from Web Employees.jsx & EmployeeDetail.jsx:
//  • Salary Bank Details Reminder modal + due-check helpers
//  • Period Target modal
//  • Employee Detail -> Salary & Incentives tab
// ═══════════════════════════════════════════════════════════════════════════

const _salaryBankPrefsKey = 'hr_salary_bank_reminder_v1';

const _salaryBankFields = <(String key, String label)>[
  ('accountHolderName', 'Account holder name'),
  ('bankName', 'Bank name'),
  ('accountNumber', 'Account number'),
  ('ifscCode', 'IFSC code'),
];

const _currentStatuses = {'active', 'probation', 'on leave'};

bool canManageSalaryBankReminder(AppUser user) {
  final role = user.roleName.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
  final desig = user.designation.trim().toLowerCase();
  return role == 'superadmin' || desig == 'hr' || role.startsWith('hr') || role.contains('humanresources');
}

List<String> missingSalaryBankFields(Employee e) => [
  for (final f in _salaryBankFields)
    if (str(e.raw, [f.$1]).trim().isEmpty) f.$2,
];

List<({Employee employee, List<String> missing})> employeesMissingSalaryBank(List<Employee> employees) {
  final out = <({Employee employee, List<String> missing})>[];
  for (final e in employees) {
    final st = str(e.raw, const ['employmentStatus', 'status']).trim().toLowerCase();
    if (!_currentStatuses.contains(st)) continue;
    final missing = missingSalaryBankFields(e);
    if (missing.isNotEmpty) out.add((employee: e, missing: missing));
  }
  return out;
}

typedef DueSalaryBankEmployee = ({
  Employee employee,
  List<String> missing,
  DateTime joinDate,
  int daysSinceJoining,
  String notificationKey,
});

List<DueSalaryBankEmployee> dueSalaryBankEmployees(
  List<Employee> employees,
  SalaryBankReminderSchedule schedule,
  DateTime now,
) {
  if (!schedule.enabled) return const [];
  final parts = schedule.time.split(':');
  final hh = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9).clamp(0, 23) : 9;
  final mm = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;
  final nowHm = '${'${now.hour}'.padLeft(2, '0')}:${'${now.minute}'.padLeft(2, '0')}';
  final targetHm = '${'$hh'.padLeft(2, '0')}:${'$mm'.padLeft(2, '0')}';
  if (nowHm.compareTo(targetHm) < 0) return const [];

  final already = schedule.notifiedEmployeeKeys.toSet();
  final today = DateUtils.dateOnly(now);
  final out = <DueSalaryBankEmployee>[];
  for (final item in employeesMissingSalaryBank(employees)) {
    final joinDate = dateOrNull(item.employee.raw, const ['joiningDate', 'dateOfJoining', 'createdAt']);
    if (joinDate == null) continue;
    final days = today.difference(DateUtils.dateOnly(joinDate)).inDays;
    if (days < schedule.daysAfterJoining) continue;
    final empKey = item.employee.employeeId.isNotEmpty ? item.employee.employeeId : item.employee.id;
    final notificationKey = '$empKey:${DateFormat('yyyy-MM-dd').format(joinDate)}:${schedule.daysAfterJoining}';
    if (already.contains(notificationKey)) continue;
    out.add((
      employee: item.employee,
      missing: item.missing,
      joinDate: joinDate,
      daysSinceJoining: days,
      notificationKey: notificationKey,
    ));
  }
  return out;
}

class SalaryBankReminderSchedule {
  const SalaryBankReminderSchedule({
    this.enabled = false,
    this.daysAfterJoining = 7,
    this.time = '09:00',
    this.notifiedEmployeeKeys = const [],
  });

  final bool enabled;
  final int daysAfterJoining;
  final String time;
  final List<String> notifiedEmployeeKeys;

  Json toJson() => {
    'enabled': enabled,
    'daysAfterJoining': daysAfterJoining,
    'time': time,
    'notifiedEmployeeKeys': notifiedEmployeeKeys,
  };

  factory SalaryBankReminderSchedule.fromJson(Json raw) => SalaryBankReminderSchedule(
    enabled: raw['enabled'] == true,
    daysAfterJoining: (numOr(raw, const ['daysAfterJoining']).toInt()).clamp(1, 365),
    time: RegExp(r'^\d{1,2}:\d{2}$').hasMatch(str(raw, const ['time'])) ? str(raw, const ['time']) : '09:00',
    notifiedEmployeeKeys: [
      for (final k in (raw['notifiedEmployeeKeys'] is List ? raw['notifiedEmployeeKeys'] as List : const [])) '$k',
    ],
  );

  static Future<SalaryBankReminderSchedule> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_salaryBankPrefsKey);
      if (text == null || text.trim().isEmpty) return const SalaryBankReminderSchedule();
      final decoded = jsonDecode(text);
      if (decoded is Map) return SalaryBankReminderSchedule.fromJson(asJson(decoded));
    } catch (_) {}
    return const SalaryBankReminderSchedule();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_salaryBankPrefsKey, jsonEncode(toJson()));
  }
}

/// Resolves an employee's linked salary structure (preferring Active).
Json? resolveEmployeeSalaryStructure(Employee employee, List<Json> salaryStructures) {
  final empId = employee.employeeId;
  if (empId.isEmpty) return null;
  for (final s in salaryStructures) {
    if (str(s, const ['employeeId']) == empId && str(s, const ['salaryStatus']) == 'Active') return s;
  }
  for (final s in salaryStructures) {
    if (str(s, const ['employeeId']) == empId) return s;
  }
  return null;
}

/// Resolves an employee's linked incentive template (`employee.incentiveTemplate`
/// or `incentiveTemplateId` / salary structure / `assignedEmployees`).
Json? resolveEmployeeIncentiveTemplate(
  Employee employee, {
  Json? salaryStructure,
  List<Json> incentives = const [],
}) {
  final inline = employee.raw['incentiveTemplate'];
  if (inline is Map && inline.isNotEmpty) return asJson(inline);

  final empId = employee.employeeId;
  final tplId = str(employee.raw, const ['incentiveTemplateId']).isNotEmpty
      ? str(employee.raw, const ['incentiveTemplateId'])
      : (salaryStructure == null ? '' : str(salaryStructure, const ['incentiveTemplateId']));
  if (tplId.isNotEmpty) {
    for (final i in incentives) {
      if (str(i, const ['incentiveId']) == tplId || str(i, const ['id', '_id']) == tplId) return i;
    }
  }
  if (empId.isNotEmpty) {
    for (final i in incentives) {
      final assigned = i['assignedEmployees'];
      if (assigned is List && assigned.any((e) => '$e' == empId)) return i;
      if (str(i, const ['employeeId']) == empId) return i;
    }
  }
  return null;
}

String _format12h(TimeOfDay t) {
  final p = t.period == DayPeriod.am ? 'AM' : 'PM';
  final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
  return '${'$h'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')} $p';
}

// ─── Salary Bank Details Reminder Sheet ──────────────────────────────────────

Future<bool?> showSalaryBankReminderSheet(BuildContext context, List<Employee> employees) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _SalaryBankReminderSheet(employees: employees),
  );
}

Future<void> showDueSalaryBankReminderDialog(
  BuildContext context, {
  required List<DueSalaryBankEmployee> due,
  required int daysAfterJoining,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final c = ctx.panel;
      return AlertDialog(
        title: Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: c.action, size: 20),
            const SizedBox(width: 8),
            const Expanded(child: Text('Salary Account Completion Reminder')),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.warning.withValues(alpha: c.isDark ? 0.16 : 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.warning.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Salary bank details are still incomplete',
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'These employees have reached $daysAfterJoining days from their joining date and still need '
                        'to submit their salary account details.',
                        style: AppFonts.panel(size: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final item in due)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PanelCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.employee.fullName,
                                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                                ),
                              ),
                              Text(
                                item.employee.employeeId,
                                style: AppFonts.mono(size: 11.5, color: empOrange),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Joined ${Fmt.date(item.joinDate)} • ${item.daysSinceJoining} day(s) ago',
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [for (final f in item.missing) EmpTag(f, color: empAmber)],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

class _SalaryBankReminderSheet extends StatefulWidget {
  const _SalaryBankReminderSheet({required this.employees});
  final List<Employee> employees;

  @override
  State<_SalaryBankReminderSheet> createState() => _SalaryBankReminderSheetState();
}

class _SalaryBankReminderSheetState extends State<_SalaryBankReminderSheet> {
  final _form = GlobalKey<FormState>();
  final _days = TextEditingController(text: '7');
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  SalaryBankReminderSchedule _schedule = const SalaryBankReminderSchedule();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final s = await SalaryBankReminderSchedule.load();
    if (!mounted) return;
    final parts = s.time.split(':');
    final hh = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9).clamp(0, 23) : 9;
    final mm = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;
    setState(() {
      _schedule = s;
      _days.text = '${s.daysAfterJoining}';
      _time = TimeOfDay(hour: hh, minute: mm);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final daysVal = (int.tryParse(_days.text.trim()) ?? 7).clamp(1, 365);
    final timeVal = '${'${_time.hour}'.padLeft(2, '0')}:${'${_time.minute}'.padLeft(2, '0')}';
    final next = SalaryBankReminderSchedule(
      enabled: true,
      daysAfterJoining: daysVal,
      time: timeVal,
      notifiedEmployeeKeys: _schedule.notifiedEmployeeKeys,
    );
    await next.save();
    if (!mounted) return;
    showSnack(context, 'Salary bank reminder schedule saved.');
    Navigator.of(context).pop(true);
  }

  Future<void> _disable() async {
    final next = SalaryBankReminderSchedule(
      enabled: false,
      daysAfterJoining: _schedule.daysAfterJoining,
      time: _schedule.time,
      notifiedEmployeeKeys: _schedule.notifiedEmployeeKeys,
    );
    await next.save();
    if (!mounted) return;
    setState(() => _schedule = next);
    showSnack(context, 'Salary bank reminder disabled.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final missingList = employeesMissingSalaryBank(widget.employees);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: _loading
          ? const SizedBox(height: 180, child: LoadingView())
          : SingleChildScrollView(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notifications_active_outlined, color: c.action, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Salary Bank Details Reminder',
                            style: AppFonts.panel(size: 16.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.info.withValues(alpha: c.isDark ? 0.14 : 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: c.info.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${missingList.length} current employee(s) need salary bank details',
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Choose when to remind after an employee joins. A popup appears only if salary bank details '
                            'are still incomplete. This reminder runs while the Employees page is open.',
                            style: AppFonts.panel(size: 12, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _days,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(3),
                            ],
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 1 || n > 365) return 'Enter 1 to 365 days';
                              return null;
                            },
                            decoration: const InputDecoration(
                              labelText: 'Remind after joining (days)',
                              suffixText: 'Days',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: _pickTime,
                            borderRadius: BorderRadius.circular(10),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Reminder time',
                                prefixIcon: Icon(Icons.access_time_rounded, size: 18),
                                isDense: true,
                              ),
                              child: Text(_format12h(_time), style: AppFonts.panel(size: 13.5, color: c.textPrimary)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _schedule.enabled ? _disable : null,
                          child: const Text('Disable Reminder'),
                        ),
                        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                        FilledButton(
                          onPressed: _save,
                          style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                          child: const Text('Save Reminder'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Employees missing salary account details',
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    if (missingList.isEmpty)
                      Text(
                        'All current employees have salary bank details.',
                        style: AppFonts.panel(size: 12.5, color: c.textMuted),
                      )
                    else
                      for (final item in missingList)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PanelCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.employee.fullName,
                                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                                          ),
                                          if (item.employee.employeeId.isNotEmpty)
                                            Text(
                                              item.employee.employeeId,
                                              style: AppFonts.mono(size: 11, color: empOrange),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      item.employee.employmentStatus.isEmpty ? 'Active' : item.employee.employmentStatus,
                                      style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    for (final f in item.missing) EmpTag(f, color: empAmber),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
    );
  }
}

// ─── Period Target Modal ─────────────────────────────────────────────────────

Future<void> showPeriodTargetSheet(BuildContext context, Employee employee, {Json? template}) {
  final tpl = template ?? resolveEmployeeIncentiveTemplate(employee);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) {
      final c = ctx.panel;
      final empName = employee.fullName;
      final period = tpl != null && str(tpl, const ['calculationPeriod']).isNotEmpty
          ? str(tpl, const ['calculationPeriod'])
          : '45 Days';

      final fallbackTypes = tpl == null
          ? const <String>[]
          : (tpl['incentiveTypes'] is List && (tpl['incentiveTypes'] as List).isNotEmpty
                ? [for (final t in tpl['incentiveTypes'] as List) '$t'.trim()].where((e) => e.isNotEmpty).toList()
                : (str(tpl, const ['incentiveType']).isNotEmpty
                      ? str(tpl, const ['incentiveType']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
                      : const ['Payment Received']));

      final grouped = <String, ({num targetQty, num achievedQty, double amount})>{};
      if (tpl != null) {
        for (final item in asJsonList(tpl['categoryItems'])) {
          final typeName = str(item, const ['incentiveType']).isNotEmpty
              ? str(item, const ['incentiveType'])
              : (fallbackTypes.isNotEmpty ? fallbackTypes.first : 'Payment Received');
          final prev = grouped[typeName] ?? (targetQty: 0, achievedQty: 0, amount: 0.0);
          grouped[typeName] = (
            targetQty: prev.targetQty + numOr(item, const ['targetUnits']),
            achievedQty: prev.achievedQty + numOr(item, const ['achievedUnits']),
            amount: prev.amount + numOr(item, const ['inValue']).toDouble(),
          );
        }
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Period Target — $empName (${employee.employeeId}) • $period',
                style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 12),
              if (tpl == null)
                const PanelCard(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text('No incentive template linked to this employee\'s salary structure'),
                    ),
                  ),
                )
              else ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    EmpTag(
                      '${str(tpl, const ['incentiveId'])} · ${str(tpl, const ['templateName']).isEmpty ? str(tpl, const ['incentiveId']) : str(tpl, const ['templateName'])}',
                      color: empPurple,
                    ),
                    EmpTag(period, color: empOrange),
                    Text(
                      'Total Incentive: ${m1(numOr(tpl, const ['incentiveAmount']))}',
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: empGreen),
                    ),
                  ],
                ),
                if (tpl['customerTypeTargets'] is List && (tpl['customerTypeTargets'] as List).isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ct in asJsonList(tpl['customerTypeTargets']))
                        EmpTag(
                          '${str(ct, const ['incentiveType']).isNotEmpty ? '${str(ct, const ['incentiveType'])} · ' : ''}${str(ct, const ['customerType'])}: ${numOr(ct, const ['targetCount']).toInt()}',
                          color: empBlue,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (grouped.isEmpty)
                  Text('No period target data', style: AppFonts.panel(size: 13, color: c.textMuted))
                else
                  for (final entry in grouped.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PanelCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            EmpTag(entry.key, color: empPurple),
                            const SizedBox(height: 8),
                            CardFieldGrid(
                              children: [
                                CardField('Target Quantity', '${entry.value.targetQty}'),
                                CardField('Achieved Quantity', '${entry.value.achievedQty}', bold: true),
                                CardField(
                                  'Amount',
                                  m1(entry.value.amount),
                                  valueColor: empGreen,
                                  bold: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

// ─── Employee Detail -> Salary & Incentives Tab ──────────────────────────────

class EmployeeSalaryIncentivesTab extends StatelessWidget {
  const EmployeeSalaryIncentivesTab({
    super.key,
    required this.employee,
    this.salaryStructure,
    this.incentiveTemplate,
  });

  final Employee employee;
  final Json? salaryStructure;
  final Json? incentiveTemplate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final struct = salaryStructure;
    final tpl = incentiveTemplate;

    final salType = str(employee.raw, const ['salaryType']).isNotEmpty
        ? str(employee.raw, const ['salaryType'])
        : (struct != null && str(struct, const ['salaryType']).isNotEmpty
              ? str(struct, const ['salaryType'])
              : 'Monthly');

    final salAmt = [
      numOrNull(employee.raw, const ['salaryAmount']),
      numOrNull(employee.raw, const ['basicSalary']),
      numOrNull(employee.raw, const ['salary']),
      if (struct != null) numOrNull(struct, const ['basicSalary']),
    ].whereType<num>().firstOrNull ?? 0;

    final grossAmt = (struct != null ? numOr(struct, const ['grossSalary']) : 0) > 0
        ? numOr(struct!, const ['grossSalary'])
        : salAmt;

    final annualLpa = salType == 'Hourly'
        ? '—'
        : annualizedSalaryText(salAmt, salType).isEmpty
            ? '0 LPA'
            : annualizedSalaryText(salAmt, salType);

    final pfVal = numOrNull(employee.raw, const ['providentFund']) ??
        (struct != null ? numOr(struct, const ['providentFund']) : 0);
    final pfMode = str(employee.raw, const ['providentFundMode']).isNotEmpty
        ? str(employee.raw, const ['providentFundMode'])
        : (struct != null && str(struct, const ['providentFundMode']).isNotEmpty
              ? str(struct, const ['providentFundMode'])
              : 'Percentage');

    final esiVal = numOrNull(employee.raw, const ['employeeStateInsurance']) ??
        (struct != null ? numOr(struct, const ['employeeStateInsurance']) : 0);
    final esiMode = str(employee.raw, const ['employeeStateInsuranceMode']).isNotEmpty
        ? str(employee.raw, const ['employeeStateInsuranceMode'])
        : (struct != null && str(struct, const ['employeeStateInsuranceMode']).isNotEmpty
              ? str(struct, const ['employeeStateInsuranceMode'])
              : 'Percentage');

    final pfLabel = salType == 'Hourly' ? '—' : (pfMode == 'Amount' ? m1(pfVal) : '${jsNum(pfVal)}%');
    final esiLabel = salType == 'Hourly' ? '—' : (esiMode == 'Amount' ? m1(esiVal) : '${jsNum(esiVal)}%');
    final salStatus = struct != null && str(struct, const ['salaryStatus']).isNotEmpty
        ? str(struct, const ['salaryStatus'])
        : (employee.employmentStatus.isEmpty ? 'Active' : employee.employmentStatus);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.monetization_on_outlined, size: 18, color: c.action),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Salary Details',
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              CardFieldGrid(
                children: [
                  CardField('Employee ID', employee.employeeId, bold: true, valueColor: empOrange),
                  CardField('Salary Type', salType),
                  CardField('Status', salStatus, valueColor: employeeStatusColor(salStatus)),
                  CardField('Salary Amount', m1(salAmt), bold: true, valueColor: empGreen),
                  CardField('Annualized (LPA)', annualLpa, bold: true),
                  CardField('Gross Salary', m1(grossAmt), bold: true, valueColor: empGreen),
                  CardField('Provident Fund (PF)', pfLabel),
                  CardField('ESI', esiLabel),
                  CardField('Date of Joining', h1(employee.dateOfJoining)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Linked Incentive Template',
                style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
              ),
              const SizedBox(height: 4),
              tpl != null
                  ? EmpTag(
                      '${str(tpl, const ['incentiveId'])} · ${str(tpl, const ['templateName']).isEmpty ? str(tpl, const ['incentiveId']) : str(tpl, const ['templateName'])}',
                      color: empPurple,
                    )
                  : Text('Not assigned', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(Icons.emoji_events_outlined, size: 18, color: c.action),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Incentive Collection & Targets',
                style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (tpl == null)
          const PanelCard(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('No incentive template linked for this employee.')),
            ),
          )
        else
          _EmployeeIncentiveDetails(record: tpl),
      ],
    );
  }
}

class _EmployeeIncentiveDetails extends StatelessWidget {
  const _EmployeeIncentiveDetails({required this.record});
  final Json record;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final types = record['incentiveTypes'] is List && (record['incentiveTypes'] as List).isNotEmpty
        ? [for (final t in record['incentiveTypes'] as List) '$t'.trim()].where((e) => e.isNotEmpty).toList()
        : str(record, const ['incentiveType']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

    final byType = record['rowsByType'] is Map ? asJson(record['rowsByType']) : const <String, dynamic>{};
    final fallbackRows = asJsonList(
      record['categoryItems'] is List ? record['categoryItems'] : record['productBreakdown'],
    );
    final allRows = <Json>[
      for (final v in byType.values)
        if (v is List) ...asJsonList(v),
      if (byType.isEmpty) ...fallbackRows,
    ];

    final targetQty = numOrNull(record, const ['totalTargetQuantity']) ??
        allRows.fold<num>(0, (s, r) => s + numOr(r, const ['targetUnits']));
    final achievedQty = numOrNull(record, const ['totalAchievedQuantity']) ??
        allRows.fold<num>(0, (s, r) => s + numOr(r, const ['achievedUnits']));
    final targetIncentive = numOr(record, const ['targetIncentiveAmount']);
    final earnedIncentive = numOr(record, const ['incentiveAmount']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          items: [
            StatItem('Target Quantity', Fmt.number(targetQty), Icons.flag_outlined, empBlue),
            StatItem('Achieved Qty', Fmt.number(achievedQty), Icons.check_circle_outline_rounded, empPurple),
            StatItem('Target Incentive', m1(targetIncentive), Icons.trending_up_rounded, empOrange),
            StatItem('Earned Incentive', m1(earnedIncentive), Icons.emoji_events_outlined, empGreen),
          ],
        ),
        const SizedBox(height: 10),
        if (types.isEmpty && fallbackRows.isNotEmpty)
          _typeSection(context, 'Incentive Breakdown', fallbackRows, c)
        else
          for (final t in types) ...[
            _typeSection(
              context,
              t,
              byType[t] is List
                  ? asJsonList(byType[t])
                  : [for (final r in fallbackRows) if (str(r, const ['incentiveType']).toLowerCase() == t.toLowerCase()) r],
              c,
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _typeSection(BuildContext context, String typeName, List<Json> rows, PanelColors c) {
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EmpTag(typeName, color: empPurple),
              const Spacer(),
              Text('${rows.length} item(s)', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Text('No breakdown rows recorded', style: AppFonts.panel(size: 12, color: c.textMuted))
          else
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 14, color: c.borderSubtle),
              Text(
                '${str(rows[i], const ['category']).isEmpty ? typeName : str(rows[i], const ['category'])}'
                '${str(rows[i], const ['unit']).isNotEmpty ? ' (${str(rows[i], const ['unit'])})' : ''}',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 4),
              CardFieldGrid(
                children: [
                  CardField('Target', jsNum(numOr(rows[i], const ['targetUnits']))),
                  CardField('Achieved', jsNum(numOr(rows[i], const ['achievedUnits'])), bold: true),
                  CardField('Target Incentive', m1(numOr(rows[i], const ['targetIncentive']))),
                  CardField('Earned', m1(numOr(rows[i], const ['inValue'])), valueColor: empGreen, bold: true),
                ],
              ),
            ],
        ],
      ),
    );
  }
}
