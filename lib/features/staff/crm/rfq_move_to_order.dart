import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_sheets.dart';
import 'rfq_web_logic.dart';

// "Move to Order" / "Credit Limit" for one RFQ — the live web modal `dQe`:
// tab "1. Credit Limit" (request a limit and credit period; SuperAdmin's is
// applied straight away) and, while the RFQ is pending, tab "2. Payment &
// Move to Order" (up to five cash / online / credit lines covering the RFQ
// value → POST /rfqs/:id/accept).

class RfqMoveToOrderScreen extends StatelessWidget {
  const RfqMoveToOrderScreen({super.key, required this.rfqId, this.initial, this.initialTab});
  final String rfqId;
  final RfqRecord? initial;

  /// 'credit' opens the Credit Limit tab; the payment tab otherwise.
  final String? initialTab;

  @override
  Widget build(BuildContext context) {
    return CrmGate(
      module: ModuleKeys.crm,
      submodule: 'customer-rfq',
      action: 'update',
      title: 'Move to Order',
      child: AsyncBuilder<RfqRecord>(
        load: () => loadRfqWeb(context, rfqId),
        frame: (child) => Scaffold(
          appBar: AppBar(
            title: LiveTitle(Text(initialTab == 'credit' ? 'Credit Limit' : 'Move to Order')),
            flexibleSpace: const AppBarSkyline(),
          ),
          body: child,
        ),
        builder: (context, r, reload) => _MoveToOrder(rfq: r, initialTab: initialTab ?? 'payment', reload: reload),
      ),
    );
  }
}

class _MoveToOrder extends StatefulWidget {
  const _MoveToOrder({required this.rfq, required this.initialTab, required this.reload});
  final RfqRecord rfq;
  final String initialTab;
  final Future<void> Function() reload;

  @override
  State<_MoveToOrder> createState() => _MoveToOrderState();
}

class _MoveToOrderState extends State<_MoveToOrder> with TickerProviderStateMixin {
  late TabController _tabs;
  bool _changed = false;

  bool get _pending => str(widget.rfq.raw, const ['status'], 'Pending').toLowerCase() == 'pending';

  @override
  void initState() {
    super.initState();
    _tabs = _controller(_pending && widget.initialTab != 'credit' ? 1 : 0);
  }

  TabController _controller(int index) => TabController(length: _pending ? 2 : 1, vsync: this, initialIndex: index);

  @override
  void didUpdateWidget(_MoveToOrder old) {
    super.didUpdateWidget(old);
    if (_tabs.length != (_pending ? 2 : 1)) {
      _tabs.dispose();
      _tabs = _controller(0);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _toPayment() {
    if (_tabs.length > 1) _tabs.animateTo(1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.rfq;
    final credit = RfqCreditSummary.of(r.raw);
    final lead = !r.isCustomerOrCompany;
    final party = str(r.raw, const ['companyName', 'customerName']);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Text('${_pending ? 'Move to Order' : 'Credit Limit'} — RFQ #${str(r.raw, const ['rfqNumber'])}'),
          ),
flexibleSpace: const AppBarSkyline(),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(78),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Pill('${lead ? 'Lead' : credit.partyLabel}: $party', color: lead ? c.action : c.info),
                  ),
                ),
                TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: c.action,
                  indicatorColor: c.action,
                  tabs: [
                    const Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_user_outlined, size: 16),
                          SizedBox(width: 6),
                          Text('1. Credit Limit'),
                        ],
                      ),
                    ),
                    if (_pending)
                      const Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shopping_cart_outlined, size: 16),
                            SizedBox(width: 6),
                            Text('2. Payment & Move to Order'),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _CreditLimitTab(
              rfq: r,
              credit: credit,
              onDone: (applied) async {
                _changed = true;
                await widget.reload();
                if (applied && mounted) _toPayment();
              },
            ),
            if (_pending)
              _PaymentTab(
                rfq: r,
                credit: credit,
                lead: lead,
                onRequestCredit: () => _tabs.animateTo(0),
                onMoved: () => Navigator.of(context).pop(true),
              ),
          ],
        ),
      ),
    );
  }
}

