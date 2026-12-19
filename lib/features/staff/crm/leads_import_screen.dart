import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';
import 'lead_actions.dart';

// Import Leads — the web's ImportLeadsModal (nZe): same template (2 sheets),
// header aliases, row validation, Skip / Update Existing choice and
// POST /leads/bulk-import payload.

const _dataSheet = 'Lead Import';
const _instructionsSheet = 'Instructions';
const _notesMarker = 'NOTES';
const _standardSources = ['Indiamart', 'Facebook', 'Website', 'Direct', 'Referral'];
const _leadTypes = ['New', 'Existing', 'Old'];
const _priorities = ['Low', 'Medium', 'High', 'Urgent'];
const _maxRows = 2000;

class _Col {
  const _Col(this.key, this.label, this.format, this.example, {this.required = false});
  final String key;
  final String label;
  final String format;
  final String example;
  final bool required;
  String get header => required ? '$label *' : label;
}

const _columns = <_Col>[
  _Col('customerName', 'Customer Name', 'Text', 'Karthik Raja', required: true),
  _Col(
    'mobile',
    'Mobile Number',
    '10 digits, starts with 6-9, no +91 or spaces. Must be unique.',
    '9876543210',
    required: true,
  ),
  _Col('email', 'Email', 'Valid email address', 'karthik.raja@gmail.com'),
  _Col('dob', 'Date of Birth (DD-MM-YYYY)', 'DD-MM-YYYY', '15-06-1988'),
  _Col('leadProfession', 'Lead Profession', 'Text', 'Builder & Contractor'),
  _Col('leadDate', 'Lead Date (DD-MM-YYYY)', 'DD-MM-YYYY. Blank = today', '14-11-2026'),
  _Col(
    'source',
    'Lead Source',
    'Indiamart, Facebook, Website, Direct, Referral — or a registered Agent name / Agent ID. Blank = Website',
    'Website',
  ),
  _Col('leadType', 'Lead Type', 'New, Existing, Old. Blank = New', 'New'),
  _Col('priority', 'Priority', 'Low, Medium, High, Urgent. Blank = Medium', 'High'),
  _Col(
    'assignedTo',
    'Assigned Staff',
    'Staff full name or email exactly as in User Management. Blank = unassigned',
    '',
  ),
  _Col('district', 'District', 'A Tamil Nadu district (see list below)', 'Coimbatore'),
  _Col('pincode', 'Pincode', '6 digits', '641035'),
  _Col('address', 'Address', 'Text', '12, Gandhi Street, Saravanampatti'),
  _Col('locationUrl', 'Location URL', 'Google Maps link', ''),
  _Col(
    'requirement',
    'Requirement',
    'Text',
    'Need 500 bags of cement and 20 tons TMT steel for villa project',
  ),
  _Col('remarks', 'Remarks', 'Text', 'Construction starting next week'),
];

final _requiredLabels = [
  for (final c in _columns)
    if (c.required) c.label,
];

final _templateNotes = [
  '$_notesMarker — READ BEFORE UPLOADING (everything from this line down is ignored during import)',
  '1. Row 2 is a SAMPLE entry only. Please DELETE the sample row and enter your own leads starting from row 2 before uploading.',
  '2. Columns marked with * are MANDATORY: ${_requiredLabels.join(', ')}. All other columns are optional.',
  '3. Mobile Number: 10 digits starting with 6, 7, 8 or 9 — no +91, spaces or dashes. Each mobile number must be unique.',
  '4. Dates (Date of Birth, Lead Date): use DD-MM-YYYY format, e.g. 14-11-2026. A blank Lead Date is set to today.',
  '5. Lead Source: ${_standardSources.join(', ')} — or the exact name / Agent ID of a registered agent. Blank = Website.',
  '6. Lead Type: ${_leadTypes.join(', ')} (blank = New). Priority: ${_priorities.join(', ')} (blank = Medium).',
  '7. Assigned Staff: staff full name or email exactly as shown in User Management. Leave blank to keep the lead unassigned.',
  '8. Country (India) and State (Tamil Nadu) are filled automatically. District must be a Tamil Nadu district — see the "Instructions" sheet.',
  '9. Pincode: 6 digits. Do not rename, reorder or delete the header row (row 1).',
  '10. Duplicate mobile numbers: choose "Skip Existing" or "Update Existing" on the import screen. Maximum 2000 leads per file.',
];

