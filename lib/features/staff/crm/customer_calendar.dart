import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';

/// One calendar entry: a follow-up or a (yearly) birthday of a customer or lead.
class CustomerCalEvent {
  const CustomerCalEvent({
    required this.id,
    required this.label,
    required this.color,
    required this.entityType,
    required this.type,
    this.date,
    this.dob,
  });

  final String id;
  final String label;
  final Color color;

  /// `customer` or `lead`.
  final String entityType;

  /// `customer-followup`, `customer-birthday`, `lead-followup`, `lead-birthday`.
  final String type;

  /// Follow-up day as `YYYY-MM-DD`.
  final String? date;

  /// Raw date of birth (repeats every year).
  final String? dob;

  bool get isBirthday => dob != null;
  bool get isLead => entityType == 'lead';
  String get url => isLead ? '/staff/leads/$id' : '/staff/customers/$id';
}

const customerFollowUpColor = Color(0xFF0284C7);
const leadFollowUpColor = Color(0xFF8B5CF6);
const _paidColor = Color(0xFF16A34A);
const _partialColor = Color(0xFFCA8A04);
const _pendingColor = Color(0xFFDC2626);
const _customerBirthdayColor = Color(0xFFEC4899);
const _leadBirthdayColor = Color(0xFFF43F5E);

/// The web's customer calendar legend.
const customerCalendarLegend = <(String, Color)>[
  ('Customer Follow-up', customerFollowUpColor),
  ('Lead Follow-up', leadFollowUpColor),
  ('Paid', _paidColor),
  ('Partial', _partialColor),
  ('Pending', _pendingColor),
  ('🎉 Birthday (DOB)', _customerBirthdayColor),
];

/// Builds the web's calendar events. [scope] is `all`, `customers` or `leads`;
/// [statusOf] gives a customer's payment status (Paid / Partial / Pending).
List<CustomerCalEvent> customerCalendarEvents({
  required List<CustomerRecord> customers,
  required List<Json> leads,
  required String Function(CustomerRecord customer) statusOf,
  String scope = 'all',
}) {
  final custs = scope == 'leads' ? const <CustomerRecord>[] : customers;
  final lds = scope == 'customers' ? const <Json>[] : leads;
  String custName(CustomerRecord c) => str(c.raw, const ['customerName', 'name'], 'Customer');
  String leadName(Json l) => str(l, const ['customerName'], 'Lead');
  return [
    for (final c in custs)
      if (c.followUpDate.isNotEmpty)
        CustomerCalEvent(
          id: c.id,
          date: _day(c.followUpDate),
          label: custName(c),
          color: switch (statusOf(c)) {
            'Paid' => _paidColor,
            'Partial' => _partialColor,
            'Pending' => _pendingColor,
            _ => customerFollowUpColor,
          },
          entityType: 'customer',
          type: 'customer-followup',
        ),
    for (final c in custs)
      if (c.dob.isNotEmpty)
        CustomerCalEvent(
          id: c.id,
          dob: c.dob,
          label: '${custName(c)} (Birthday)',
          color: _customerBirthdayColor,
          entityType: 'customer',
          type: 'customer-birthday',
        ),
    for (final l in lds)
      if (str(l, const ['followUpDate']).isNotEmpty)
        CustomerCalEvent(
          id: str(l, const ['_id', 'id']),
          date: _day(str(l, const ['followUpDate'])),
          label: leadName(l),
          color: leadFollowUpColor,
          entityType: 'lead',
          type: 'lead-followup',
        ),
    for (final l in lds)
      if (str(l, const ['dob']).isNotEmpty)
        CustomerCalEvent(
          id: str(l, const ['_id', 'id']),
          dob: str(l, const ['dob']),
          label: '${leadName(l)} (Birthday)',
          color: _leadBirthdayColor,
          entityType: 'lead',
          type: 'lead-birthday',
        ),
  ];
}

/// `String(date).slice(0, 10)`.
String _day(String raw) => raw.length > 10 ? raw.substring(0, 10) : raw;

