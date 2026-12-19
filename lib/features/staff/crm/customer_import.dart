import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart' show saveXlsxBytes;
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';

// Customer bulk import — mirrors the live web import modal (template columns,
// header aliases, per-row validation, sample-row guard, duplicate action,
// preview and result), with its own sheet so row numbers match the file.

const _sources = {
  'indiamart': 'indiamart',
  'facebook': 'facebook',
  'website': 'website',
  'direct': 'direct',
  'referral': 'referel',
  'referel': 'referel',
  'agent': 'agent',
};
const _sourceLabels = ['Indiamart', 'Facebook', 'Website', 'Direct', 'Referral', 'Agent'];
const _customerTypes = [
  'Retail Buyer',
  'Contractor',
  'Builder',
  'Company',
  'Regular Buyer',
  'Wholesale Buyer',
];
final _gstRe = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

/// "14-11-2026" / "2026-11-14" → "2026-11-14"; "" for blank; null when invalid.
String? parseImportDate(Object? value) {
  final raw = '${value ?? ''}'.trim();
  if (raw.isEmpty) return '';
  String? build(int y, int m, int d) {
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return '$y-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';
  }

  var m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(raw);
  if (m != null) return build(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  // Excel date cells come back from the shared reader as yyyy-MM-dd.
  m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(raw);
  if (m != null) return build(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return null;
}

/// Builds the import spec. [staff] validates "Assigned Staff" like the web
/// (full name or email, case-insensitive); an empty list skips the check.
CrmImportSpec customerImportSpec(CrmRecordsRepository repo, List<StaffOption> staff) {
  final staffLookup = <String, String>{};
  for (final s in staff) {
    for (final k in [s.name, s.email, s.raw['name'], s.raw['fullName']]) {
      final key = '${k ?? ''}'.trim().toLowerCase();
      if (key.isNotEmpty) staffLookup[key] = s.name;
    }
  }
  const sampleName = 'Suresh Kumar';
  const sampleMobile = '9876543210';

  List<String> validate(Map<String, dynamic> row) {
    final errors = <String>[];
    String v(String k) => '${row[k] ?? ''}'.trim();

    if (v('name').isEmpty) errors.add('Customer Name is required');

    final digits = v('mobile').replaceAll(RegExp(r'\D'), '');
    final mobile = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    if (mobile.isEmpty) {
      errors.add('Mobile Number is required');
    } else if (!RegExp(r'^[6-9]\d{9}$').hasMatch(mobile)) {
      errors.add('Mobile must be 10 digits starting 6-9');
    } else {
      row['mobile'] = mobile;
    }

    final type = v('customerType');
    if (type.isEmpty) {
      errors.add('Customer Type is required');
    } else {
      final match = _customerTypes.where((t) => t.toLowerCase() == type.toLowerCase()).firstOrNull;
      if (match != null) {
        row['customerType'] = match;
      } else {
        errors.add('Customer Type must be one of: ${_customerTypes.join(', ')}');
      }
    }

    final source = v('source').toLowerCase();
    if (source.isEmpty) {
      errors.add('Source is required');
    } else if (_sources[source] != null) {
      row['source'] = _sources[source];
    } else {
      errors.add('Source must be one of: ${_sourceLabels.join(', ')}');
    }

    if (v('email').isNotEmpty && !_emailRe.hasMatch(v('email'))) errors.add('Invalid email format');

    for (final key in const ['dob', 'customerDate']) {
      final parsed = parseImportDate(row[key]);
      if (parsed == null) {
        errors.add('${key == 'dob' ? 'Date of Birth' : 'Customer Date'} must be DD-MM-YYYY');
      } else {
        row[key] = parsed;
      }
    }

    if (v('gst').isNotEmpty) {
      final gst = v('gst').toUpperCase().replaceAll(RegExp(r'\s'), '');
      row['gst'] = gst;
      if (!_gstRe.hasMatch(gst)) errors.add('Invalid GSTIN (15 characters)');
    }

    if (v('pincode').isNotEmpty) {
      final pin = v('pincode').replaceAll(RegExp(r'\s'), '');
      row['pincode'] = pin;
      if (!RegExp(r'^\d{6}$').hasMatch(pin)) errors.add('Pincode must be 6 digits');
    }

    row['country'] = 'India';
    row['state'] = 'Tamil Nadu';

    if (v('district').isNotEmpty) {
      final match = tamilNaduDistricts
          .where((d) => d.toLowerCase() == v('district').toLowerCase())
          .firstOrNull;
      if (match != null) {
        row['district'] = match;
      } else {
        errors.add('"${v('district')}" is not a Tamil Nadu district');
      }
    }

    if (v('assignedTo').isNotEmpty && staffLookup.isNotEmpty) {
      final name = staffLookup[v('assignedTo').toLowerCase()];
      if (name != null) {
        row['assignedTo'] = name;
      } else {
        errors.add('Assigned Staff "${v('assignedTo')}" not found');
      }
    }

    if (mobile == sampleMobile && v('name').toLowerCase() == sampleName.toLowerCase()) {
      errors.insert(0, 'Sample row — delete it before uploading');
    }
    return errors;
  }

  return CrmImportSpec(
    title: 'Import Customers',
    noun: 'customer',
    templateFile: 'RPC_Customers_Import_Template.xlsx',
    sheetName: 'Customer Import',
    uniqueKey: 'mobile',
    columns: const [
      CrmImportColumn(
        'name',
        'Customer Name',
        required: true,
        example: sampleName,
        aliases: ['customername', 'name', 'clientname', 'fullname', 'customer', 'contactname'],
      ),
      CrmImportColumn(
        'mobile',
        'Mobile Number',
        required: true,
        example: sampleMobile,
        aliases: ['mobilenumber', 'mobile', 'phone', 'phonenumber', 'contactnumber', 'mobileno'],
      ),
      CrmImportColumn(
        'email',
        'Email',
        example: 'suresh.kumar@skconstructions.com',
        aliases: ['email', 'emailid', 'emailaddress', 'mail'],
      ),
      CrmImportColumn(
        'dob',
        'Date of Birth (DD-MM-YYYY)',
        example: '12-08-1985',
        aliases: ['dateofbirth', 'dob', 'birthdate'],
      ),
      CrmImportColumn(
        'customerType',
        'Customer Type',
        required: true,
        example: 'Builder',
        aliases: ['customertype', 'type', 'clienttype'],
      ),
      CrmImportColumn(
        'source',
        'Source',
        required: true,
        example: 'Referral',
        aliases: ['source', 'customersource', 'leadsource'],
      ),
      CrmImportColumn(
        'customerDate',
        'Customer Date (DD-MM-YYYY)',
        example: '14-11-2026',
        aliases: ['customerdate', 'createddate', 'date'],
      ),
      CrmImportColumn(
        'company',
        'Customer Company Name',
        example: 'SK Constructions & Infra',
        aliases: [
          'customercompanyname',
          'companyfirmname',
          'company',
          'companyname',
          'firmname',
          'firm',
          'businessname',
        ],
      ),
      CrmImportColumn(
        'gst',
        'GSTIN',
        example: '33AABCS1234F1Z8',
        aliases: ['gstin', 'gst', 'gstnumber', 'customergstin'],
      ),
      CrmImportColumn('assignedTo', 'Assigned Staff', aliases: ['assignedstaff', 'assignedto', 'staff']),
      CrmImportColumn('district', 'District', example: 'Coimbatore', aliases: ['district']),
      CrmImportColumn(
        'pincode',
        'Pincode',
        example: '641012',
        aliases: ['pincode', 'pin', 'postalcode', 'zipcode'],
      ),
      CrmImportColumn(
        'location',
        'Location / Area / Town',
        example: 'Gandhipuram',
        aliases: ['locationareatown', 'location', 'area', 'town', 'city'],
      ),
      CrmImportColumn(
        'address',
        'Address',
        example: '45 Cross Cut Road, Gandhipuram',
        aliases: ['address', 'fulladdress', 'customeraddress'],
      ),
      CrmImportColumn(
        'requirement',
        'Requirement',
        example: 'Regular supply of cement and TMT steel for ongoing projects',
        aliases: ['requirement', 'requirements'],
      ),
      CrmImportColumn(
        'remarks',
        'Remarks',
        example: 'Prefers delivery before 10 AM',
        aliases: ['remarks', 'notes', 'comments'],
      ),
    ],
    notes: [
      'NOTES — READ BEFORE UPLOADING (everything from this line down is ignored during import)',
      '1. Row 2 is a SAMPLE entry only. Please DELETE the sample row and enter your own customers starting from row 2 before uploading.',
      '2. Columns marked with * are MANDATORY: Customer Name, Mobile Number, Customer Type, Source. All other columns are optional.',
      '3. Mobile Number: 10 digits starting with 6, 7, 8 or 9 — no +91, spaces or dashes. Each mobile number must be unique.',
      '4. Customer Type: ${_customerTypes.join(', ')}.',
      '5. Source: ${_sourceLabels.join(', ')}.',
      '6. Dates (Date of Birth, Customer Date): use DD-MM-YYYY format, e.g. 14-11-2026. A blank Customer Date is set to today.',
      '7. Assigned Staff: staff full name or email exactly as shown in User Management. Leave blank to keep the customer unassigned.',
      '8. Country (India) and State (Tamil Nadu) are filled automatically. District must be a Tamil Nadu district — see the "Instructions" sheet.',
      '9. Pincode: 6 digits. GSTIN: 15 characters (e.g. 33AABCS1234F1Z8). Do not rename, reorder or delete the header row (row 1).',
      '10. Credit limits are not imported — set them from the customer page so they go through admin approval.',
      '11. Duplicate mobile numbers: choose "Skip Existing" or "Update Existing" on the import screen. Maximum 2000 customers per file.',
    ],
    validate: validate,
    submit: repo.importCustomers,
  );
}

// ─── Template (the web's two-sheet workbook) ──────────────────────────────────

const _importSheet = 'Customer Import';

const _formats = <String, String>{
  'name': 'Text',
  'mobile': '10 digits, starts with 6-9, no +91 or spaces. Must be unique.',
  'email': 'Valid email address',
  'dob': 'DD-MM-YYYY',
  'customerType': 'Retail Buyer, Contractor, Builder, Company, Regular Buyer, Wholesale Buyer',
  'source': 'Indiamart, Facebook, Website, Direct, Referral, Agent',
  'customerDate': 'DD-MM-YYYY. Blank = today',
  'company': 'Text',
  'gst': '15 characters, e.g. 33AABCS1234F1Z8',
  'assignedTo': 'Staff full name or email exactly as in User Management. Blank = unassigned',
  'district': 'A Tamil Nadu district (see list below)',
  'pincode': '6 digits',
  'location': 'Text',
  'address': 'Text',
  'requirement': 'Text',
  'remarks': 'Text',
};

const _widths = <String, int>{
  'name': 22,
  'mobile': 16,
  'email': 28,
  'dob': 18,
  'customerType': 16,
  'source': 12,
  'customerDate': 18,
  'company': 24,
  'gst': 18,
  'assignedTo': 20,
  'district': 16,
  'pincode': 10,
  'location': 20,
  'address': 32,
  'requirement': 36,
  'remarks': 28,
};

/// RPC_Customers_Import_Template.xlsx: the "Customer Import" sheet (header,
/// sample row, notes) and the "Instructions" sheet (field formats, how to
/// import, the Tamil Nadu districts).
Uint8List buildCustomerImportTemplate(CrmImportSpec spec) {
  final book = xl.Excel.createExcel();
  final first = book.getDefaultSheet() ?? 'Sheet1';
  if (first != _importSheet) book.rename(first, _importSheet);
  final sheet = book[_importSheet];
  void put(xl.Sheet s, int row, int col, String text) =>
      s.updateCell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row), xl.TextCellValue(text));
  for (var i = 0; i < spec.columns.length; i++) {
    final col = spec.columns[i];
    put(sheet, 0, i, col.header);
    put(sheet, 1, i, col.example);
    sheet.setColumnWidth(i, (_widths[col.key] ?? 16).toDouble());
  }
  for (var i = 0; i < spec.notes.length; i++) {
    put(sheet, 3 + i, 0, spec.notes[i]);
  }

  final help = book['Instructions'];
  final rows = <List<String>>[
    ['CUSTOMER IMPORT — FIELD INSTRUCTIONS'],
    [],
    ['Column', 'Mandatory', 'Format / Allowed Values', 'Example'],
    for (final c in spec.columns) [c.header, c.required ? 'YES' : 'No', _formats[c.key] ?? 'Text', c.example],
    ['Country', 'Auto', 'Always India (set automatically, no column needed)', 'India'],
    ['State', 'Auto', 'Always Tamil Nadu (set automatically, no column needed)', 'Tamil Nadu'],
    [],
    ['HOW TO IMPORT'],
    ['1. Fill your customers in the "$_importSheet" sheet from row 2, after deleting the sample row.'],
    ['2. Save the file as .xlsx (or .csv).'],
    ['3. Customer Management → Import → upload the file, review the preview, then click Import.'],
    ['4. Rows with errors are shown in red with the reason and are not imported — fix them and re-upload.'],
    [],
    ['ALLOWED TAMIL NADU DISTRICTS'],
    for (final d in tamilNaduDistricts) [d],
  ];
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      put(help, r, c, rows[r][c]);
    }
  }
  const helpWidths = [30, 11, 72, 34];
  for (var i = 0; i < helpWidths.length; i++) {
    help.setColumnWidth(i, helpWidths[i].toDouble());
  }
  return Uint8List.fromList(book.encode() ?? const []);
}

