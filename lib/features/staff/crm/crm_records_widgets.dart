import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_repository.dart';

// Local building blocks shared by the CRM record screens (customers, RFQs,
// companies, contacts, agents). Kept in this module so the shared widgets
// stay untouched.

// ─── Errors & actions ─────────────────────────────────────────────────────────

/// The backend wraps some errors as `{message:'Failed to …', error:'<real reason>'}`
/// (customer create / update / status), so the real reason is preferred.
String crmErrorText(Object e) {
  if (e is ApiException) {
    final data = e.data;
    if (data is Map) {
      final err = data['error'];
      final msg = e.message.toLowerCase();
      if (err is String && err.trim().isNotEmpty && (msg.startsWith('failed') || msg.contains('internal server'))) {
        return err.trim();
      }
    }
    return e.message;
  }
  return 'Something went wrong. Please try again.';
}

void showCrmError(BuildContext context, Object e) => showSnack(context, crmErrorText(e));

/// Runs a mutation, shows the server's error text on failure and [success]
/// on success. Returns true on success.
Future<bool> crmRun(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showSnack(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showCrmError(context, e);
    return false;
  }
}

// ─── Page-level permission gate (ModuleProtectedRoute with pageKey/action) ───

class CrmGate extends StatelessWidget {
  const CrmGate({
    super.key,
    required this.module,
    required this.submodule,
    this.page,
    this.action = 'view',
    required this.title,
    required this.child,
  });

  final String module;
  final String submodule;
  final String? page;
  final String action;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final allowed =
        p.hasPermission(module, submodule: submodule, page: page, action: action) ||
        (page != null && p.hasPermission(module, submodule: submodule, action: action));
    if (allowed) return child;
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
      body: const MessageView(
        icon: Icons.lock_outline_rounded,
        title: 'Access restricted',
        message: 'Your role does not allow this action. Contact your administrator if you need access.',
      ),
    );
  }
}

// ─── Launchers ────────────────────────────────────────────────────────────────

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

Future<void> callNumber(String phone) async {
  final d = _digits(phone);
  if (d.isEmpty) return;
  await launchUrl(Uri.parse('tel:${d.length == 10 ? '+91$d' : '+$d'}'));
}

Future<void> openWhatsApp(String phone, {String? text}) async {
  final d = _digits(phone);
  if (d.isEmpty) return;
  final number = d.length == 10 ? '91$d' : d;
  final q = text == null ? '' : '?text=${Uri.encodeComponent(text)}';
  await launchUrl(Uri.parse('https://wa.me/$number$q'), mode: LaunchMode.externalApplication);
}

Future<void> sendEmail(String email) async {
  if (email.trim().isEmpty) return;
  await launchUrl(Uri.parse('mailto:${email.trim()}'));
}

/// Opens an uploaded file (S3 URL) in the device's viewer.
Future<void> openFileUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    showSnack(context, 'This file has no downloadable link.');
    return;
  }
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showSnack(context, 'Could not open the file.');
}

/// "+91 98765 43210" for Indian mobiles, else the raw text.
String formatPhone(String phone) {
  final d = _digits(phone);
  final ten = d.length == 10 ? d : (d.length == 12 && d.startsWith('91') ? d.substring(2) : '');
  if (ten.isEmpty) return phone;
  return '+91 ${ten.substring(0, 5)} ${ten.substring(5)}';
}

/// Call / WhatsApp / Email / Copy buttons for a contact.
class ContactActions extends StatelessWidget {
  const ContactActions({super.key, required this.phone, this.email = '', this.copy = false});
  final String phone;
  final String email;
  final bool copy;

  @override
  Widget build(BuildContext context) {
    final hasPhone = _digits(phone).length >= 7;
    if (!hasPhone && email.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (hasPhone) _ActionChipButton(icon: RpcIcons.call, label: 'Call', onTap: () => callNumber(phone)),
        if (hasPhone) _ActionChipButton(icon: RpcIcons.whatsapp, label: 'WhatsApp', onTap: () => openWhatsApp(phone)),
        if (email.isNotEmpty) _ActionChipButton(icon: RpcIcons.mail, label: 'Email', onTap: () => sendEmail(email)),
        if (copy && hasPhone)
          _ActionChipButton(
            icon: Icons.copy_rounded,
            label: 'Copy',
            onTap: () {
              Clipboard.setData(ClipboardData(text: phone));
              showSnack(context, 'Phone number copied');
            },
          ),
      ],
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        foregroundColor: c.textSecondary,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: RpcIcon(icon, size: 16),
      label: Text(
        label,
        style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
      ),
    );
  }
}

// ─── Colours ──────────────────────────────────────────────────────────────────

/// Colour for the many status strings used across CRM records.
Color crmStatusColor(BuildContext context, String status) {
  final c = context.panel;
  return switch (status.toLowerCase().trim()) {
    'active' ||
    'paid' ||
    'accepted' ||
    'approved' ||
    'completed' ||
    'delivered' ||
    'converted' ||
    'verified' ||
    'ordered' => c.success,
    'pending' || 'waiting' || 'partial' || 'partially paid' || 'in progress' || 'alert' || 'prospect' => c.warning,
    'declined' ||
    'rejected' ||
    'inactive' ||
    'overdue' ||
    'exceeded' ||
    'blocked' ||
    'failed' ||
    'cancelled' ||
    'expired' => c.danger,
    'partially converted' || 'on hold' => const Color(0xFF7C3AED),
    'sent' || 'quoted' || 'processing' || 'dispatched' || 'shipped' || 'in transit' => c.info,
    _ => c.textMuted,
  };
}

// ─── Generic searchable list (load all, filter on device) ─────────────────────

/// A filter group. The first group of a [RecordList] is shown inline as
/// single-select chips; the others open in the "Filters" sheet as
/// multi-select chips (OR within a group, AND across groups — like the web).
class RecordFilter<T> {
  const RecordFilter({
    required this.options,
    required this.test,
    this.label = '',
    this.allLabel = 'All',
    this.labelOf,
    this.multi = true,
  });
  final String label;
  final List<String> options;
  final bool Function(T item, String option) test;