/// Credit limit / used / available tiles.
class _CreditTiles extends StatelessWidget {
  const _CreditTiles({required this.credit});
  final RfqCreditSummary credit;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget tile(String label, num value, Color color) => Expanded(
      child: PanelCard(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(rfqRupees(value), style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: color)),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        tile('Credit limit', credit.limit, const Color(0xFF2563EB)),
        const SizedBox(width: 8),
        tile('Used', credit.used, const Color(0xFFEA580C)),
        const SizedBox(width: 8),
        tile('Available', credit.available, credit.available > 0 ? c.success : c.danger),
      ],
    );
  }
}

/// An Ant Design Alert: tinted box with a title and optional description.
class _Alert extends StatelessWidget {
  const _Alert(this.title, {required this.color, this.description, this.icon = Icons.info_outline_rounded});
  final String title;
  final String? description;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary, height: 1.4)),
                if (description != null && description!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(description!, style: AppFonts.panel(size: 12, color: c.textSecondary, height: 1.4)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The credit period notice (expired / settle by).
Widget? _expiryAlert(BuildContext context, RfqCreditSummary p) {
  final c = context.panel;
  if (p.expired) {
    return _Alert(
      'Credit period expired${p.dueDate != null ? ' on ${Fmt.date(p.dueDate)}' : ''} — ${rfqRupees(p.used)} unpaid',
      description:
          'No new orders can be placed until the used credit is settled or SuperAdmin releases it '
          '(Customer RFQ → Credit Requests → Expired).',
      color: c.danger,
      icon: Icons.error_outline_rounded,
    );
  }
  if (p.dueDate != null && p.used > 0) {
    return _Alert(
      'Settle ${rfqRupees(p.used)} used credit by ${Fmt.date(p.dueDate)}',
      description: p.days > 0 ? 'Credit period: ${Fmt.number(p.days)} days.' : null,
      color: c.info,
    );
  }
  return null;
}

// ─── 1. Credit Limit ────────────────────────────────────────────────────────

class _CreditLimitTab extends StatefulWidget {
  const _CreditLimitTab({required this.rfq, required this.credit, required this.onDone});
  final RfqRecord rfq;
  final RfqCreditSummary credit;

  /// After a request; true when SuperAdmin's limit was applied.
  final Future<void> Function(bool applied) onDone;

  @override
  State<_CreditLimitTab> createState() => _CreditLimitTabState();
}

/// Formats typed numbers as `₹ 10,000` (Indian digit grouping, matching Web `InputNumber`).
class _RupeeInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final cleaned = newValue.text.replaceAll(RegExp(r'[^0-9.]'), '');
    if (cleaned.isEmpty) return const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    final dot = cleaned.indexOf('.');
    final intPart = dot >= 0 ? cleaned.substring(0, dot) : cleaned;
    final decPart = dot >= 0 ? '.${cleaned.substring(dot + 1).replaceAll('.', '')}' : '';
    final n = int.tryParse(intPart.isEmpty ? '0' : intPart) ?? 0;
    final formatted = '${rfqFormatRupeesInput(n)}$decPart';
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class _CreditLimitTabState extends State<_CreditLimitTab> {
  late final _limit = TextEditingController(
    text: widget.credit.limit > 0 ? rfqFormatRupeesInput(widget.credit.limit.round()) : '',
  );
  late final _days = TextEditingController(text: '${(widget.credit.days > 0 ? widget.credit.days : 30).round()}');
  final _note = TextEditingController();
  bool _saving = false;

  num get _limitValue => rfqParseRupees(_limit.text);
  int get _daysValue => (int.tryParse(_days.text.trim()) ?? 0).clamp(0, 365);

  @override
  void dispose() {
    _limit.dispose();
    _days.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final repo = CrmRecordsRepository.of(context);
    final superAdmin = staffPermissions(context, listen: false).isSuperAdmin;
    final limit = _limitValue;
    final days = _daysValue;
    final id = widget.rfq.id;
    setState(() => _saving = true);
    final ok = await crmRun(
      context,
      () async {
        await repo.requestCreditApproval(id, limit: limit, days: days, notes: _note.text.trim());
        if (superAdmin) {
          await repo.resolveCreditApproval(
            id,
            accept: true,
            creditGranted: limit,
            creditDays: days,
            remarks: 'Credit limit set by SuperAdmin',
          );
        }
      },
      success: superAdmin
          ? 'Credit limit set to ${rfqRupees(limit)}.'
          : 'Credit limit of ${rfqRupees(limit)} for $days days sent to SuperAdmin for approval.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) await widget.onDone(superAdmin);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.rfq;
    final p = widget.credit;
    final superAdmin = staffPermissions(context).isSuperAdmin;
    final waiting = r.creditApprovalStatus == 'pending';
    final req = r.creditRequest;
    final dec = r.creditDecision;
    final requestedAt = dateOrNull(req, const ['requestedAt']);
    final reqLimit = numOr(dec, const ['requestedCreditLimit']) > 0
        ? numOr(dec, const ['requestedCreditLimit'])
        : numOr(req, const ['requestedCreditLimit']);
    final granted = numOr(dec, const ['creditGranted']);
    final days = _daysValue;
    final limit = _limitValue;
    final disabled = waiting || limit <= 0 || days <= 0 || (limit == p.limit && days == p.days);
    final hint = AppFonts.panel(size: 12, color: c.textMuted, height: 1.4);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        _CreditTiles(credit: p),
        ?_expiryAlert(context, p),
        if (waiting)
          _Alert(
            'Waiting for SuperAdmin approval — ${rfqRupees(req['requestedCreditLimit'])} requested',
            description:
                'Requested by ${str(req, const ['requestedBy'], 'staff')}'
                '${requestedAt != null ? ' on ${Fmt.dateTime(requestedAt)}' : ''}. '
                'You can still move this RFQ to order with another payment method.',
            color: c.info,
          )
        else if (r.creditApprovalStatus == 'approved')
          _Alert(
            'SuperAdmin approved a credit limit of ${rfqRupees(granted)}'
            '${numOr(dec, const ['creditDays']) > 0 ? ' for ${Fmt.number(numOr(dec, const ['creditDays']))} days' : ''}'
            '${reqLimit > 0 && reqLimit != granted ? ' (requested ${rfqRupees(reqLimit)})' : ''}',
            description: str(dec, const ['remarks']),
            color: c.success,
            icon: Icons.check_circle_outline_rounded,
          )
        else if (r.creditApprovalStatus == 'declined')
          _Alert(
            'SuperAdmin declined the last credit limit request',
            description: str(dec, const ['remarks'], 'Send a new request or use another payment method.'),
            color: c.warning,
            icon: Icons.warning_amber_rounded,
          ),
        const SizedBox(height: 14),
        Text(
          p.limit > 0 ? 'Change credit limit to' : 'Credit limit to request',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _limit,
          enabled: !waiting,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [_RupeeInputFormatter()],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: '₹ 0'),
        ),
        const SizedBox(height: 12),
        Text(
          'Credit period (days to settle used credit)',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final d in const [10, 20, 30, 45, 60])
              ChoiceChip(
                label: Text(
                  '$d days',
                  style: AppFonts.panel(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: days == d ? Colors.white : c.textPrimary,
                  ),
                ),
                showCheckmark: false,
                selected: days == d,
                selectedColor: c.action,
                backgroundColor: c.bgCard,
                side: BorderSide(color: days == d ? c.action : c.border),
                onSelected: waiting ? null : (_) => setState(() => _days.text = '$d'),
              ),
            SizedBox(
              width: 112,
              child: TextField(
                controller: _days,
                enabled: !waiting,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  suffixText: 'days',
                  suffixStyle: AppFonts.panel(size: 12, color: c.textMuted),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'After approval, used credit must be settled within this many days. If it is not, this '
          '${p.partyLabel.toLowerCase()} cannot place orders until it is settled or SuperAdmin releases it.',
          style: hint,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 2,
          enabled: !waiting,
          decoration: const InputDecoration(
            hintText: 'Note for SuperAdmin (optional)',
          ),
        ),
        const SizedBox(height: 10),
        Text(
          superAdmin
              ? 'As SuperAdmin, the limit is applied straight away.'
              : 'The limit is used only after SuperAdmin approves it (SuperAdmin may approve a different amount). '
                    'Once approved, orders can use the available credit without asking again — until the credit runs '
                    'out or the limit needs to change.',
          style: hint,
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(48)),
          onPressed: disabled || _saving ? null : _submit,
          icon: Icon(superAdmin ? Icons.check_circle_outline_rounded : Icons.send_rounded, size: 18),
          label: Text(superAdmin ? 'Set Credit Limit' : 'Send to SuperAdmin'),
        ),
      ],
    );
  }
}

