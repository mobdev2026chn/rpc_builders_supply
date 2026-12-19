import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart' show buildXlsx, saveXlsxBytes;

// Pieces shared by the screens that mirror the web panel's antd tables
// (inventory items, stock movements, report records): the table pager and the
// "Export as CSV / Excel" files the web writes with its I$ / L$ helpers.

/// A value the way the web shows it in a table cell or an export: JavaScript's
/// `String(v)` (whole doubles without ".0", `true` / `false`), with populated
/// references reduced to their name.
String jsString(Object? v) => switch (v) {
  null => '',
  double d when d.isFinite && d == d.roundToDouble() => d.toInt().toString(),
  Map m => str(asJson(m), const ['name', 'fullName', 'title'], jsonEncode(m)),
  List l => l.map(jsString).join(','),
  _ => '$v',
};

/// One CSV cell, quoted only when it holds a quote, comma or newline (the web's P$).
String csvCell(Object? v) {
  final s = jsString(v);
  return RegExp(r'[",\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// The CSV text the web's I$ writes: a header row of [headers], then [rows].
String csvText(List<String> headers, List<List<Object?>> rows) =>
    '${headers.map(csvCell).join(',')}\n${rows.map((r) => r.map(csvCell).join(',')).join('\n')}';

/// Saves [fileName] (with extension) as UTF-8 CSV where the user picks; true when saved.
Future<bool> saveCsvExport(String fileName, List<String> headers, List<List<Object?>> rows) async {
  // The BOM lets Excel read ₹ and Tamil text; the cells are the web's.
  final bytes = Uint8List.fromList(utf8.encode('﻿${csvText(headers, rows)}'));
  final uri = await fp.FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: 'text/csv',
    dialogTitle: 'Save export',
  );
  return uri != null;
}

/// Saves [fileName] (with extension) as an .xlsx workbook with one "Data" sheet
/// of text cells, like the web's L$ (SheetJS aoa_to_sheet of String values).
Future<bool> saveXlsxExport(String fileName, List<String> headers, List<List<Object?>> rows) => saveXlsxBytes(
  fileName,
  buildXlsx(
    sheetName: 'Data',
    headers: headers,
    rows: [
      for (final r in rows) [for (final v in r) jsString(v)],
    ],
  ),
);

/// KPI cards two to a row (the web's `xs={12}` columns), any widget type.
class TwoColumnGrid extends StatelessWidget {
  const TwoColumnGrid({super.key, required this.children, this.spacing = 8});
  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i += 2)
          Padding(
            padding: EdgeInsets.only(bottom: i + 2 < children.length ? spacing : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: children[i]),
                  SizedBox(width: spacing),
                  Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The antd table pager: "1-10 of 42 inventory items", a page-size menu and
/// previous / next. [page] is 1-based.
class PagerBar extends StatelessWidget {
  const PagerBar({
    super.key,
    required this.page,
    required this.pageSize,
    required this.total,
    required this.onPage,
    this.onPageSize,
    this.sizes = const [10, 25, 50, 100],
    this.noun = '',
  });

  final int page;
  final int pageSize;
  final int total;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onPageSize;
  final List<int> sizes;

  /// Text after the total, e.g. " inventory items" (with its leading space).
  final String noun;

  static int pagesFor(int total, int pageSize) => total <= 0 ? 1 : (total / pageSize).ceil();

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pages = pagesFor(total, pageSize);
    final current = page.clamp(1, pages);
    final from = total == 0 ? 0 : (current - 1) * pageSize + 1;
    final to = (current * pageSize).clamp(0, total);
    return Row(
      children: [
        Expanded(
          child: Text('$from-$to of $total$noun', style: AppFonts.panel(size: 12, color: c.textMuted)),
        ),
        if (onPageSize != null)
          PopupMenuButton<int>(
            tooltip: 'Page size',
            initialValue: pageSize,
            onSelected: onPageSize,
            itemBuilder: (_) => [for (final s in sizes) PopupMenuItem(value: s, child: Text('$s / page'))],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(
                '$pageSize / page',
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ),
          ),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: current > 1 ? () => onPage(current - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          '$current / $pages',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
        ),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: current < pages ? () => onPage(current + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// The web's "Export" dropdown: Excel or CSV. Calls [onExport] with `excel` / `csv`.
class ExportMenuButton extends StatelessWidget {
  const ExportMenuButton({
    super.key,
    required this.onExport,
    this.busy = false,
    this.excelLabel = 'Export as Excel (.xlsx)',
    this.csvFirst = false,
    this.tooltip = 'Export',
  });
  final ValueChanged<String> onExport;
  final bool busy;

  /// The Excel entry's text; the reports page says ".xls".
  final String excelLabel;

  /// The reports page lists CSV first; the inventory pages list Excel first.
  final bool csvFirst;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final excel = PopupMenuItem(value: 'excel', child: Text(excelLabel));
    const csv = PopupMenuItem(value: 'csv', child: Text('Export as CSV (.csv)'));
    return PopupMenuButton<String>(
      tooltip: tooltip,
      icon: const Icon(Icons.file_download_outlined),
      onSelected: onExport,
      itemBuilder: (_) => csvFirst ? [csv, excel] : [excel, csv],
    );
  }
}