/// The web's buildTemplateWorkbook(): "Lead Import" (header, sample row,
/// notes) + "Instructions".
Uint8List buildLeadImportTemplate() {
  final book = xl.Excel.createExcel();
  final def = book.getDefaultSheet() ?? 'Sheet1';
  if (def != _dataSheet) book.rename(def, _dataSheet);
  final data = book[_dataSheet];
  xl.TextCellValue t(String s) => xl.TextCellValue(s);
  data.appendRow([for (final c in _columns) t(c.header)]);
  data.appendRow([for (final c in _columns) t(c.example)]);
  data.appendRow([t('')]);
  for (final n in _templateNotes) {
    data.appendRow([t(n)]);
  }
  final instr = book[_instructionsSheet];
  for (final row in <List<String>>[
    ['LEAD IMPORT — FIELD INSTRUCTIONS'],
    [''],
    ['Column', 'Mandatory', 'Format / Allowed Values', 'Example'],
    for (final c in _columns) [c.header, c.required ? 'YES' : 'No', c.format, c.example],
    ['Country', 'Auto', 'Always India (set automatically, no column needed)', 'India'],
    ['State', 'Auto', 'Always Tamil Nadu (set automatically, no column needed)', 'TamilNadu'],
    [''],
    ['HOW TO IMPORT'],
    ['1. Fill your leads in the "Lead Import" sheet from row 2, after deleting the sample row.'],
    ['2. Save the file as .xlsx (or .csv).'],
    ['3. Leads → Import → upload the file, review the preview, then click Import.'],
    ['4. Rows with errors are shown in red with the reason and are not imported — fix them and re-upload.'],
    [''],
    ['ALLOWED TAMIL NADU DISTRICTS'],
    for (final d in tamilNaduDistricts) [d],
  ]) {
    instr.appendRow(row.map(t).toList());
  }
  return Uint8List.fromList(book.encode() ?? const []);
}

const _headerAliases = <String, List<String>>{
  'customerName': ['customername', 'name', 'clientname', 'leadname', 'customer', 'contactname'],
  'mobile': ['mobilenumber', 'mobile', 'phone', 'phonenumber', 'contactnumber', 'mobileno'],
  'email': ['email', 'emailid', 'emailaddress', 'mail'],
  'dob': ['dateofbirth', 'dob', 'birthdate'],
  'leadProfession': ['leadprofession', 'profession', 'occupation'],
  'leadDate': ['leaddate', 'leadcreateddate', 'createddate', 'date'],
  'source': ['leadsource', 'source'],
  'leadType': ['leadtype', 'type'],
  'priority': ['priority', 'leadpriority'],
  'assignedTo': ['assignedstaff', 'assignedto', 'staff'],
  'district': ['district'],
  'pincode': ['pincode', 'pin', 'postalcode', 'zipcode'],
  'address': ['address'],
  'locationUrl': ['locationurl', 'googlemapsurl', 'mapurl'],
  'location': ['location', 'city', 'town', 'area'],
  'requirement': ['requirement', 'requirements'],
  'remarks': ['remarks', 'notes', 'comments'],
};

/// mapHeaderToField: "Date of Birth (DD-MM-YYYY) *" → "dob".
String? mapLeadImportHeader(String raw) {
  final h = normalizeHeader(raw.replaceAll(RegExp(r'\(.*?\)'), '').replaceAll('*', ''));
  if (h.isEmpty) return null;
  for (final e in _headerAliases.entries) {
    if (e.value.contains(h)) return e.key;
  }
  return null;
}

String _pad2(int n) => n.toString().padLeft(2, '0');