// ─── 2. Payment & Move to Order ─────────────────────────────────────────────

class _PayLine {
  _PayLine(this.method, num amount)
      : amount = TextEditingController(text: amount > 0 ? rfqFormatRupeesInput(_plainNum(amount)) : '');
  String method;
  String onlineMode = '';
  final TextEditingController amount;
  final reference = TextEditingController();
  final remarks = TextEditingController();
  List<PickedUpload> proof = const [];

  static num _plainNum(num v) => v % 1 == 0 ? v.toInt() : v;

  num get value => rfqParseRupees(amount.text);

  /// `u2`: the online mode for online lines, else the method.
  String get mode => method == 'online' ? onlineMode : method;

  void dispose() {
    amount.dispose();
    reference.dispose();
    remarks.dispose();
  }
}

class _PaymentTab extends StatefulWidget {
  const _PaymentTab({
    required this.rfq,
    required this.credit,
    required this.lead,
    required this.onRequestCredit,
    required this.onMoved,
  });
  final RfqRecord rfq;
  final RfqCreditSummary credit;
  final bool lead;
  final VoidCallback onRequestCredit;
  final VoidCallback onMoved;

  @override
  State<_PaymentTab> createState() => _PaymentTabState();
}

class _PaymentTabState extends State<_PaymentTab> with AutomaticKeepAliveClientMixin {
  late final num _value = rfqValue(widget.rfq.raw);
  late final List<RfqCompanySplit> _companySplits = rfqCompanySplits(widget.rfq.raw);
  late final List<_PayLine> _lines = [
    widget.credit.available > 0
        ? _PayLine(
            'credit',
            widget.credit.available < (_value > 0 ? _value : widget.credit.available)
                ? widget.credit.available
                : (_value > 0 ? _value : widget.credit.available),
          )
        : _PayLine('cash', _value),
  ];
  late final Map<String, List<_PayLine>> _splitLines = {
    for (final sp in _companySplits) sp.key: [_PayLine('cash', sp.subtotal)],
  };
  late String _activeCompanyKey = _companySplits.isEmpty ? '' : _companySplits.first.key;
  bool _saving = false;