  /// The web's placeholder ("All Status", "All Sources"…), shown when nothing is picked.
  final String allLabel;
  final String Function(String option)? labelOf;

  /// False for single-choice selects (e.g. the web's "All GST").
  final bool multi;

  String display(String o) => labelOf?.call(o) ?? o;
}

/// A view shown in the inline chip row after the filter chips, with its own
/// body instead of the list (Customer RFQ's "Credit" and "Settle Credit"
/// tabs, which sit beside "All / Pending / …" on the web).
class RecordTab {
  const RecordTab({required this.id, required this.label, required this.builder});

  /// Stable key (the [label] may carry a changing count).
  final String id;
  final String label;

  /// The tab's body; [header] is the list's KPI header, to show on top as the
  /// web keeps its KPI cards above every tab.
  final Widget Function(BuildContext context, Widget? header) builder;
}

/// A column of the compact table view (the web's "Table" view mode).
class RecordColumn<T> {
  const RecordColumn(
    this.label,
    this.value, {
    this.width = 140,
    this.numeric = false,
    this.cellBuilder,
  });
  final String label;
  final String Function(T item) value;
  final double width;
  final bool numeric;
  final Widget Function(BuildContext context, T item)? cellBuilder;
}

class RecordList<T> extends StatefulWidget {
  const RecordList({
    super.key,
    required this.load,
    required this.searchText,
    required this.itemBuilder,
    this.filters = const [],
    this.dateOf,
    this.header,
    this.searchHint = 'Search…',
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyTitle = 'Nothing here yet',
    this.noun = 'record',
    this.sort,
    this.pageSize = 20,
    this.columns = const [],
    this.onRowTap,
    this.chipCounts = false,
    this.tabs = const [],
    this.calendar,
    this.allChipCount,
  });

  /// Shows "(n)" on the inline chips, counted over [RecordListState.baseVisible]
  /// (the web's tab labels such as "Pending (4)").
  final bool chipCounts;

  /// Overrides the "All (n)" chip count (given the loaded list), for pages
  /// whose web "All" tab counts every record rather than the filtered set.
  final int Function(List<T> all)? allChipCount;

  /// When set, the view toggle gains a Calendar mode (the web's
  /// "Table / Card / Calendar" switch) built over the visible rows; [header]
  /// is the KPI header, to show above the calendar.
  final Widget Function(BuildContext context, List<T> visible, Widget? header)? calendar;

  /// Extra views after the inline filter chips.
  final List<RecordTab> tabs;

  /// When set, a Card / Table toggle shows these columns in a horizontally
  /// scrollable table.
  final List<RecordColumn<T>> columns;
  final void Function(T item)? onRowTap;

  final Future<List<T>> Function() load;
  final String Function(T item) searchText;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;
  final List<RecordFilter<T>> filters;

  /// Enables the created-date range filter in the Filters sheet.
  final DateTime? Function(T item)? dateOf;

  /// KPI header built from the full and the filtered list.
  final Widget Function(BuildContext context, List<T> all, List<T> visible)? header;
  final String searchHint;
  final IconData emptyIcon;
  final String emptyTitle;
  final String noun;
  final int Function(T a, T b)? sort;

  /// Rows rendered per "page" (more load while scrolling).
  final int pageSize;

  @override
  State<RecordList<T>> createState() => RecordListState<T>();
}

class RecordListState<T> extends State<RecordList<T>> {
  List<T>? _all;
  Object? _error;
  bool _loading = true;
  String _query = '';
  late List<Set<String>> _sel = [for (final _ in widget.filters) <String>{}];
  DateTimeRange? _range;
  int _shown = 0;
  int _searchVersion = 0;

  bool _table = false;
  bool _calendar = false;

  /// The open [RecordList.tabs] entry, or null for the list.
  String? _tab;

  /// Id of the open extra tab (null while the list shows).
  String? get openTab => _tab;

  /// Opens an extra tab by id, or the list with null.
  void showTab(String? id) => setState(() => _tab = id);

  /// The loaded list (null until the first load).
  List<T>? get items => _all;

  /// The loaded list after search, filters and date range (what is shown).
  List<T> get visible => _visible;