/// parseDateCell: "YYYY-MM-DD", "" for blank, null when invalid.
String? _parseDateCell(String v) {
  final raw = v.trim();
  if (raw.isEmpty) return '';
  String? build(int y, int m, int d) {
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return '$y-${_pad2(m)}-${_pad2(d)}';
  }

  var m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(raw);
  if (m != null) return build(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(raw);
  if (m != null) return build(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return null;
}

String _displayDate(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : iso;
}

/// The web's validateRow: normalises [row] in place (mobile, dates, district,
/// type, priority, source → agentName, staff name) and returns its errors.
/// [staffLookup] / [agentLookup] map lower-cased names / emails / agent IDs to
/// the stored name; an empty lookup skips that check like the web.
List<String> validateLeadImportRow(
  Map<String, String> row, {
  Map<String, String> staffLookup = const {},
  Map<String, String> agentLookup = const {},
}) {
  final errors = <String>[];
  if ((row['customerName'] ?? '').isEmpty) errors.add('Customer Name is required');
  final digits = (row['mobile'] ?? '').replaceAll(RegExp(r'\D'), '');
  final clean = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  if (clean.isEmpty) {
    errors.add('Mobile Number is required');
  } else if (!RegExp(r'^[6-9]\d{9}$').hasMatch(clean)) {
    errors.add('Mobile must be 10 digits starting 6-9');
  } else {
    row['mobile'] = clean;
  }
  final email = row['email'] ?? '';
  if (email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
    errors.add('Invalid email format');
  }
  for (final key in const ['dob', 'leadDate']) {
    final parsed = _parseDateCell(row[key] ?? '');
    if (parsed == null) {
      errors.add('${key == 'dob' ? 'Date of Birth' : 'Lead Date'} must be DD-MM-YYYY');
    } else {
      row[key] = parsed;
    }
  }
  if ((row['pincode'] ?? '').isNotEmpty) {
    row['pincode'] = row['pincode']!.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(row['pincode']!)) errors.add('Pincode must be 6 digits');
  }
  final district = row['district'] ?? '';
  if (district.isNotEmpty) {
    final match = tamilNaduDistricts.where((d) => d.toLowerCase() == district.toLowerCase()).firstOrNull;
    if (match != null) {
      row['district'] = match;
    } else {
      errors.add('"$district" is not a Tamil Nadu district');
    }
  }
  String? pick(List<String> list, String v) => list.where((x) => x.toLowerCase() == v.toLowerCase()).firstOrNull;
  final type = row['leadType'] ?? '';
  if (type.isNotEmpty) {
    final m = pick(_leadTypes, type);
    if (m != null) {
      row['leadType'] = m;
    } else {
      errors.add('Lead Type must be ${_leadTypes.join('/')}');
    }
  }
  final priority = row['priority'] ?? '';
  if (priority.isNotEmpty) {
    final m = pick(_priorities, priority);
    if (m != null) {
      row['priority'] = m;
    } else {
      errors.add('Priority must be ${_priorities.join('/')}');
    }
  }
  final source = row['source'] ?? '';
  if (source.isNotEmpty) {
    final s = source.toLowerCase();
    final std = _standardSources.where((x) => x.toLowerCase() == s || (x == 'Referral' && s == 'referel')).firstOrNull;
    if (std != null) {
      row['source'] = std == 'Referral' ? 'referel' : std.toLowerCase();
    } else if (agentLookup.isNotEmpty) {
      final agent = agentLookup[s];
      if (agent != null) {
        row['agentName'] = agent;
      } else {
        errors.add('Unknown Lead Source / Agent "$source"');
      }
    }
  }
  final staff = row['assignedTo'] ?? '';
  if (staff.isNotEmpty && staffLookup.isNotEmpty) {
    final name = staffLookup[staff.toLowerCase()];
    if (name != null) {
      row['assignedTo'] = name;
    } else {
      errors.add('Assigned Staff "$staff" not found');
    }
  }
  final sample = _columns.first.example.toLowerCase();
  if (clean == '9876543210' && (row['customerName'] ?? '').toLowerCase() == sample) {
    errors.insert(0, 'Sample row — delete it before uploading');
  }
  return errors;
}

/// One data row of the file: [rowNumber] is the sheet row (1-based) sent as
/// `rowNumber` to the server.
class LeadImportRow {
  LeadImportRow(this.data, this.rowNumber, this.errors);
  final Map<String, String> data;
  final int rowNumber;
  List<String> errors;
  bool get isValid => errors.isEmpty;
}

/// The file read result: [rows] or an [error] (then no rows).
class LeadImportParse {
  const LeadImportParse(this.rows, [this.error]);
  final List<LeadImportRow> rows;
  final String? error;
}

/// handleFileRead: [table] is every sheet row (blank rows included; date
/// cells as [DateTime]). Finds the header row, checks the mandatory
/// columns, stops at the NOTES block, validates each row and flags mobile
/// numbers repeated in the file.
LeadImportParse parseLeadImportTable(
  List<List<Object?>> table, {
  Map<String, String> staffLookup = const {},
  Map<String, String> agentLookup = const {},
}) {
  String text(Object? v) => v == null ? '' : '$v'.trim();
  final headerIndex = table.indexWhere((r) => r.any((c) => text(c).isNotEmpty));
  if (headerIndex == -1) return const LeadImportParse([], 'The file appears to be empty.');
  final fields = [for (final h in table[headerIndex]) mapLeadImportHeader(text(h))];
  final missing = _columns.where((c) => c.required && !fields.contains(c.key));
  if (missing.isNotEmpty) {
    return LeadImportParse(
      const [],
      'Required column(s) missing: ${missing.map((c) => '"${c.label}"').join(', ')}. '
      'Please use the Excel template and keep the header row unchanged.',
    );
  }
  final rows = <LeadImportRow>[];
  for (var i = headerIndex + 1; i < table.length; i++) {
    final cells = table[i];
    // The notes block and everything below it are instructions, not data.
    if (cells.isNotEmpty && text(cells.first).toUpperCase().startsWith(_notesMarker)) break;
    if (cells.every((v) => text(v).isEmpty)) continue;
    final data = <String, String>{};
    for (var c = 0; c < fields.length; c++) {
      final key = fields[c];
      if (key == null) continue;
      final v = c < cells.length ? cells[c] : null;
      // Date cells only count in the two date columns.
      data[key] = v is DateTime
          ? (key == 'dob' || key == 'leadDate' ? '${v.year}-${_pad2(v.month)}-${_pad2(v.day)}' : '')
          : text(v);
    }
    final errors = validateLeadImportRow(data, staffLookup: staffLookup, agentLookup: agentLookup);
    rows.add(LeadImportRow(data, i + 1, errors));
  }
  // Duplicate mobiles inside the same file.
  final seen = <String, int>{};
  for (final r in rows) {
    final mobile = r.data['mobile'] ?? '';
    if (mobile.isEmpty || !r.isValid) continue;
    if (seen.containsKey(mobile)) {
      r.errors = ['Duplicate mobile in file (same as row ${seen[mobile]})'];
    } else {
      seen[mobile] = r.rowNumber;
    }
  }
  if (rows.isEmpty) {
    return const LeadImportParse([], 'No lead rows found. Enter your leads from row 2 of the "Lead Import" sheet.');
  }
  if (rows.length > _maxRows) {
    return LeadImportParse(const [], 'The file has ${rows.length} rows. Maximum $_maxRows leads per import.');
  }
  return LeadImportParse(rows);
}

/// Every row of the "Lead Import" sheet (or the first sheet) of an .xlsx, or
/// of a .csv — blank rows kept so row numbers match the file.
List<List<Object?>> _readLeadTable(String extension, List<int> bytes) {
  if (extension == 'csv') {
    return [
      for (final r in _csvRows(utf8.decode(bytes, allowMalformed: true))) [for (final c in r) c],
    ];
  }
  final book = xl.Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) return const [];
  final sheet = book.tables[_dataSheet] ?? book.tables.values.first;
  return [
    for (final row in sheet.rows)
      [
        for (final c in row)
          switch (c?.value) {
            null => null,
            xl.TextCellValue t => t.value.toString(),
            xl.IntCellValue n => '${n.value}',
            xl.DoubleCellValue d => d.value == d.value.roundToDouble() ? '${d.value.toInt()}' : '${d.value}',
            xl.DateCellValue d => DateTime(d.year, d.month, d.day),
            xl.DateTimeCellValue d => DateTime(d.year, d.month, d.day),
            xl.BoolCellValue b => '${b.value}',
            final v => v.toString(),
          },
      ],
  ];
}

