import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import 'staff_widgets.dart';

/// Loads a full list once and filters it on the device — the web panel does
/// the same for customers, RFQs, orders, vendors and inventory.
class FilterableList<T> extends StatefulWidget {
  const FilterableList({
    super.key,
    required this.load,
    required this.searchText,
    required this.itemBuilder,
    this.filters = const [],
    this.filterTest,
    this.searchHint = 'Search…',
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyTitle = 'Nothing here yet',
    this.summaryBuilder,
    this.noun = 'record',
  });

  final Future<List<T>> Function() load;
  final String Function(T item) searchText;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;

  /// Filter chip labels; "All" is added in front automatically.
  final List<String> filters;
  final bool Function(T item, String filter)? filterTest;
  final String searchHint;
  final IconData emptyIcon;
  final String emptyTitle;
  final Widget Function(BuildContext context, List<T> all)? summaryBuilder;
  final String noun;

  @override
  State<FilterableList<T>> createState() => _FilterableListState<T>();
}

class _FilterableListState<T> extends State<FilterableList<T>> {
  List<T>? _all;
  Object? _error;
  bool _loading = true;
  String _query = '';
  String? _filter;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _all = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_all != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<T> get _visible {
    final q = _query.toLowerCase();
    return (_all ?? const []).where((item) {
      if (_filter != null && widget.filterTest != null && !widget.filterTest!(item, _filter!)) return false;
      if (q.isEmpty) return true;
      return widget.searchText(item).toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (_all == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: _reload);
    }
    final items = _visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: PanelSearchField(hint: widget.searchHint, onChanged: (v) => setState(() => _query = v)),
        ),
        if (widget.filters.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              children: [
                for (final f in [null, ...widget.filters])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f ?? 'All'),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Text(
                '${items.length} ${widget.noun}${items.length == 1 ? '' : 's'}',
                style: AppFonts.panel(size: 12.5, color: c.textMuted),
              ),
              const Spacer(),
              if (_loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: items.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 60),
                      MessageView(
                        icon: widget.emptyIcon,
                        title: widget.emptyTitle,
                        message: _query.isNotEmpty || _filter != null ? 'Try a different search or filter.' : null,
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 32),
                    itemCount: items.length + (widget.summaryBuilder != null ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      if (widget.summaryBuilder != null) {
                        if (i == 0) return widget.summaryBuilder!(context, _all!);
                        return widget.itemBuilder(context, items[i - 1], _reload);
                      }
                      return widget.itemBuilder(context, items[i], _reload);
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