// ─── Reading the file ─────────────────────────────────────────────────────────

/// One parsed data row: [rowNumber] is the spreadsheet row (1-based).
class CustomerImportRow {
  CustomerImportRow(this.rowNumber, this.data, this.errors);
  final int rowNumber;
  final Map<String, dynamic> data;
  List<String> errors;
  bool get valid => errors.isEmpty;
}

/// Result of reading a file: the rows, or the web's error text.
class CustomerImportParse {
  const CustomerImportParse({this.rows = const [], this.error});
  final List<CustomerImportRow> rows;
  final String? error;
}

String? _fieldFor(CrmImportSpec spec, Object? header) {
  final h = '${header ?? ''}'
      .replaceAll(RegExp(r'\(.*?\)'), '')
      .replaceAll('*', '')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (h.isEmpty) return null;
  for (final c in spec.columns) {
    if (c.aliases.contains(h)) return c.key;
  }
  return null;
}

bool _blank(Object? v) => '${v ?? ''}'.trim().isEmpty;

/// Turns a sheet (cells are text or [DateTime]) into validated rows exactly
/// like the web: header = first non-empty row, stop at "NOTES", skip blank
/// rows, date cells only kept for the two date columns, duplicate mobiles
/// inside the file flagged, at most 2000 rows.
CustomerImportParse parseCustomerImportTable(CrmImportSpec spec, List<List<Object?>> table) {
  final headerAt = table.indexWhere((r) => r.any((c) => !_blank(c)));
  if (headerAt == -1) return const CustomerImportParse(error: 'The file appears to be empty.');
  final keys = [for (final h in table[headerAt]) _fieldFor(spec, h)];
  final missing = spec.columns.where((c) => c.required && !keys.contains(c.key)).toList();
  if (missing.isNotEmpty) {
    return CustomerImportParse(
      error:
          'Required column(s) missing: ${missing.map((c) => '"${c.label}"').join(', ')}. '
          'Please use the Excel template and keep the header row unchanged.',
    );
  }
  final rows = <CustomerImportRow>[];
  for (var e = headerAt + 1; e < table.length; e++) {
    final t = table[e];
    if ('${t.isEmpty ? '' : t[0] ?? ''}'.trim().toUpperCase().startsWith('NOTES')) break;
    if (t.every(_blank)) continue;
    final data = <String, dynamic>{};
    for (var i = 0; i < keys.length; i++) {
      final key = keys[i];
      if (key == null) continue;
      final cell = i < t.length ? t[i] : null;
      if (cell is DateTime) {
        data[key] = key == 'dob' || key == 'customerDate'
            ? '${cell.year}-${'${cell.month}'.padLeft(2, '0')}-${'${cell.day}'.padLeft(2, '0')}'
            : '';
      } else {
        data[key] = '${cell ?? ''}'.trim();
      }
    }
    final errors = spec.validate(data);
    rows.add(CustomerImportRow(e + 1, data, errors));
  }
  final seen = <String, int>{};
  for (final r in rows) {
    final mobile = '${r.data['mobile'] ?? ''}';
    if (mobile.isEmpty || !r.valid) continue;
    if (seen.containsKey(mobile)) {
      r.errors = ['Duplicate mobile in file (same as row ${seen[mobile]})'];
    } else {
      seen[mobile] = r.rowNumber;
    }
  }
  if (rows.isEmpty) {
    return const CustomerImportParse(
      error: 'No customer rows found. Enter your customers from row 2 of the "$_importSheet" sheet.',
    );
  }
  if (rows.length > 2000) {
    return CustomerImportParse(error: 'The file has ${rows.length} rows. Maximum 2000 customers per import.');
  }
  return CustomerImportParse(rows: rows);
}

