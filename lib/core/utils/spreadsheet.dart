import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart' as fp;
import 'package:intl/intl.dart' show DateFormat;

import 'uploads.dart';

// Excel export / import shared by the ERP modules, matching the web panel's
// xlsx (SheetJS) Export and Import buttons: export saves an .xlsx file chosen
// by the user (Downloads, Drive…); import reads the first sheet of an .xlsx
// or a .csv into header → value maps.

const _xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

xl.CellValue? _cell(Object? v) => switch (v) {
  null => null,
  int i => xl.IntCellValue(i),
  double d => xl.DoubleCellValue(d),
  bool b => xl.BoolCellValue(b),
  DateTime t => xl.TextCellValue(DateFormat('dd MMM yyyy, hh:mm a').format(t.toLocal())),
  _ => xl.TextCellValue('$v'),
};

/// Builds an .xlsx workbook with one sheet ([sheetName]) holding [headers]
/// and [rows] (ints, doubles, bools, DateTimes or text).
Uint8List buildXlsx({
  required String sheetName,
  required List<String> headers,
  required List<List<Object?>> rows,
}) {
  final book = xl.Excel.createExcel();
  final defaultSheet = book.getDefaultSheet() ?? 'Sheet1';
  final name = sheetName.length > 31 ? sheetName.substring(0, 31) : sheetName;
  if (defaultSheet != name) book.rename(defaultSheet, name);
  final sheet = book[name];
  sheet.appendRow(headers.map(xl.TextCellValue.new).toList());
  for (final row in rows) {
    sheet.appendRow(row.map(_cell).toList());
  }
  return Uint8List.fromList(book.encode() ?? const []);
}

/// Saves an Excel export to a location the user picks. Returns true when
/// saved, false when the user cancelled. [fileBase] gets a date suffix and
/// `.xlsx`, e.g. `Leads_2026-12-10.xlsx` like the web.
Future<bool> exportXlsx({
  required String fileBase,
  required List<String> headers,
  required List<List<Object?>> rows,
  String? sheetName,
}) async {
  final bytes = buildXlsx(sheetName: sheetName ?? fileBase, headers: headers, rows: rows);
  final stamp = DateFormat('yyyy-MM-dd').format(DateTime.now());
  final uri = await fp.FilePicker.saveFile(
    fileName: '${fileBase}_$stamp.xlsx',
    bytes: bytes,
    mimeType: _xlsxMime,
    dialogTitle: 'Save export',
  );
  return uri != null;
}

/// Saves a ready-made workbook (e.g. an import template) to a location the
/// user picks. Returns true when saved.
Future<bool> saveXlsxBytes(String fileName, Uint8List bytes) async {
  final uri = await fp.FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: _xlsxMime);
  return uri != null;
}

/// Rows read from a spreadsheet: [headers] in sheet order and one map per
/// non-empty data row (header → trimmed text).
class SheetData {
  const SheetData(this.fileName, this.headers, this.rows);

  final String fileName;
  final List<String> headers;
  final List<Map<String, String>> rows;
}

/// Lets the user pick an .xlsx / .csv file and reads its first sheet (or the
/// sheet named [preferredSheet] when present). Returns null when cancelled.
Future<SheetData?> pickSpreadsheet({String? preferredSheet}) async {
  final files = await pickDocuments(extensions: const ['xlsx', 'csv']);
  if (files.isEmpty) return null;
  final file = files.first;
  final bytes = await file.file.readAsBytes();
  final table = file.extension == 'csv'
      ? _parseCsv(utf8.decode(bytes, allowMalformed: true))
      : _readXlsx(bytes, preferredSheet);
  return _toSheetData(file.name, table);
}

List<List<String>> _readXlsx(List<int> bytes, String? preferredSheet) {
  final book = xl.Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) return const [];
  final sheet = (preferredSheet != null ? book.tables[preferredSheet] : null) ?? book.tables.values.first;
  return [
    for (final row in sheet.rows) [for (final c in row) _cellText(c?.value)],
  ];
}

String _cellText(xl.CellValue? v) => switch (v) {
  null => '',
  xl.TextCellValue t => t.value.toString().trim(),
  xl.IntCellValue i => '${i.value}',
  xl.DoubleCellValue d => d.value == d.value.roundToDouble() ? '${d.value.toInt()}' : '${d.value}',
  xl.DateCellValue d =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
  xl.DateTimeCellValue d =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
  xl.BoolCellValue b => '${b.value}',
  _ => v.toString().trim(),
};

/// RFC 4180 CSV parser (quoted fields, escaped quotes, CRLF / LF).
List<List<String>> _parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  final src = text.startsWith('﻿') ? text.substring(1) : text;
  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < src.length && src[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      row.add(field.toString().trim());
      field.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < src.length && src[i + 1] == '\n') i++;
      row.add(field.toString().trim());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(ch);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString().trim());
    rows.add(row);
  }
  return rows;
}

SheetData _toSheetData(String fileName, List<List<String>> table) {
  final nonEmpty = table.where((r) => r.any((c) => c.isNotEmpty)).toList();
  if (nonEmpty.isEmpty) return SheetData(fileName, const [], const []);
  final headers = nonEmpty.first.map((h) => h.trim()).toList();
  final rows = <Map<String, String>>[];
  for (final r in nonEmpty.skip(1)) {
    final map = <String, String>{};
    for (var i = 0; i < headers.length; i++) {
      if (headers[i].isEmpty) continue;
      map[headers[i]] = i < r.length ? r[i] : '';
    }
    rows.add(map);
  }
  return SheetData(fileName, headers, rows);
}

/// Lower-cases and strips spaces / punctuation so "Mobile No." matches
/// "mobileno" — the web import uses the same header normalisation.
String normalizeHeader(String header) => header.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