  @override
  void initState() {
    super.initState();
    _shown = widget.pageSize;
    reload();
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await widget.load();
      if (widget.sort != null) data.sort(widget.sort);
      if (!mounted) return;
      setState(() {
        _all = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_all != null) {
        showCrmError(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Clears search, filters and the date range (the web's "Reset").
  void resetFilters() => setState(() {
    _query = '';
    _searchVersion++;
    _sel = [for (final _ in widget.filters) <String>{}];
    _range = null;
    _shown = widget.pageSize;
  });

  /// Current selection of filter group [index].
  Set<String> selectedOf(int index) => index < _sel.length ? {..._sel[index]} : const {};

  /// Sets filter group [index] (KPI cards that filter, like the web's
  /// clickable "Active" card).
  void selectFilter(int index, Set<String> values) {
    if (index >= _sel.length) return;
    setState(() {
      _sel[index] = {...values};
      _shown = widget.pageSize;
    });
  }

  List<T> get _visible => _filter(skipFirst: false);

  /// Search, date range and every filter group except the inline chips — the
  /// web's "filter bar" set that drives KPI cards and tab counts.
  List<T> get baseVisible => _filter(skipFirst: true);

  List<T> _filter({required bool skipFirst}) {
    final q = _query.toLowerCase();
    if (_sel.length != widget.filters.length) _sel = [for (final _ in widget.filters) <String>{}];
    return (_all ?? const []).where((item) {
      for (var i = skipFirst ? 1 : 0; i < widget.filters.length; i++) {
        final s = _sel[i];
        if (s.isNotEmpty && !s.any((o) => widget.filters[i].test(item, o))) return false;
      }
      if (_range != null && widget.dateOf != null) {
        final d = widget.dateOf!(item);
        if (d == null) return false;
        final day = DateTime(d.year, d.month, d.day);
        if (day.isBefore(_range!.start) || day.isAfter(_range!.end)) return false;
      }
      if (q.isEmpty) return true;
      return widget.searchText(item).toLowerCase().contains(q);
    }).toList();
  }

  int get _sheetActive {
    var n = _range == null ? 0 : 1;
    for (var i = 1; i < _sel.length; i++) {
      n += _sel[i].length;
    }
    return n;
  }

  bool get _filtered => _query.isNotEmpty || _sel.any((s) => s.isNotEmpty) || _range != null;

  /// Whether a search, filter or date range is active (the web's "has filters").
  bool get isFiltered => _filtered;
  bool get _hasSheet => widget.filters.length > 1 || widget.dateOf != null;

  Future<void> _openSheet() async {
    final draft = [
      for (final s in _sel) {...s},
    ];
    var range = _range;
    await showPanelSheet<void>(
      context,
      title: 'Filters',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final c = ctx.panel;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.dateOf != null) ...[
                Text(
                  'Created date',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () async {
                    final now = DateTime.now();
                    final res = await showCompactDateRangePicker(
                      ctx,
                      firstDate: DateTime(now.year - 6),
                      lastDate: DateTime(now.year + 1),
                      initialRange: range,
                    );
                    if (res != null) setSheet(() => range = res.cleared ? null : res.range);
                  },
                  icon: const Icon(Icons.date_range_rounded, size: 18),
                  label: Text(
                    range == null ? 'From Date  →  To Date' : '${Fmt.date(range!.start)} – ${Fmt.date(range!.end)}',
                  ),
                ),
                const SizedBox(height: 14),
              ],
              for (var i = 1; i < widget.filters.length; i++) ...[
                Row(
                  children: [
                    Text(
                      widget.filters[i].label.isEmpty ? 'Filter' : widget.filters[i].label,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary),
                    ),
                    const Spacer(),
                    Text(
                      draft[i].isEmpty ? widget.filters[i].allLabel : '${draft[i].length} selected',
                      style: AppFonts.panel(size: 12, color: draft[i].isEmpty ? c.textSubtle : c.action),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final o in widget.filters[i].options)
                      FilterChip(
                        label: Text(widget.filters[i].display(o)),
                        selected: draft[i].contains(o),
                        onSelected: (on) => setSheet(() {
                          if (!widget.filters[i].multi) draft[i].clear();
                          on ? draft[i].add(o) : draft[i].remove(o);
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setSheet(() {
                        for (var i = 1; i < draft.length; i++) {
                          draft[i].clear();
                        }
                        range = null;
                      }),
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        setState(() {
                          for (var i = 1; i < draft.length; i++) {
                            _sel[i] = draft[i];
                          }
                          _range = range;
                          _shown = widget.pageSize;
                        });
                        Navigator.pop(ctx);
                      },
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTable(BuildContext context, List<T> rows) {
    final c = context.panel;
    final cols = widget.columns;
    final headStyle = AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.textSecondary, letterSpacing: 0.3);
    final cellStyle = AppFonts.panel(size: 12.5, color: c.textPrimary);
    Widget cell(String text, double width, TextStyle style, {bool end = false}) => SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: style,
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: c.bgMuted,
              child: Row(
                children: [
                  for (final col in cols) cell(col.label.toUpperCase(), col.width, headStyle, end: col.numeric),
                ],
              ),
            ),
            for (var i = 0; i < rows.length; i++)
              InkWell(
                onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(rows[i]),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.borderSubtle)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final col in cols)
                        col.cellBuilder != null
                            ? SizedBox(
                                width: col.width,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                  child: col.cellBuilder!(context, rows[i]),
                                ),
                              )
                            : cell(col.value(rows[i]), col.width, cellStyle, end: col.numeric),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (_all == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: reload);
    }
    final items = _visible;
    final header = widget.header?.call(context, _all!, items);
    final shown = items.length < _shown ? items.length : _shown;
    final first = widget.filters.isEmpty ? null : widget.filters.first;
    final base = first != null && widget.chipCounts ? baseVisible : <T>[];
    final tabs = {for (final t in widget.tabs) t.id: t};
    final openTab = tabs[_tab];
    String chipLabel(String o) {
      final tab = tabs[o];
      if (tab != null) return tab.label;
      if (first == null) return o;
      if (o == first.allLabel) {
        return widget.chipCounts ? '$o (${widget.allChipCount?.call(_all!) ?? base.length})' : o;
      }
      if (!widget.chipCounts) return first.display(o);
      return '${first.display(o)} (${base.where((x) => first.test(x, o)).length})';
    }

    final chips = first == null && tabs.isEmpty
        ? null
        : ChipFilterBar(
            options: [
              if (first != null) ...[first.allLabel, ...first.options],
              ...tabs.keys,
            ],
            selected: openTab != null
                ? openTab.id
                : (first == null || _sel[0].isEmpty ? (first?.allLabel ?? '') : _sel[0].first),
            labelOf: chipLabel,
            onSelected: (o) => setState(() {
              if (tabs.containsKey(o)) {
                _tab = o;
                return;
              }
              _tab = null;
              if (first == null) return;
              _sel[0] = o == first.allLabel ? <String>{} : {o};
              _shown = widget.pageSize;
            }),
          );

    // An extra tab replaces the search, totals and list with its own body.
    if (openTab != null) {
      return Column(
        children: [
          const SizedBox(height: 6),
          ?chips,
          Expanded(child: openTab.builder(context, header)),
        ],
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  key: ValueKey('search-$_searchVersion'),
                  hint: widget.searchHint,
                  onChanged: (v) => setState(() {
                    _query = v;
                    _shown = widget.pageSize;
                  }),
                ),
              ),
              if (_hasSheet) ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Filters',
                  onPressed: _openSheet,
                  icon: Badge(
                    isLabelVisible: _sheetActive > 0,
                    label: Text('$_sheetActive'),
                    backgroundColor: c.action,
                    child: const Icon(Icons.tune_rounded),
                  ),
                ),
              ],
            ],
          ),
        ),
        ?chips,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 8, 0),
          child: Row(
            children: [
              Text(
                'Total ${items.length} ${widget.noun}${items.length == 1 ? '' : 's'}',
                style: AppFonts.panel(size: 12.5, color: c.textMuted),
              ),
              const Spacer(),
              if (_loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              if (_filtered)
                TextButton.icon(
                  onPressed: resetFilters,
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: const Text('Reset'),
                ),
              if (widget.columns.isNotEmpty)
                IconButton(
                  tooltip: _table && !_calendar ? 'Card view' : 'Table view',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _table = _calendar || !_table;
                    _calendar = false;
                  }),
                  icon: Icon(
                    _table && !_calendar ? Icons.view_agenda_outlined : Icons.table_rows_outlined,
                    size: 20,
                  ),
                ),
              if (widget.calendar != null)
                IconButton(
                  tooltip: _calendar ? 'Card view' : 'Calendar view',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _calendar = !_calendar;
                    _table = false;
                  }),
                  icon: Icon(_calendar ? Icons.view_agenda_outlined : Icons.calendar_month_outlined, size: 20),
                ),
            ],
          ),
        ),
        if (_calendar && widget.calendar != null)
          Expanded(child: widget.calendar!(context, items, header))
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: reload,
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels > n.metrics.maxScrollExtent - 400 && _shown < items.length) {
                    setState(() => _shown += widget.pageSize);
                  }
                  return false;
                },
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                  itemCount: _table && widget.columns.isNotEmpty ? (items.isEmpty ? 1 : 2) : shown + 1,
                  separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 0 : 8),
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (header != null) ...[header, const SizedBox(height: 10)],
                          if (items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 40),
                              child: MessageView(
                                icon: widget.emptyIcon,
                                title: widget.emptyTitle,
                                message: _filtered ? 'Try a different search or filter.' : null,
                              ),
                            ),
                        ],
                      );
                    }
                    if (_table && widget.columns.isNotEmpty) {
                      return _buildTable(context, items.take(shown).toList());
                    }
                    return widget.itemBuilder(context, items[i - 1], reload);
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Deleted History (recycle bin), same as DeletedHistoryButton.jsx ──────────

