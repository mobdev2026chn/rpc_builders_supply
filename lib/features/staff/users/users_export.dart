import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/utils/spreadsheet.dart';
import '../../../widgets/common.dart';

// Excel / CSV export of the User & Role tables — the web's `I$` (CSV) and
// `L$` (Excel, one "Data" sheet) with the same column labels and file names.

/// One export column: header label and the value of a row.
typedef ExportColumn<T> = (String label, String Function(T row) value);

/// `P$`: quotes a CSV cell when it holds a quote, comma or newline.
String csvCell(String value) =>
    RegExp(r'[",\n]').hasMatch(value) ? '"${value.replaceAll('"', '""')}"' : value;

String csvTable<T>(List<ExportColumn<T>> columns, List<T> rows) => [
  columns.map((c) => csvCell(c.$1)).join(','),
  for (final r in rows) columns.map((c) => csvCell(c.$2(r))).join(','),
].join('\n');

/// `YYYY-MM-DD` stamp used in the export file names.
String exportStamp([DateTime? now]) => DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());

/// Saves [rows] as `<fileBase>.csv` or `<fileBase>.xlsx`. Returns true when saved.
Future<bool> saveTableExport<T>({
  required bool csv,
  required String fileBase,
  required List<ExportColumn<T>> columns,
  required List<T> rows,
}) async {
  if (csv) {
    final bytes = Uint8List.fromList(utf8.encode(csvTable(columns, rows)));
    final uri = await fp.FilePicker.saveFile(
      fileName: '$fileBase.csv',
      bytes: bytes,
      mimeType: 'text/csv',
      dialogTitle: 'Save export',
    );
    return uri != null;
  }
  final bytes = buildXlsx(
    sheetName: 'Data',
    headers: [for (final c in columns) c.$1],
    rows: [
      for (final r in rows) [for (final c in columns) c.$2(r)],
    ],
  );
  return saveXlsxBytes('$fileBase.xlsx', bytes);
}

/// "Export" button with the web's two choices: Excel (.xlsx) and CSV (.csv).
class ExportMenuButton extends StatelessWidget {
  const ExportMenuButton({super.key, required this.onExport, this.enabled = true});

  /// Called with `true` for CSV, `false` for Excel.
  final Future<void> Function(bool csv) onExport;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<bool>(
      tooltip: 'Export',
      enabled: enabled,
      icon: const Icon(Icons.file_download_outlined),
      onSelected: (csv) async {
        try {
          await onExport(csv);
        } catch (e) {
          if (context.mounted) showErrorSnack(context, e);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: false, child: Text('Export as Excel (.xlsx)')),
        PopupMenuItem(value: true, child: Text('Export as CSV (.csv)')),
      ],
    );
  }
}
