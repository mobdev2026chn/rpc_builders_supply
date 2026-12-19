import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;

// CSV downloads of the order and payment pages (the web's "Export as CSV").
// Excel exports go through exportXlsx in core/utils/spreadsheet.dart.

/// [headers] and [rows] as CSV text, every cell quoted.
String csvText(List<String> headers, List<List<Object?>> rows) {
  String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
  return [headers.map(cell).join(','), for (final r in rows) r.map(cell).join(',')].join('\n');
}

/// Saves a UTF-8 (with BOM, so Excel reads ₹) .csv file named [fileName] to a
/// location the user picks. Returns true when saved, false when cancelled.
Future<bool> saveCsvFile({
  required String fileName,
  required List<String> headers,
  required List<List<Object?>> rows,
}) async {
  final bytes = Uint8List.fromList(utf8.encode('﻿${csvText(headers, rows)}'));
  final uri = await fp.FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: 'text/csv',
    dialogTitle: 'Save export',
  );
  return uri != null;
}