String _key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// parseMonthDay(dob): YYYY-MM-DD, DD-MM-YYYY or any parseable date.
(int, int)? _monthDay(String dob) {
  final raw = dob.trim();
  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(raw);
  if (m != null) return (int.parse(m[2]!), int.parse(m[3]!));
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})').firstMatch(raw);
  if (m != null) return (int.parse(m[2]!), int.parse(m[1]!));
  final d = DateTime.tryParse(raw);
  return d == null ? null : (d.toLocal().month, d.toLocal().day);
}

/// Events per "YYYY-MM-DD" around [year] (birthdays repeat every year).
Map<String, List<CustomerCalEvent>> customerCalendarByDay(List<CustomerCalEvent> events, int year) {
  final map = <String, List<CustomerCalEvent>>{};
  for (final e in events) {
    if (e.isBirthday) {
      final md = _monthDay(e.dob!);
      if (md == null) continue;
      for (final y in [year - 1, year, year + 1]) {
        map.putIfAbsent(_key(DateTime(y, md.$1, md.$2)), () => []).add(e);
      }
    } else if ((e.date ?? '').length == 10) {
      map.putIfAbsent(e.date!, () => []).add(e);
    }
  }
  for (final list in map.values) {
    list.sort((a, b) => a.isBirthday == b.isBirthday ? 0 : (a.isBirthday ? -1 : 1));
  }
  return map;
}

/// The web's Customers "Calendar" view: customer follow-ups (coloured by
/// payment status), customer birthdays, and lead follow-ups / birthdays, with
/// the `All (Leads & Customers)` / `Customers` / `Leads` toggle.
class CustomerCalendarView extends StatefulWidget {
  const CustomerCalendarView({super.key, required this.customers, required this.statusOf, this.header, this.loadLeads});

  final List<CustomerRecord> customers;
  final String Function(CustomerRecord customer) statusOf;
  final Widget? header;

  /// Raw leads for the lead events; defaults to GET /leads.
  final Future<List<Json>> Function()? loadLeads;

  @override
  State<CustomerCalendarView> createState() => _CustomerCalendarViewState();
}

class _CustomerCalendarViewState extends State<CustomerCalendarView> {
  final _today = DateTime.now();
  late DateTime _month = DateTime(_today.year, _today.month);
  late DateTime _selected = DateTime(_today.year, _today.month, _today.day);
  bool _yearView = false;
  String _scope = 'all';
  List<Json> _leads = const [];

  @override
  void initState() {
    super.initState();
    _loadLeads();
  }