/// Opens the deleted records of [entityType] (customer, rfq, company,
/// contact, agent) with Restore and — for super admins — Delete Permanently.
/// Calls [onRestored] after a restore. [module] is the web's module key:
/// crm-sales (default), order-management (order, dispatch) or
/// vendor-management (vendor).
Future<void> showDeletedHistory(
  BuildContext context, {
  required String entityType,
  required String title,
  String module = 'crm-sales',
  VoidCallback? onRestored,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.88,
      child: _DeletedHistory(entityType: entityType, module: module, title: title, onRestored: onRestored),
    ),
  );
}

class _DeletedHistory extends StatefulWidget {
  const _DeletedHistory({required this.entityType, required this.module, required this.title, this.onRestored});
  final String entityType;
  final String module;
  final String title;
  final VoidCallback? onRestored;

  @override
  State<_DeletedHistory> createState() => _DeletedHistoryState();
}

class _DeletedHistoryState extends State<_DeletedHistory> {
  late Future<List<Json>> _future = _load();
  String _q = '';
  String? _busy;

  Future<List<Json>> _load() =>
      CrmRecordsRepository.of(context).deletedRecords(widget.entityType, module: widget.module);

  Future<void> _restore(Json r) async {
    final label = str(r, const ['label'], 'Record');
    final ok = await confirmAction(
      context,
      title: 'Restore',
      message: 'Restore "$label" back to the list?',
      confirmLabel: 'Restore',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = idOf(r));
    String msg = '';
    final done = await crmRun(
      context,
      () async => msg = await CrmRecordsRepository.of(context).restoreDeletedRecord(idOf(r)),
    );
    if (!mounted) return;
    setState(() => _busy = null);
    if (done) {
      showSnack(context, msg);
      widget.onRestored?.call();
      setState(() => _future = _load());
    }
  }