  @override
  bool get wantKeepAlive => true;

  bool get _hasCompanySplits => _companySplits.isNotEmpty;

  num get _entered => _hasCompanySplits
      ? _companySplits.fold<num>(
          0,
          (sum, sp) => sum + (_splitLines[sp.key] ?? const []).fold<num>(0, (s, l) => s + l.value),
        )
      : _lines.fold<num>(0, (s, l) => s + l.value);

  num get _creditEntered => _hasCompanySplits
      ? _companySplits.fold<num>(
          0,
          (sum, sp) =>
              sum +
              (_splitLines[sp.key] ?? const [])
                  .where((l) => l.method == 'credit')
                  .fold<num>(0, (s, l) => s + l.value),
        )
      : _lines.where((l) => l.method == 'credit').fold<num>(0, (s, l) => s + l.value);

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    for (final list in _splitLines.values) {
      for (final l in list) {
        l.dispose();
      }
    }
    super.dispose();
  }

  /// `P`: switching a line to credit caps it at the available credit.
  void _setMethod(_PayLine l, String method, {num? scopeCap}) {
    final available = widget.credit.available;
    setState(() {
      if (method != l.method && method == 'credit' && available > 0) {
        final cap = scopeCap ?? _value;
        final capped = l.value < available ? l.value : available;
        final fallback = available < cap ? available : cap;
        final chosen = capped > 0 ? capped : fallback;
        l.amount.text = chosen > 0 ? rfqFormatRupeesInput(_PayLine._plainNum(chosen)) : '';
      }
      l.method = method;
      if (method != 'online') {
        l.onlineMode = '';
        l.reference.clear();
      }
    });
  }

  Future<void> _submit() async {
    final allLines = _hasCompanySplits ? [for (final list in _splitLines.values) ...list] : _lines;
    for (final l in allLines) {
      if (l.proof.isNotEmpty && await l.proof.first.length() > 5 * 1024 * 1024) {
        if (mounted) showSnack(context, 'Payment proof must be 5 MB or smaller.');
        return;
      }
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final repo = CrmRecordsRepository.of(context);
    try {
      final payments = <Json>[];
      if (_hasCompanySplits) {
        for (final sp in _companySplits) {
          for (final l in _splitLines[sp.key] ?? const <_PayLine>[]) {
            payments.add({
              'method': l.method,
              'mode': l.mode,
              'amount': l.value,
              'referenceId': l.method == 'online' ? l.reference.text.trim() : '',
              'proof': l.proof.isEmpty ? '' : await CrmRecordsRepository.dataUrl(l.proof.first),
              'remarks': l.remarks.text.trim(),
              'accountCompanyId': sp.accountCompanyId,
              'accountCompanyName': sp.accountCompanyName,
            });
          }
        }
      } else {
        for (final l in _lines) {
          payments.add({
            'method': l.method,
            'mode': l.mode,
            'amount': l.value,
            'referenceId': l.method == 'online' ? l.reference.text.trim() : '',
            'proof': l.proof.isEmpty ? '' : await CrmRecordsRepository.dataUrl(l.proof.first),
            'remarks': l.remarks.text.trim(),
          });
        }
      }
      final payment = {...payments.first, 'amount': _entered, 'payments': payments};
      final res = await repo.acceptRfq(widget.rfq.id, {'payment': payment, 'payments': payments});
      if (!mounted) return;
      setState(() => _saving = false);
      final (message, warning) = rfqMoveToOrderMessage(
        res,
        widget.rfq.raw,
        firstMode: str(payments.first, const ['mode']),
        isCustomer: !widget.lead,
      );
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(
            warning ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
            color: warning ? ctx.panel.warning : ctx.panel.success,
          ),
          title: const Text('Move to Order'),
          content: Text(message),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      if (mounted) widget.onMoved();
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final p = widget.credit;
    final entered = _entered;
    final balance = math.max<num>(0, _value - entered);
    final creditUsed = _creditEntered;
    final short = creditUsed > 0 && creditUsed > p.available;
    final over = _value > 0 && entered > _value + 0.5;
    final under = _value > 0 && entered < _value - 0.5;
    final errors = [for (final l in _lines) rfqPaymentLineError(l.method, l.value, l.onlineMode, l.reference.text)];
    final splitHasErrors = _hasCompanySplits &&
        _companySplits.any((sp) {
          final spLines = _splitLines[sp.key] ?? const <_PayLine>[];
          final spTotal = spLines.fold<num>(0, (s, l) => s + l.value);
          final spLineInvalid = spLines.any(
            (l) => rfqPaymentLineError(l.method, l.value, l.onlineMode, l.reference.text).isNotEmpty,
          );
          return spLineInvalid || (spTotal - sp.subtotal).abs() > 0.5;
        });
    final blocked = (_hasCompanySplits ? splitHasErrors : errors.any((e) => e.isNotEmpty)) ||
        over ||
        entered <= 0 ||
        under;
    final hint = AppFonts.panel(size: 12, color: c.textMuted, height: 1.4);
    const moveGreen = Color(0xFF16A34A);

    return Scaffold(
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: c.bgCard,
          border: Border(top: BorderSide(color: c.borderSubtle)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: moveGreen,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _saving || blocked ? null : _submit,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.shopping_cart_checkout_rounded, size: 18),
              label: const Text('Move to Order'),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          _CreditTiles(credit: p),
          ?_expiryAlert(context, p),
          const SizedBox(height: 12),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Expanded(child: Text('RFQ #${widget.rfq.number} value', style: AppFonts.panel(size: 13.5))),
                Text(rfqRupees(_value), style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary)),
              ],
            ),
          ),
          if (widget.lead)
            _Alert(
              'Lead order',
              description:
                  'Pay by Cash, Online Payment or Credit (credit uses the limit SuperAdmin approves for this RFQ — request '
                  'it in the Credit Limit tab). Accounts approves the payment, then the order goes to Order Management. '
                  'When the order is delivered, the lead is converted to a customer automatically.',
              color: c.info,
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill('Credit: ${rfqRupees(p.available)} available', color: p.available > 0 ? c.success : c.textMuted),
              if (p.available <= 0)
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'No credit available. '),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: InkWell(
                          onTap: widget.onRequestCredit,
                          child: Text(
                            'Request a credit limit',
                            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.info),
                          ),
                        ),
                      ),
                      const TextSpan(text: ' — or pay by Cash / Online Payment.'),
                    ],
                  ),
                  style: hint,
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_hasCompanySplits) ..._buildCompanySplitSection(context, c, moveGreen, short) else
            for (var i = 0; i < _lines.length; i++) ...[
              _lineCard(
                context,
                i: i,
                l: _lines[i],
                allLines: _lines,
                error: errors[i],
                short: short,
                onRemove: i > 0 ? () => setState(() => _lines.removeAt(i).dispose()) : null,
              ),
              const SizedBox(height: 10),
            ],
          PanelCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: 'Entered: '),
                            TextSpan(text: rfqRupees(entered), style: const TextStyle(fontWeight: FontWeight.w700)),
                            TextSpan(text: ' of ${rfqRupees(_value)}'),
                          ],
                        ),
                        style: AppFonts.panel(size: 13, color: c.textPrimary),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: 'Balance: '),
                            TextSpan(
                              text: rfqRupees(balance),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: balance > 0 ? const Color(0xFFEA580C) : c.success,
                              ),
                            ),
                            if (over)
                              TextSpan(text: '  (more than the RFQ value)', style: TextStyle(color: c.danger)),
                          ],
                        ),
                        style: AppFonts.panel(size: 13, color: c.textPrimary),
                      ),
                    ],
                  ),
                ),
                if (!_hasCompanySplits)
                  OutlinedButton.icon(
                    onPressed: balance <= 0 || _lines.length >= 5
                        ? null
                        : () => setState(() => _lines.add(_PayLine('cash', balance))),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Pay Balance'),
                  ),
              ],
            ),
          ),
          if (under && entered > 0)
            _Alert(
              'Enter payments for the full order amount — ${rfqRupees(balance)} is not covered yet',
              description:
                  'The order goes to Accounts only when the full order amount is covered. Use "Pay Balance" to pay '
                  'the rest by cash, online or credit.',
              color: c.warning,
              icon: Icons.warning_amber_rounded,
            ),
          if (short)
            _Alert(
              p.available > 0 && !p.expired
                  ? 'Credit Insufficient — credit ${rfqRupees(creditUsed)} needs ${rfqRupees(creditUsed - p.available)} '
                        'more than the available ${rfqRupees(p.available)}'
                  : 'Credit Exceeded — no credit available for ${rfqRupees(creditUsed)}',
              description:
                  'You can still move to order, but it is marked CREDIT EXCEEDED / INSUFFICIENT: nothing goes to '
                  'Accounts (not even the cash / online part) and the order stays out of Order Management. Once a '
                  'credit limit covering it is set (Credit Limit tab → SuperAdmin approval), the status changes to '
                  'Waiting and the cash / online payments go to Accounts automatically — the credit part stays as '
                  'balance due.',
              color: c.danger,
              icon: Icons.error_outline_rounded,
            ),
          const SizedBox(height: 10),
          Text(
            'Enter payments for the full order amount. Cash / online payments (with reference ID, proof and remarks) '
            'go to Accounts for approval; the order appears in Order Management after Accounts approves. Credit is not '
            'sent to Accounts — it stays as the order\'s balance due until the customer\'s credit is settled (Settle '
            'Credit → Accounts approval), then the order becomes Paid.',
            style: hint,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildCompanySplitSection(BuildContext context, PanelColors c, Color moveGreen, bool short) {
    final sp = _companySplits.firstWhere((x) => x.key == _activeCompanyKey, orElse: () => _companySplits.first);
    final spLines = _splitLines[sp.key] ?? const <_PayLine>[];
    final spEntered = spLines.fold<num>(0, (s, l) => s + l.value);
    final spRemaining = math.max<double>(0, ((sp.subtotal - spEntered) * 100).round() / 100);
    final spComplete = (spEntered - sp.subtotal).abs() <= 0.5 && spEntered > 0;
    return [
      _Alert(
        'Company-wise Split Payment Required',
        description: 'Select each Account Company below and submit full payment before moving this RFQ to Order.',
        color: c.info,
      ),
      const SizedBox(height: 10),
      Text(
        'Select Account Company (${_companySplits.length})',
        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
      ),
      const SizedBox(height: 6),
      PanelDropdown<String>(
        label: 'Account Company',
        value: sp.key,
        items: [for (final comp in _companySplits) comp.key],
        itemLabel: (k) {
          final comp = _companySplits.firstWhere((x) => x.key == k);
          final cLines = _splitLines[comp.key] ?? const <_PayLine>[];
          final cEntered = cLines.fold<num>(0, (s, l) => s + l.value);
          final cDone = (cEntered - comp.subtotal).abs() <= 0.5 && cEntered > 0;
          return '${comp.accountCompanyName} (${rfqRupees(comp.subtotal)} • ${cDone ? 'Ready' : 'Pending'})';
        },
        onChanged: (v) {
          if (v != null) setState(() => _activeCompanyKey = v);
        },
      ),
      const SizedBox(height: 10),
      PanelCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${sp.accountCompanyName} (${sp.items.length} item${sp.items.length > 1 ? 's' : ''})',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Text(
              'Paid: ${rfqRupees(spEntered)} / ${rfqRupees(sp.subtotal)}',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: spComplete ? moveGreen : c.action),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      for (var i = 0; i < spLines.length; i++) ...[
        _lineCard(
          context,
          i: i,
          l: spLines[i],
          allLines: spLines,
          error: rfqPaymentLineError(spLines[i].method, spLines[i].value, spLines[i].onlineMode, spLines[i].reference.text),
          short: short,
          scopeCap: sp.subtotal,
          onRemove: i > 0 ? () => setState(() => _splitLines[sp.key]!.removeAt(i).dispose()) : null,
        ),
        const SizedBox(height: 10),
      ],
      if (spRemaining > 0) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.action,
              side: BorderSide(color: c.action),
            ),
            onPressed: () => setState(() => _splitLines[sp.key]!.add(_PayLine('cash', spRemaining))),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text('Add Balance (${rfqRupees(spRemaining)})'),
          ),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _lineCard(
    BuildContext context, {
    required int i,
    required _PayLine l,
    required List<_PayLine> allLines,
    required String error,
    required bool short,
    num? scopeCap,
    VoidCallback? onRemove,
  }) {
    final c = context.panel;
    final p = widget.credit;
    final creditElsewhere = allLines.any((x) => x != l && x.method == 'credit');
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Payment ${i + 1}',
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(width: 6),
              if (l.method == 'credit' && short)
                Flexible(
                  child: p.available > 0 && !p.expired
                      ? Pill('Credit Insufficient — only ${rfqRupees(p.available)} available', color: c.action, dense: true)
                      : Pill('Credit Exceeded — no credit available', color: c.danger, dense: true),
                ),
              const Spacer(),
              if (onRemove != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Remove'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          PanelDropdown<String>(
            label: 'Payment Method',
            required: true,
            value: l.method.isEmpty ? null : l.method,
            hint: 'Select payment method',
            items: [
              for (final (value, _) in rfqPaymentMethods)
                if (value != 'credit' || !creditElsewhere || l.method == 'credit') value,
            ],
            itemLabel: (v) => rfqPaymentMethods.firstWhere((m) => m.$1 == v).$2,
            onChanged: (v) => _setMethod(l, v ?? '', scopeCap: scopeCap),
          ),
          if (creditElsewhere && l.method != 'credit')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Credit (not available): Credit is already used in another payment line',
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
            ),
          if (l.method == 'online') ...[
            const SizedBox(height: 10),
            PanelDropdown<String>(
              label: 'Payment Mode',
              required: true,
              value: l.onlineMode.isEmpty ? null : l.onlineMode,
              hint: 'Card / UPI / Bank Transfer / Cheque',
              items: [for (final (value, _) in rfqOnlineModes) value],
              itemLabel: (v) => rfqOnlineModes.firstWhere((m) => m.$1 == v).$2,
              onChanged: (v) => setState(() => l.onlineMode = v ?? ''),
            ),
            const SizedBox(height: 10),
            PanelTextField(
              controller: l.reference,
              label: 'Reference ID',
              required: true,
              maxLength: 80,
              hint: l.onlineMode == 'cheque' ? 'Cheque number' : 'Transaction / UTR ID',
              onChanged: (_) => setState(() {}),
            ),
          ],
          if (l.method.isNotEmpty) ...[
            const SizedBox(height: 10),
            FilePickField(
              label: 'Attach Proof — screenshot / receipt (image or PDF, max 5 MB)',
              multiple: false,
              extensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
              picked: l.proof,
              onPicked: (f) => setState(() => l.proof = f),
            ),
          ],
          const SizedBox(height: 10),
          PanelTextField(
            controller: l.remarks,
            label: 'Remarks',
            maxLines: 2,
            maxLength: 500,
            hint: l.method == 'credit' ? 'e.g. credit terms agreed with the customer' : 'Notes about this payment',
          ),
          const SizedBox(height: 10),
          Text(
            'Amount',
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: l.amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_RupeeInputFormatter()],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: '₹ 0'),
          ),
          if (error.isNotEmpty && l.method.isNotEmpty && l.value > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(error, style: AppFonts.panel(size: 12, color: c.danger)),
            ),
        ],
      ),
    );
  }
}