  Future<void> _loadLeads() async {
    try {
      final load = widget.loadLeads ?? CrmRecordsRepository.of(context).leads;
      final leads = await load();
      if (mounted) setState(() => _leads = leads);
    } catch (_) {
      // Without lead access the calendar still shows the customers.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final all = customerCalendarEvents(
      customers: widget.customers,
      leads: _leads,
      statusOf: widget.statusOf,
      scope: _scope,
    );
    final events = customerCalendarByDay(all, _month.year);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
      children: [
        if (widget.header != null) ...[widget.header!, const SizedBox(height: 10)],
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (value, label) in const [
              ('all', 'All (Leads & Customers)'),
              ('customers', 'Customers'),
              ('leads', 'Leads'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _scope == value,
                onSelected: (_) => setState(() => _scope = value),
              ),
          ],
        ),
        const SizedBox(height: 8),
        PanelCard(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: _yearView ? 'Previous year' : 'Previous month',
                    onPressed: () => setState(
                      () => _month = _yearView
                          ? DateTime(_month.year - 1, _month.month)
                          : DateTime(_month.year, _month.month - 1),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      _yearView ? '${_month.year}' : DateFormat('MMMM yyyy').format(_month),
                      textAlign: TextAlign.center,
                      style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                  IconButton(
                    tooltip: _yearView ? 'Next year' : 'Next month',
                    onPressed: () => setState(
                      () => _month = _yearView
                          ? DateTime(_month.year + 1, _month.month)
                          : DateTime(_month.year, _month.month + 1),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _month = DateTime(_today.year, _today.month);
                      _selected = DateTime(_today.year, _today.month, _today.day);
                      _yearView = false;
                    }),
                    child: const Text('Today'),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Month')),
                      ButtonSegment(value: true, label: Text('Year')),
                    ],
                    selected: {_yearView},
                    onSelectionChanged: (s) => setState(() => _yearView = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_yearView) _yearGrid(events) else _monthGrid(events),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            for (final (label, color) in customerCalendarLegend)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 4),
                  Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                ],
              ),
          ],
        ),
        if (!_yearView) ...[
          PanelSectionTitle(DateFormat('EEEE, dd MMM yyyy').format(_selected)),
          ...() {
            final list = events[_key(_selected)] ?? const <CustomerCalEvent>[];
            if (list.isEmpty) {
              return [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No follow-ups or birthdays on this day.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
                ),
              ];
            }
            return [for (final e in list) _eventTile(e)];
          }(),
        ],
      ],
    );
  }

  Widget _eventTile(CustomerCalEvent e) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: PanelCard(
        onTap: e.id.isEmpty ? null : () => context.push(e.url),
        child: Row(
          children: [
            Container(width: 4, height: 34, color: e.color),
            const SizedBox(width: 10),
            Icon(e.isBirthday ? Icons.cake_outlined : Icons.alarm_outlined, size: 18, color: e.color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  Text(
                    e.isBirthday ? 'Birthday' : (e.isLead ? 'Lead Follow-up' : 'Customer Follow-up'),
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ],
              ),
            ),
            Pill(
              e.isLead ? 'Lead' : 'Customer',
              color: e.isLead ? leadFollowUpColor : customerFollowUpColor,
              dense: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _monthGrid(Map<String, List<CustomerCalEvent>> events) {
    final c = context.panel;
    final first = DateTime(_month.year, _month.month);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday % 7; // 0 = Sunday, like the web grid
    final total = ((lead + daysInMonth) / 7).ceil() * 7;
    final todayKey = _key(_today);
    return Column(
      children: [
        Row(
          children: [
            for (final d in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textMuted),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < total ~/ 7; w++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: () {
                    final date = DateTime(_month.year, _month.month, w * 7 + i - lead + 1);
                    final inMonth = date.month == _month.month;
                    final key = _key(date);
                    final list = events[key] ?? const <CustomerCalEvent>[];
                    final selected = key == _key(_selected);
                    return InkWell(
                      onTap: () => setState(() {
                        _selected = date;
                        if (!inMonth) _month = DateTime(date.year, date.month);
                      }),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 50,
                        margin: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          color: selected ? c.actionSoft : null,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: key == todayKey ? c.action : c.borderSubtle),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${date.day}',
                              style: AppFonts.panel(
                                size: 12.5,
                                weight: key == todayKey ? FontWeight.w800 : FontWeight.w500,
                                color: inMonth ? c.textPrimary : c.textSubtle,
                              ),
                            ),
                            const SizedBox(height: 3),
                            if (list.isNotEmpty)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (final e in list.take(3))
                                    Container(
                                      width: 6,
                                      height: 6,
                                      margin: const EdgeInsets.symmetric(horizontal: 1),
                                      decoration: BoxDecoration(color: e.color, shape: BoxShape.circle),
                                    ),
                                  if (list.length > 3)
                                    Text('+${list.length - 3}', style: AppFonts.panel(size: 8.5, color: c.textMuted)),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _yearGrid(Map<String, List<CustomerCalEvent>> events) {
    final c = context.panel;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.6,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [
        for (var m = 1; m <= 12; m++)
          () {
            final prefix = '${_month.year}-${m.toString().padLeft(2, '0')}-';
            final count = events.entries
                .where((e) => e.key.startsWith(prefix))
                .fold<int>(0, (s, e) => s + e.value.length);
            return InkWell(
              onTap: () => setState(() {
                _month = DateTime(_month.year, m);
                _yearView = false;
              }),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      DateFormat('MMM').format(DateTime(_month.year, m)),
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text('$count event${count == 1 ? '' : 's'}', style: AppFonts.panel(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
            );
          }(),
      ],
    );
  }
}