  Future<void> _purge(Json r) async {
    final label = str(r, const ['label'], 'Record');
    final ok = await confirmAction(
      context,
      title: 'Delete Permanently',
      message: '"$label" will be erased forever and cannot be restored. Continue?',
      confirmLabel: 'Delete Forever',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = idOf(r));
    String msg = '';
    final done = await crmRun(
      context,
      () async => msg = await CrmRecordsRepository.of(context).purgeDeletedRecord(idOf(r)),
    );
    if (!mounted) return;
    setState(() => _busy = null);
    if (done) {
      showSnack(context, msg);
      setState(() => _future = _load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final superAdmin = staffPermissions(context).isSuperAdmin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
          child: Text(
            widget.title,
            style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: Text(
            'Restored records go back to the list with all their original details.',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PanelSearchField(
            hint: 'Search deleted records…',
            onChanged: (v) => setState(() => _q = v.toLowerCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Json>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const LoadingView();
              if (snap.hasError) {
                return MessageView(
                  icon: Icons.error_outline_rounded,
                  title: 'Could not load',
                  message: crmErrorText(snap.error!),
                  actionLabel: 'Try again',
                  onAction: () => setState(() => _future = _load()),
                );
              }
              final rows = (snap.data ?? const <Json>[])
                  .where(
                    (r) =>
                        _q.isEmpty ||
                        '${str(r, const ['label'])} ${str(r, const ['subLabel'])}'.toLowerCase().contains(_q),
                  )
                  .toList();
              if (rows.isEmpty) {
                return const MessageView(icon: Icons.delete_sweep_outlined, title: 'No deleted records');
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final r = rows[i];
                  final by = str(r, const ['deletedBy.formatted', 'deletedBy.name']);
                  final status = str(r, const ['status']);
                  final busy = _busy == idOf(r);
                  return PanelCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                str(r, const ['label'], 'Record'),
                                style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ),
                            if (status.isNotEmpty) Pill(status, color: crmStatusColor(context, status), dense: true),
                          ],
                        ),
                        if (str(r, const ['subLabel']).isNotEmpty)
                          Text(str(r, const ['subLabel']), style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                        const SizedBox(height: 4),
                        Text(
                          'Deleted ${Fmt.dateTime(dateOrNull(r, const ['deletedAt']))}${by.isEmpty ? '' : ' by $by'}',
                          style: AppFonts.panel(size: 12, color: c.textSubtle),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: busy ? null : () => _restore(r),
                              icon: const Icon(Icons.restore_rounded, size: 18),
                              label: const Text('Restore'),
                            ),
                            const SizedBox(width: 8),
                            if (superAdmin)
                              TextButton.icon(
                                onPressed: busy ? null : () => _purge(r),
                                style: TextButton.styleFrom(foregroundColor: c.danger),
                                icon: const Icon(Icons.delete_forever_rounded, size: 18),
                                label: const Text('Delete Permanently'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Two-column grid of KPI tiles.
class KpiGrid extends StatelessWidget {
  const KpiGrid({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(
        Row(
          children: [
            Expanded(child: Reveal(index: i, child: tiles[i])),
            const SizedBox(width: 8),
            Expanded(
              child: i + 1 < tiles.length ? Reveal(index: i + 1, child: tiles[i + 1]) : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

// ─── Small display helpers ────────────────────────────────────────────────────

class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.value, {super.key, this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppFonts.panel(
                size: bold ? 14.5 : 13.5,
                weight: bold ? FontWeight.w700 : FontWeight.w400,
                color: c.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: AppFonts.panel(
              size: bold ? 16 : 13.5,
              weight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Empty / error state inside a tab (scrollable so pull-to-refresh works).
class TabMessage extends StatelessWidget {
  const TabMessage({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 30, bottom: 20),
      child: Column(
        children: [
          MessageView(icon: icon, title: title, message: message),
          ?action,
        ],
      ),
    );
  }
}

/// Avatar with initials.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.name, {super.key, this.size = 42, this.color});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tint = color ?? c.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: c.isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(size * 0.27),
      ),
      alignment: Alignment.center,
      child: Text(
        Fmt.initials(name),
        style: AppFonts.panel(size: size * 0.36, weight: FontWeight.w700, color: tint),
      ),
    );
  }
}

/// Item for [crmMenu].
class CrmMenuItem {
  const CrmMenuItem(
    this.label,
    this.icon,
    this.onTap, {
    this.destructive = false,
    this.color,
    this.iconColor,
    this.bold = false,
    this.dividerBefore = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;
  final Color? color;
  final Color? iconColor;
  final bool bold;
  final bool dividerBefore;
}

/// Overflow menu (⋮) built from [items]; hidden when empty.
Widget crmMenu(
  BuildContext context,
  List<CrmMenuItem> items, {
  IconData icon = Icons.more_vert_rounded,
  bool boxed = false,
}) {
  if (items.isEmpty) return const SizedBox.shrink();
  final c = context.panel;
  return PopupMenuButton<int>(
    onSelected: (i) => items[i].onTap(),
    color: c.bgCard,
    surfaceTintColor: Colors.transparent,
    elevation: 6,
    constraints: const BoxConstraints(minWidth: 200),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: c.borderSubtle),
    ),
    child: boxed
        ? Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bgCard,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Icon(icon, size: 18, color: c.textMuted),
          )
        : Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, color: c.textPrimary),
          ),
    itemBuilder: (_) => [
      for (var i = 0; i < items.length; i++) ...[
        if (items[i].dividerBefore && i > 0) const PopupMenuDivider(height: 10),
        PopupMenuItem<int>(
          value: i,
          height: 40,
          child: Row(
            children: [
              RpcIcon(
                items[i].icon,
                size: 18,
                color: items[i].iconColor ?? items[i].color ?? (items[i].destructive ? c.danger : c.textSecondary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  items[i].label,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 13.5,
                    weight: items[i].bold ? FontWeight.w600 : FontWeight.w500,
                    color: items[i].color ?? (items[i].destructive ? c.danger : c.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}

// ─── Search picker sheet ──────────────────────────────────────────────────────

/// Full-height bottom sheet that loads options and lets the user search and
/// pick one. Returns null when dismissed.
Future<T?> showSearchPicker<T>(
  BuildContext context, {
  required String title,
  required Future<List<T>> Function() load,
  required String Function(T item) titleOf,
  String Function(T item)? subtitleOf,
  String Function(T item)? searchOf,
  Widget Function(T item)? leadingOf,
  String emptyText = 'No matches',
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.85,
      child: _SearchPicker<T>(
        title: title,
        load: load,
        titleOf: titleOf,
        subtitleOf: subtitleOf,
        searchOf: searchOf,
        leadingOf: leadingOf,
        emptyText: emptyText,
      ),
    ),
  );
}

class _SearchPicker<T> extends StatefulWidget {
  const _SearchPicker({
    required this.title,
    required this.load,
    required this.titleOf,
    required this.emptyText,
    this.subtitleOf,
    this.searchOf,
    this.leadingOf,
  });

  final String title;
  final Future<List<T>> Function() load;
  final String Function(T) titleOf;
  final String Function(T)? subtitleOf;
  final String Function(T)? searchOf;
  final Widget Function(T)? leadingOf;
  final String emptyText;

  @override
  State<_SearchPicker<T>> createState() => _SearchPickerState<T>();
}

class _SearchPickerState<T> extends State<_SearchPicker<T>> {
  late Future<List<T>> _future = widget.load();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Text(
              widget.title,
              style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PanelSearchField(
              hint: 'Search…',
              debounce: const Duration(milliseconds: 150),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: FutureBuilder<List<T>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) return const LoadingView();
                if (snap.hasError) {
                  return MessageView(
                    icon: Icons.error_outline_rounded,
                    title: 'Could not load',
                    message: crmErrorText(snap.error!),
                    actionLabel: 'Try again',
                    onAction: () => setState(() => _future = widget.load()),
                  );
                }
                final q = _q.toLowerCase();
                final items = (snap.data ?? const [])
                    .where((i) => q.isEmpty || (widget.searchOf ?? widget.titleOf)(i).toLowerCase().contains(q))
                    .toList();
                if (items.isEmpty) {
                  return MessageView(icon: Icons.search_off_rounded, title: widget.emptyText);
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
                  itemBuilder: (_, i) {
                    final item = items[i];
                    final sub = widget.subtitleOf?.call(item) ?? '';
                    return ListTile(
                      leading: widget.leadingOf?.call(item),
                      title: Text(
                        widget.titleOf(item),
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      subtitle: sub.isEmpty ? null : Text(sub, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                      onTap: () => Navigator.pop(context, item),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Tasks (customer reminders / company tasks) ───────────────────────────────

const taskValidators = [
  'Online Demo Meeting',
  'On-site Client Visit',
  'WhatsApp Appointment Reminder',
  'Follow-up Call',
  'Follow-up Email',
];

class TaskInput {
  const TaskInput({
    required this.title,
    required this.validator,
    required this.description,
    required this.due,
    required this.priority,
    required this.status,
  });
  final String title;
  final String validator;
  final String description;
  final DateTime due;
  final String priority;
  final String status;

  String get dateOnly => DateFormat('yyyy-MM-dd').format(due);
}

/// Create / edit a task. [priorities] differ between customers (Low…High)
/// and companies (…Urgent). Due date-time cannot be in the past.
Future<TaskInput?> showTaskSheet(
  BuildContext context, {
  Json? initial,
  List<String> priorities = const ['Low', 'Medium', 'High'],
  List<String> statuses = const ['Pending', 'Completed'],
}) {
  return showPanelSheet<TaskInput>(
    context,
    title: initial == null ? 'Add Task' : 'Edit Task',
    builder: (ctx) => _TaskForm(initial: initial, priorities: priorities, statuses: statuses),
  );
}

class _TaskForm extends StatefulWidget {
  const _TaskForm({this.initial, required this.priorities, required this.statuses});
  final Json? initial;
  final List<String> priorities;
  final List<String> statuses;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: str(widget.initial ?? const {}, const ['title']));
  late final _desc = TextEditingController(text: str(widget.initial ?? const {}, const ['description']));
  late String? _validator = _pick(str(widget.initial ?? const {}, const ['taskValidator']), taskValidators);
  late String _priority = _pick(str(widget.initial ?? const {}, const ['priority']), widget.priorities) ?? 'Medium';
  late String _status =
      _pick(str(widget.initial ?? const {}, const ['status']), widget.statuses) ?? widget.statuses.first;
  late DateTime? _due = dateOrNull(widget.initial ?? const {}, const ['dueDateTime', 'date']);

  static String? _pick(String v, List<String> options) => options.contains(v) ? v : null;

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(controller: _title, label: 'Task title', required: true, icon: Icons.task_alt_rounded),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Task type',
            value: _validator,
            items: taskValidators,
            onChanged: (v) => setState(() => _validator = v),
          ),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Due date & time',
            value: _due,
            withTime: true,
            required: true,
            firstDate: DateTime(now.year, now.month, now.day),
            onChanged: (v) => setState(() => _due = v),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PanelDropdown<String>(
                  label: 'Priority',
                  value: _priority,
                  items: widget.priorities.contains('Medium') ? widget.priorities : [...widget.priorities, 'Medium'],
                  onChanged: (v) => setState(() => _priority = v ?? 'Medium'),
                ),
              ),
              if (widget.initial != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: PanelDropdown<String>(
                    label: 'Status',
                    value: _status,
                    items: widget.statuses,
                    onChanged: (v) => setState(() => _status = v ?? _status),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          PanelTextField(controller: _desc, label: 'Description', maxLines: 3),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate() || _due == null) return;
              if (_due!.isBefore(DateTime.now().subtract(const Duration(minutes: 1))) &&
                  (widget.initial == null || _due != dateOrNull(widget.initial!, const ['dueDateTime', 'date']))) {
                showSnack(context, 'Due date and time cannot be in the past.');
                return;
              }
              Navigator.pop(
                context,
                TaskInput(
                  title: _title.text.trim(),
                  validator: _validator ?? '',
                  description: _desc.text.trim(),
                  due: _due!,
                  priority: _priority,
                  status: _status,
                ),
              );
            },
            child: Text(widget.initial == null ? 'Add Task' : 'Save Task'),
          ),
        ],
      ),
    );
  }
}

/// One task row with a done toggle and an edit / delete menu.
class TaskTile extends StatelessWidget {
  const TaskTile({super.key, required this.task, this.onToggle, this.onEdit, this.onDelete, this.tag});
  final Json task;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final status = str(task, const ['status'], 'Pending');
    final done = status.toLowerCase() == 'completed';
    final due = dateOrNull(task, const ['dueDateTime', 'date']);
    final overdue = !done && due != null && due.isBefore(DateTime.now());
    final priority = str(task, const ['priority']);
    final desc = str(task, const ['description']);
    final validator = str(task, const ['taskValidator']);
    final by = str(task, const ['assignedToName', 'createdByName']);
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(value: done, onChanged: onToggle == null ? null : (_) => onToggle!()),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    str(task, const ['title'], 'Task'),
                    style: AppFonts.panel(
                      size: 14,
                      weight: FontWeight.w700,
                      color: done ? c.textMuted : c.textPrimary,
                    ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                  ),
                  if (validator.isNotEmpty) Text(validator, style: AppFonts.panel(size: 12, color: c.action)),
                  if (desc.isNotEmpty)
                    Text(
                      desc,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Pill(status, color: crmStatusColor(context, status), dense: true),
                      if (priority.isNotEmpty)
                        Pill(
                          priority,
                          color: switch (priority.toLowerCase()) {
                            'high' || 'urgent' => c.danger,
                            'low' => c.textMuted,
                            _ => c.warning,
                          },
                          dense: true,
                        ),
                      if (tag != null) Pill(tag!, color: c.info, dense: true),
                      if (due != null)
                        Text(
                          Fmt.dateTime(due),
                          style: AppFonts.panel(size: 11.5, color: overdue ? c.danger : c.textMuted),
                        ),
                      if (by.isNotEmpty) Text('· $by', style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          crmMenu(context, [
            if (onEdit != null) CrmMenuItem('Edit', Icons.edit_outlined, onEdit!),
            if (onDelete != null) CrmMenuItem('Delete', Icons.delete_outline_rounded, onDelete!, destructive: true),
          ]),
        ],
      ),
    );
  }
}

/// Timeline entry (activity logs, notes, payments).
class TimelineTile extends StatelessWidget {
  const TimelineTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle = '',
    this.meta = '',
    this.color,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String meta;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tint = color ?? c.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: c.isDark ? 0.2 : 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
                if (subtitle.isNotEmpty)
                  Text(subtitle, style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.35)),
                if (meta.isNotEmpty) Text(meta, style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// KPI card with the web's uppercase label and a caption line
/// (e.g. "TOTAL AGENTS" / "Commissioned agents").
class CrmKpi extends StatelessWidget {
  const CrmKpi({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.caption = '',
    this.onTap,
  });

  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.textMuted, letterSpacing: 0.3),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary, height: 1.2),
                  ),
                ),
                if (caption.isNotEmpty)
                  Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, color: c.textSubtle),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Toolbar actions (the web ViewSwitcher's Import / Export / extra buttons) ──

class CrmAction {
  const CrmAction(this.label, this.icon, this.onTap, {this.color});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
}

/// A horizontally scrollable row of labelled toolbar buttons under the app
/// bar (Import, Export, Deleted History, Inactivity…).
class CrmActionBar extends StatelessWidget {
  const CrmActionBar(this.actions, {super.key});
  final List<CrmAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final c = context.panel;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Row(
          children: [
            for (final a in actions)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton.icon(
                  onPressed: a.onTap,
                  icon: Icon(a.icon, size: 16),
                  label: Text(a.label),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    foregroundColor: a.color ?? c.textPrimary,
                    side: BorderSide(color: c.border),
                    textStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Saves [rows] as an .xlsx (web Export) and reports the outcome.
Future<void> crmExport(
  BuildContext context, {
  required String fileBase,
  required String noun,
  required List<String> headers,
  required List<List<Object?>> rows,
  String? sheetName,
}) async {
  if (rows.isEmpty) {
    showSnack(context, 'No $noun to export.');
    return;
  }
  try {
    final saved = await exportXlsx(fileBase: fileBase, headers: headers, rows: rows, sheetName: sheetName);
    if (saved && context.mounted) showSnack(context, '${rows.length} $noun exported successfully.');
  } catch (e) {
    if (context.mounted) showCrmError(context, e);
  }
}

// ─── Excel import (ImportCustomersModal / ImportContactsModal) ────────────────

/// One template column: [aliases] are normalised header names that map to
/// [key] (the web's HEADER_ALIASES).
class CrmImportColumn {
  const CrmImportColumn(this.key, this.label, {this.required = false, this.example = '', this.aliases = const []});
  final String key;
  final String label;
  final bool required;
  final String example;
  final List<String> aliases;

  String get header => required ? '$label *' : label;
}

class CrmImportSpec {
  const CrmImportSpec({
    required this.title,
    required this.noun,
    required this.templateFile,
    required this.sheetName,
    required this.columns,
    required this.validate,
    required this.submit,
    this.uniqueKey,
    this.uniqueValue,
    this.notes = const [],
  });

  final String title;
  final String noun;
  final String templateFile;
  final String sheetName;
  final List<CrmImportColumn> columns;

  /// Normalises the row in place and returns its errors.
  final List<String> Function(Map<String, dynamic> row) validate;

  /// Sends the valid rows; returns the server response.
  final Future<Json> Function(List<Json> records, String duplicateAction) submit;

  /// Field that must be unique inside the file (mobile / phone).
  final String? uniqueKey;

  /// Normalises the [uniqueKey] value before the in-file duplicate check.
  final String Function(String value)? uniqueValue;
  final List<String> notes;
}

class _ImportRow {
  _ImportRow(this.rowNumber, this.data, this.errors);
  final int rowNumber;
  final Map<String, dynamic> data;
  final List<String> errors;
  bool get valid => errors.isEmpty;
}

/// Opens the import sheet. Returns true when at least one record was
/// imported or updated.
Future<bool> showCrmImport(BuildContext context, CrmImportSpec spec) async {
  final done = await showPanelSheet<bool>(
    context,
    title: spec.title,
    builder: (_) => _ImportSheet(spec: spec),
  );
  return done == true;
}

class _ImportSheet extends StatefulWidget {
  const _ImportSheet({required this.spec});
  final CrmImportSpec spec;

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  String? _fileName;
  String? _parseError;
  List<_ImportRow> _rows = const [];
  String _duplicate = 'skip';
  bool _busy = false;
  Json? _result;

  CrmImportSpec get _spec => widget.spec;

  String? _fieldFor(String header) {
    final h = normalizeHeader(header.replaceAll(RegExp(r'\(.*?\)'), '').replaceAll('*', ''));
    if (h.isEmpty) return null;
    for (final c in _spec.columns) {
      if (c.aliases.contains(h) || normalizeHeader(c.label) == h || c.key.toLowerCase() == h) return c.key;
    }
    return null;
  }

  Future<void> _downloadTemplate() async {
    final bytes = buildXlsx(
      sheetName: _spec.sheetName,
      headers: [for (final c in _spec.columns) c.header],
      rows: [
        [for (final c in _spec.columns) c.example],
        const [],
        for (final n in _spec.notes) [n],
      ],
    );
    try {
      final saved = await saveXlsxBytes(_spec.templateFile, bytes);
      if (saved && mounted) showSnack(context, 'Template saved');
    } catch (e) {
      if (mounted) showSnack(context, 'Could not save the template: $e');
    }
  }

  Future<void> _pick() async {
    SheetData? sheet;
    try {
      sheet = await pickSpreadsheet(preferredSheet: _spec.sheetName);
    } catch (e) {
      setState(() => _parseError = 'Could not read the file: $e');
      return;
    }
    if (sheet == null || !mounted) return;
    final mapping = {for (final h in sheet.headers) h: _fieldFor(h)};
    final mapped = mapping.values.whereType<String>().toSet();
    final missing = _spec.columns.where((c) => c.required && !mapped.contains(c.key)).map((c) => c.label).toList();
    if (missing.isEmpty && sheet.rows.isEmpty) {
      setState(() {
        _fileName = sheet!.fileName;
        _rows = const [];
        _parseError = 'The file has no data rows.';
      });
      return;
    }
    if (missing.isNotEmpty) {
      setState(() {
        _fileName = sheet!.fileName;
        _rows = const [];
        _parseError = 'Missing mandatory column(s): ${missing.join(', ')}. Download the template and try again.';
      });
      return;
    }
    final firstHeader = sheet.headers.isEmpty ? '' : sheet.headers.first;
    final rows = <_ImportRow>[];
    final seen = <String, int>{};
    for (var i = 0; i < sheet.rows.length; i++) {
      final raw = sheet.rows[i];
      if ((raw[firstHeader] ?? '').trim().toUpperCase().startsWith('NOTES')) break;
      if (raw.values.every((v) => v.trim().isEmpty)) continue;
      final data = <String, dynamic>{};
      raw.forEach((h, v) {
        final key = mapping[h];
        if (key != null && v.trim().isNotEmpty) data[key] = v.trim();
      });
      final rowNumber = i + 2;
      final errors = _spec.validate(data);
      final uk = _spec.uniqueKey;
      if (errors.isEmpty && uk != null && '${data[uk] ?? ''}'.isNotEmpty) {
        final value = _spec.uniqueValue?.call('${data[uk]}') ?? '${data[uk]}';
        if (seen.containsKey(value)) {
          errors.add('Duplicate ${uk == 'mobile' ? 'mobile' : 'phone'} in file (same as row ${seen[value]})');
        } else {
          seen[value] = rowNumber;
        }
      }
      rows.add(_ImportRow(rowNumber, data, errors));
    }
    final tooMany = rows.length > 2000;
    setState(() {
      _fileName = sheet!.fileName;
      _rows = tooMany ? const [] : rows;
      _parseError = rows.isEmpty
          ? 'The file has no data rows.'
          : tooMany
          ? 'The file has ${rows.length} rows. Maximum 2000 ${_spec.noun}s per import.'
          : null;
      _result = null;
    });
  }

  Future<void> _import() async {
    final valid = _rows.where((r) => r.valid).toList();
    if (valid.isEmpty) {
      showSnack(context, 'No valid ${_spec.noun} records to import. Please fix the highlighted rows.');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await _spec.submit([
        for (final r in valid) {...r.data, 'rowNumber': r.rowNumber},
      ], _duplicate);
      if (!mounted) return;
      final stats = res['data'] is Map ? asJson(res['data']) : res;
      setState(
        () => _result = {
          ...stats,
          'message': str(res, const ['message']),
        },
      );
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final result = _result;
    if (result != null) {
      final imported = numOr(result, const ['importedCount']).toInt();
      final updated = numOr(result, const ['updatedCount']).toInt();
      final skipped = numOr(result, const ['skippedCount']).toInt();
      final errors = asJsonList(result['errors']);
      final notSent = _rows.where((r) => !r.valid).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            imported + updated > 0 ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            size: 44,
            color: imported + updated > 0 ? c.success : c.warning,
          ),
          const SizedBox(height: 8),
          if (str(result, const ['message']).isNotEmpty)
            Text(
              str(result, const ['message']),
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 14, color: c.textPrimary),
            ),
          const SizedBox(height: 10),
          AmountRow('Imported', '$imported'),
          AmountRow('Updated', '$updated'),
          AmountRow('Skipped (already exist)', '$skipped'),
          if (notSent > 0) AmountRow('Not sent (invalid rows)', '$notSent', color: c.danger),
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Server errors',
              style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.danger),
            ),
            for (final e in errors.take(20))
              Text(
                'Row ${str(e, const ['row', 'rowNumber'], '?')}: ${str(e, const ['message', 'error', 'reason'])}',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context, imported + updated > 0), child: const Text('Done')),
        ],
      );
    }
    final valid = _rows.where((r) => r.valid).length;
    final invalid = _rows.length - valid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Upload the Excel template (.xlsx) or a CSV file to bulk create or update ${_spec.noun}s. '
          'Mandatory columns (marked *): ${_spec.columns.where((x) => x.required).map((x) => x.label).join(', ')}.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _downloadTemplate,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Template'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(_fileName == null ? 'Choose File' : 'Change File'),
              ),
            ),
          ],
        ),
        if (_fileName != null) ...[
          const SizedBox(height: 10),
          Text(
            _fileName!,
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
          ),
        ],
        if (_parseError != null) ...[
          const SizedBox(height: 8),
          Text(_parseError!, style: AppFonts.panel(size: 12.5, color: c.danger)),
        ],
        if (_rows.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Pill('$valid valid', color: c.success, dense: true),
              const SizedBox(width: 6),
              if (invalid > 0) Pill('$invalid with errors', color: c.danger, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          for (final r in _rows.where((r) => !r.valid).take(25))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Row ${r.rowNumber}: ${r.errors.join('; ')}',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Existing records',
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'skip', label: Text('Skip Existing')),
              ButtonSegment(value: 'update', label: Text('Update Existing')),
            ],
            selected: {_duplicate},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _duplicate = s.first),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy || valid == 0 ? null : _import,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_upload_outlined, size: 18),
            label: Text('Import $valid ${_spec.noun}${valid == 1 ? '' : 's'}'),
          ),
        ],
      ],
    );
  }
}

/// A [FormSection] card without a heading, for web form groups that have no
/// section title.
class CrmFormGroup extends StatelessWidget {
  const CrmFormGroup({super.key, required this.children, this.spacing = 12});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) => PanelCard(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: spacing),
          children[i],
        ],
      ],
    ),
  );
}