Object? _xlsxCell(xl.CellValue? v) => switch (v) {
  null => null,
  xl.TextCellValue t => t.value.toString(),
  xl.IntCellValue i => '${i.value}',
  xl.DoubleCellValue d => d.value == d.value.roundToDouble() ? '${d.value.toInt()}' : '${d.value}',
  xl.DateCellValue d => DateTime(d.year, d.month, d.day),
  xl.DateTimeCellValue d => DateTime(d.year, d.month, d.day),
  xl.BoolCellValue b => '${b.value}',
  _ => v.toString(),
};

/// RFC 4180 CSV rows (quoted fields, escaped quotes, CRLF / LF).
List<List<Object?>> _csvRows(String text) {
  final rows = <List<Object?>>[];
  var row = <Object?>[];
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
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < src.length && src[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <Object?>[];
    } else {
      field.write(ch);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

Future<(String, CustomerImportParse)?> _pickAndParse(CrmImportSpec spec) async {
  final files = await pickDocuments(extensions: const ['xlsx', 'csv']);
  if (files.isEmpty) return null;
  final file = files.first;
  try {
    final bytes = await file.file.readAsBytes();
    List<List<Object?>> table;
    if (file.extension == 'csv') {
      table = _csvRows(utf8.decode(bytes, allowMalformed: true));
    } else {
      final book = xl.Excel.decodeBytes(bytes);
      if (book.tables.isEmpty) {
        return (file.name, const CustomerImportParse(error: 'The file does not contain any sheet.'));
      }
      final sheet = book.tables[_importSheet] ?? book.tables.values.first;
      table = [
        for (final r in sheet.rows) [for (final c in r) _xlsxCell(c?.value)],
      ];
    }
    return (file.name, parseCustomerImportTable(spec, table));
  } catch (e) {
    final m = '$e';
    return (file.name, CustomerImportParse(error: 'Failed to read file: ${m.isEmpty ? 'Invalid format' : m}'));
  }
}

// ─── Sheet ────────────────────────────────────────────────────────────────────

/// "DD-MM-YYYY" of a "YYYY-MM-DD" value (the preview's Customer Date).
String _dmy(String v) {
  final p = v.split('-');
  return p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : v;
}

const _importSourceLabels = {
  'indiamart': 'Indiamart',
  'facebook': 'Facebook',
  'website': 'Website',
  'direct': 'Direct',
  'referel': 'Referral',
  'agent': 'Agent',
};

/// Opens Import Customers (the web modal) as a bottom sheet.
Future<void> showCustomerImport(BuildContext context, CrmImportSpec spec) => showPanelSheet<void>(
  context,
  title: spec.title,
  builder: (_) => _CustomerImportSheet(spec: spec),
);

class _CustomerImportSheet extends StatefulWidget {
  const _CustomerImportSheet({required this.spec});
  final CrmImportSpec spec;

  @override
  State<_CustomerImportSheet> createState() => _CustomerImportSheetState();
}

class _CustomerImportSheetState extends State<_CustomerImportSheet> {
  static const _pageSize = 20;
  String? _fileName;
  String? _error;
  List<CustomerImportRow> _rows = const [];
  String _duplicate = 'skip';
  bool _busy = false;
  Json? _result;
  int _page = 0;
  int _errorPage = 0;

  CrmImportSpec get _spec => widget.spec;

  void _clear() => setState(() {
    _fileName = null;
    _rows = const [];
    _error = null;
    _result = null;
    _page = 0;
    _errorPage = 0;
  });

  Future<void> _template() async {
    try {
      final saved = await saveXlsxBytes(_spec.templateFile, buildCustomerImportTemplate(_spec));
      if (saved && mounted) showSnack(context, 'Downloaded Excel customer template.');
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to generate the Excel template.');
    }
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _result = null;
    });
    final picked = await _pickAndParse(_spec);
    if (picked == null || !mounted) return;
    setState(() {
      _fileName = picked.$1;
      _rows = picked.$2.rows;
      _error = picked.$2.error;
      _page = 0;
    });
  }

  Future<void> _import() async {
    final valid = _rows.where((r) => r.valid).toList();
    if (valid.isEmpty) {
      showSnack(context, 'No valid customer records to import. Please fix the highlighted rows.');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await _spec.submit([
        for (final r in valid) {...r.data, 'rowNumber': r.rowNumber},
      ], _duplicate);
      if (!mounted) return;
      final data = asJson(res['data']);
      final imported = numOr(data, const ['importedCount']).toInt();
      final updated = numOr(data, const ['updatedCount']).toInt();
      setState(() {
        _result = {
          'importedCount': imported,
          'updatedCount': updated,
          'skippedCount': numOr(data, const ['skippedCount']).toInt(),
          'errors': asJsonList(data['errors']),
          'notSentCount': _rows.length - valid.length,
        };
        _errorPage = 0;
      });
      final message = str(res, const ['message']);
      showSnack(
        context,
        message.isNotEmpty
            ? message
            : (imported + updated > 0 ? 'Customers imported successfully.' : 'No customers were imported.'),
      );
    } catch (e) {
      if (!mounted) return;
      final data = e is ApiException ? e.data : null;
      final m = data is Map ? '${data['message'] ?? ''}' : (e is ApiException ? e.message : '');
      showSnack(context, m.isNotEmpty ? m : 'Failed to import customers.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Upload the Excel template (.xlsx) or a CSV file to bulk create or update customers.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _template,
          icon: Icon(Icons.download_rounded, size: 18, color: c.success),
          label: const Text('Download Excel Template'),
        ),
        const SizedBox(height: 12),
        if (_result != null)
          _resultView(c, _result!)
        else if (_rows.isEmpty)
          _emptyView(c)
        else
          _previewView(c),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.danger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.danger.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unable to read file',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.danger),
                ),
                const SizedBox(height: 2),
                Text(_error!, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _footer(c),
      ],
    );
  }

  Widget _footer(PanelColors c) {
    if (_result != null) {
      return Row(
        children: [
          Expanded(child: OutlinedButton(onPressed: _clear, child: const Text('Import Another File'))),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.action),
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ),
        ],
      );
    }
    final valid = _rows.where((r) => r.valid).length;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.action),
            onPressed: _busy || valid == 0 ? null : _import,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text('Import $valid ${valid == 1 ? 'Customer' : 'Customers'}'),
          ),
        ),
      ],
    );
  }

  Widget _emptyView(PanelColors c) {
    final required = _spec.columns.where((x) => x.required).map((x) => x.label).join(', ');
    final steps = [
      'Download the Excel template. Row 2 is a sample — delete it and enter your customers from row 2.',
      'Mandatory columns (marked *): $required. All other columns are optional.',
      'Dates in DD-MM-YYYY. Country (India) and State (Tamil Nadu) are filled automatically.',
      "Allowed values and the Tamil Nadu district list are in the template's Instructions sheet.",
      'Upload the file, check the preview — rows with errors are shown in red and are not imported.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.info.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.info.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How to import', style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
              const SizedBox(height: 4),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    '${i + 1}. ${steps[i]}',
                    style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.4),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _pick,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
              color: c.bgSubtle,
            ),
            child: Column(
              children: [
                Icon(Icons.upload_file_rounded, size: 40, color: c.action),
                const SizedBox(height: 8),
                Text(
                  _fileName ?? 'Tap to choose the customer file to upload',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 4),
                Text('Supports Excel (.xlsx) and CSV.', style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _previewView(PanelColors c) {
    final valid = _rows.where((r) => r.valid).length;
    final invalid = _rows.length - valid;
    final pages = (_rows.length / _pageSize).ceil();
    final shown = _rows.skip(_page * _pageSize).take(_pageSize).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bgSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_rows.length} row${_rows.length == 1 ? '' : 's'} found',
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  Pill('$valid Ready to Import', color: c.success, dense: true),
                  if (invalid > 0) Pill('$invalid With Errors (will be skipped)', color: c.danger, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Existing mobile:',
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'skip', label: Text('Skip Existing')),
                        ButtonSegment(value: 'update', label: Text('Update Existing')),
                      ],
                      selected: {_duplicate},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => setState(() => _duplicate = s.first),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Clear File',
                    onPressed: _clear,
                    icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final r in shown) _rowCard(c, r),
        if (pages > 1) _pager(c, _page, pages, (p) => setState(() => _page = p)),
      ],
    );
  }

  Widget _pager(PanelColors c, int page, int pages, ValueChanged<int> go) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      IconButton(onPressed: page == 0 ? null : () => go(page - 1), icon: const Icon(Icons.chevron_left_rounded)),
      Text('${page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
      IconButton(
        onPressed: page >= pages - 1 ? null : () => go(page + 1),
        icon: const Icon(Icons.chevron_right_rounded),
      ),
    ],
  );

  Widget _rowCard(PanelColors c, CustomerImportRow r) {
    String v(String k) => '${r.data[k] ?? ''}';
    String dash(String k) => v(k).isEmpty ? '—' : v(k);
    final source = v('source');
    final date = v('customerDate');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: r.valid ? c.border : c.danger.withValues(alpha: 0.45)),
        color: r.valid ? null : c.danger.withValues(alpha: 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Row ${r.rowNumber}',
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: r.valid ? c.textMuted : c.danger),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Pill(
                  r.valid ? 'Valid' : '${r.errors.first}${r.errors.length > 1 ? ' (+${r.errors.length - 1})' : ''}',
                  color: r.valid ? c.success : c.danger,
                  dense: true,
                ),
              ),
            ],
          ),
          if (r.errors.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(r.errors.join(' • '), style: AppFonts.panel(size: 11.5, color: c.danger)),
            ),
          const SizedBox(height: 6),
          Text(dash('name'), style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
          Text(
            [dash('mobile'), dash('email')].join('  ·  '),
            style: AppFonts.panel(size: 12, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (v('customerType').isNotEmpty) Pill(v('customerType'), color: c.info, dense: true),
              Pill(source.isEmpty ? '—' : (_importSourceLabels[source] ?? source), color: c.textMuted, dense: true),
              Pill('Customer Date: ${date.isNotEmpty ? _dmy(date) : 'Today'}', color: c.textMuted, dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Company: ${dash('company')}  ·  GSTIN: ${dash('gst')}',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
          Text(
            'Assigned Staff: ${dash('assignedTo')}  ·  District: ${dash('district')}  ·  Pincode: ${dash('pincode')}',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _resultView(PanelColors c, Json r) {
    final imported = numOr(r, const ['importedCount']).toInt();
    final updated = numOr(r, const ['updatedCount']).toInt();
    final skipped = numOr(r, const ['skippedCount']).toInt();
    final notSent = numOr(r, const ['notSentCount']).toInt();
    final errors = asJsonList(r['errors']);
    final done = imported + updated;
    final pages = (errors.length / 10).ceil();
    final shown = errors.skip(_errorPage * 10).take(10).toList();
    final ok = errors.isEmpty && done > 0;
    final color = ok ? c.success : (done > 0 ? c.warning : c.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : (done > 0 ? Icons.warning_rounded : Icons.cancel_rounded),
          size: 46,
          color: color,
        ),
        const SizedBox(height: 6),
        Text(
          done > 0 ? 'Import completed' : 'No customers were imported',
          textAlign: TextAlign.center,
          style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 2),
        Text(
          'The customer table has been refreshed with the imported records.',
          textAlign: TextAlign.center,
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Pill('$imported Added', color: c.success),
            Pill('$updated Updated', color: c.info),
            Pill('$skipped Skipped (already exist)', color: c.textMuted),
            if (errors.isNotEmpty) Pill('${errors.length} Failed', color: c.danger),
            if (notSent > 0) Pill('$notSent Not sent (had errors)', color: c.warning),
          ],
        ),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final e in shown)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Row ${str(e, const ['row'], '—')}  ·  ${str(e, const ['name'], '—')}',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  Text(str(e, const ['reason']), style: AppFonts.panel(size: 12, color: c.danger)),
                ],
              ),
            ),
          if (pages > 1) _pager(c, _errorPage, pages, (p) => setState(() => _errorPage = p)),
        ],
      ],
    );
  }
}