/// RFC 4180 CSV rows (quoted fields, escaped quotes, CRLF / LF).
List<List<String>> _csvRows(String text) {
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
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < src.length && src[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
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

class LeadsImportScreen extends StatefulWidget {
  const LeadsImportScreen({super.key});

  @override
  State<LeadsImportScreen> createState() => _LeadsImportScreenState();
}

class _LeadsImportScreenState extends State<LeadsImportScreen> {
  Map<String, String> _staffLookup = const {};
  Map<String, String> _agentLookup = const {};
  List<LeadImportRow> _rows = const [];
  String _duplicateAction = 'skip';
  String? _parseError;
  Json? _result;
  int _notSent = 0;
  bool _reading = false;
  bool _importing = false;
  bool _imported = false;
  int _page = 1;
  int _pageSize = 20;
  int _errPage = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLookups());
  }

  /// GET /users and GET /agents?limit=1000 (active agents) to validate
  /// Assigned Staff and agent sources.
  Future<void> _loadLookups() async {
    final repo = CrmCoreRepository.of(context);
    final users = await repo.users().catchError((_) => <Json>[]);
    final agents = await repo.agents().catchError((_) => <CrmAgent>[]);
    if (!mounted) return;
    setState(() {
      _staffLookup = {
        for (final u in users)
          for (final k in [u['fullName'], u['name'], u['email']])
            if (k is String && k.isNotEmpty) k.toLowerCase(): str(u, const ['fullName', 'name']),
      };
      _agentLookup = {
        for (final a in agents)
          if (a.raw['status'] == 'active')
            for (final k in [a.raw['agentName'], a.raw['agentId']])
              if (k is String && k.isNotEmpty) k.toLowerCase(): '${a.raw['agentName'] ?? ''}',
      };
    });
  }

  Future<void> _downloadTemplate() async {
    try {
      final ok = await saveXlsxBytes('RPC_Leads_Import_Template.xlsx', buildLeadImportTemplate());
      if (ok && mounted) showSnack(context, 'Downloaded Excel lead template.');
    } catch (e) {
      if (mounted) showErrorSnack(context, 'Failed to generate the Excel template.');
    }
  }

  Future<void> _pickFile() async {
    setState(() {
      _reading = true;
      _parseError = null;
      _result = null;
    });
    try {
      final files = await pickDocuments(extensions: const ['xlsx', 'csv']);
      if (!mounted) return;
      if (files.isEmpty) return;
      final file = files.first;
      final table = _readLeadTable(file.extension, await file.file.readAsBytes());
      final parsed = parseLeadImportTable(table, staffLookup: _staffLookup, agentLookup: _agentLookup);
      if (!mounted) return;
      setState(() {
        _rows = parsed.rows;
        _parseError = parsed.error;
        _page = 1;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _parseError = 'Failed to read file: $e';
          _rows = const [];
        });
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _import() async {
    final valid = _rows.where((r) => r.isValid).toList();
    if (valid.isEmpty) {
      showSnack(context, 'No valid lead records to import. Please fix the highlighted rows.');
      return;
    }
    final notSent = _rows.length - valid.length;
    setState(() => _importing = true);
    try {
      final res = await CrmCoreRepository.of(context).bulkImportLeads([
        for (final r in valid) {...r.data, 'rowNumber': r.rowNumber},
      ], duplicateAction: _duplicateAction);
      if (!mounted) return;
      final stats = asJson(res['data']);
      _imported = true;
      setState(() {
        _result = stats;
        _notSent = notSent;
        _errPage = 1;
      });
      final added = numOr(stats, const ['importedCount']) + numOr(stats, const ['updatedCount']);
      showSnack(
        context,
        str(res, const ['message'], added > 0 ? 'Leads imported successfully.' : 'No leads were imported.'),
      );
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _reset() => setState(() {
    _rows = const [];
    _parseError = null;
    _result = null;
  });

  @override
  Widget build(BuildContext context) {
    // The Import button's permission (hasLeadImport): create on leads, the
    // list page or the create / edit page.
    if (!LeadPerms.of(context).canImport) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Import Leads')), flexibleSpace: const AppBarSkyline()),
        body: const MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Access restricted',
          message: 'Your role does not allow this action. Contact your administrator if you need access.',
        ),
      );
    }
    final valid = _rows.where((r) => r.isValid).length;
    final invalid = _rows.length - valid;
    return PopScope(
      canPop: !_importing,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Import Leads')),
flexibleSpace: const AppBarSkyline(),
          leading: BackButton(onPressed: _importing ? null : () => context.pop(_imported)),
        ),
        bottomNavigationBar: _result != null
            ? SubmitBar(
                label: 'Done',
                onPressed: () => context.pop(true),
                secondary: OutlinedButton(onPressed: _reset, child: const Text('Import Another File')),
              )
            : _rows.isEmpty
            ? null
            : SubmitBar(
                label: 'Import $valid ${valid == 1 ? 'Lead' : 'Leads'}',
                icon: Icons.upload_rounded,
                loading: _importing,
                onPressed: valid == 0 || _importing ? null : _import,
                secondary: OutlinedButton(
                  onPressed: _importing ? null : () => context.pop(_imported),
                  child: const Text('Cancel'),
                ),
              ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            Text(
              'Upload the Excel template (.xlsx) or a CSV file to bulk create or update leads.',
              style: AppFonts.panel(size: 13, color: context.panel.textMuted),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: 'Excel template with one sample row, notes and a field instructions sheet',
                child: OutlinedButton.icon(
                  onPressed: _downloadTemplate,
                  icon: const Icon(Icons.table_view_outlined, size: 18),
                  label: const Text('Download Excel Template'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_result != null)
              ..._resultView(_result!)
            else if (_rows.isEmpty) ...[
              _howTo(),
              const SizedBox(height: 12),
              _dropZone(),
            ] else
              ..._preview(valid, invalid),
            if (_parseError != null) ...[
              const SizedBox(height: 12),
              CrmErrorBanner('Unable to read file: $_parseError'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _howTo() {
    final c = context.panel;
    final steps = [
      'Download the Excel template. Row 2 is a sample — delete it and enter your leads from row 2.',
      'Mandatory columns (marked *): ${_requiredLabels.join(', ')}. All other columns are optional.',
      'Dates in DD-MM-YYYY. Country (India) and State (Tamil Nadu) are filled automatically.',
      "Allowed values and the Tamil Nadu district list are in the template's Instructions sheet.",
      'Upload the file, check the preview — rows with errors are shown in red and are not imported.',
    ];
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: c.info),
              const SizedBox(width: 6),
              Text(
                'How to import',
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${i + 1}. ${steps[i]}', style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
            ),
        ],
      ),
    );
  }

  Widget _dropZone() {
    final c = context.panel;
    return InkWell(
      onTap: _reading ? null : _pickFile,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        decoration: BoxDecoration(
          color: c.actionSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.action.withValues(alpha: 0.4)),
        ),
        child: Column(
          children: [
            if (_reading)
              const CircularProgressIndicator()
            else
              Icon(Icons.upload_file_rounded, size: 40, color: c.action),
            const SizedBox(height: 10),
            Text(
              'Tap to choose the lead file',
              style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 4),
            Text('Supports Excel (.xlsx) and CSV.', style: AppFonts.panel(size: 12, color: c.textMuted)),
          ],
        ),
      ),
    );
  }

  List<Widget> _preview(int valid, int invalid) {
    final c = context.panel;
    return [
      PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_rows.length} row${_rows.length == 1 ? '' : 's'} found',
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                ),
                TextButton.icon(
                  onPressed: _importing ? null : _reset,
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                  label: Text('Clear File', style: TextStyle(color: c.danger)),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                MiniTag('$valid Ready to Import', color: c.success, icon: Icons.check_circle_outline),
                if (invalid > 0)
                  MiniTag('$invalid With Errors (will be skipped)', color: c.danger, icon: Icons.error_outline),
              ],
            ),
            const SizedBox(height: 10),
            Text('Existing mobile:', style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'skip', label: Text('Skip Existing')),
                ButtonSegment(value: 'update', label: Text('Update Existing')),
              ],
              selected: {_duplicateAction},
              onSelectionChanged: (s) => setState(() => _duplicateAction = s.first),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      for (final r in PagerBar.slice(_rows, _page, _pageSize))
        Padding(padding: const EdgeInsets.only(bottom: 8), child: _rowCard(r)),
      PagerBar(
        total: _rows.length,
        page: _page,
        pageSize: _pageSize,
        sizes: const [10, 20, 50, 100],
        noun: 'rows',
        onPage: (p) => setState(() => _page = p),
        onPageSize: (s) => setState(() {
          _pageSize = s;
          _page = 1;
        }),
      ),
    ];
  }

  Widget _rowCard(LeadImportRow r) {
    final c = context.panel;
    final d = r.data;
    String v(String key, [String empty = '—']) => (d[key] ?? '').isEmpty ? empty : d[key]!;
    final date = d['leadDate'] ?? '';
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: r.isValid ? Colors.transparent : c.danger.withValues(alpha: 0.5)),
      ),
      child: PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MiniTag('Row ${r.rowNumber}', color: r.isValid ? c.textMuted : c.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    v('customerName'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                if (r.isValid) Pill('Valid', color: c.success, dense: true),
              ],
            ),
            if (!r.isValid) ...[
              const SizedBox(height: 4),
              for (final e in r.errors)
                Text('• $e', style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.danger)),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                MiniTag(v('mobile'), color: c.textSecondary),
                if ((d['agentName'] ?? '').isNotEmpty)
                  MiniTag('Agent: ${d['agentName']}', color: const Color(0xFF7C3AED))
                else
                  MiniTag(v('source', 'website'), color: c.info),
                MiniTag(v('leadType', 'New'), color: c.textMuted),
                MiniTag(v('priority', 'Medium'), color: c.warning),
                MiniTag(date.isEmpty ? 'Today' : _displayDate(date), color: c.textMuted),
              ],
            ),
            const SizedBox(height: 4),
            InfoRow('Email', v('email')),
            InfoRow('Assigned Staff', v('assignedTo')),
            InfoRow('District', v('district')),
            InfoRow('Pincode', v('pincode')),
            InfoRow('Requirement', v('requirement')),
          ],
        ),
      ),
    );
  }

  List<Widget> _resultView(Json r) {
    final c = context.panel;
    final imported = numOr(r, const ['importedCount']).toInt();
    final updated = numOr(r, const ['updatedCount']).toInt();
    final skipped = numOr(r, const ['skippedCount']).toInt();
    final errors = asJsonList(r['errors']);
    final success = imported + updated;
    final color = errors.isEmpty && success > 0 ? c.success : (success > 0 ? c.warning : c.danger);
    return [
      PanelCard(
        child: Column(
          children: [
            Icon(success > 0 ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 44, color: color),
            const SizedBox(height: 8),
            Text(
              success > 0 ? 'Import completed' : 'No leads were imported',
              style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              'The leads table has been refreshed with the imported records.',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                MiniTag('$imported Added', color: c.success),
                MiniTag('$updated Updated', color: c.info),
                MiniTag('$skipped Skipped (already exist)', color: c.textMuted),
                if (errors.isNotEmpty) MiniTag('${errors.length} Failed', color: c.danger),
                if (_notSent > 0) MiniTag('$_notSent Not sent (had errors)', color: c.warning),
              ],
            ),
          ],
        ),
      ),
      if (errors.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final e in PagerBar.slice(errors, _errPage, 10))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PanelCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniTag('Row ${str(e, const ['row'], '—')}', color: c.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          str(e, const ['customerName'], '—'),
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        Text(str(e, const ['reason']), style: AppFonts.panel(size: 12, color: c.danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (errors.length > 10)
          PagerBar(
            total: errors.length,
            page: _errPage,
            pageSize: 10,
            sizes: const [10],
            onPage: (p) => setState(() => _errPage = p),
            onPageSize: (_) {},
          ),
      ],
    ];
  }
}
