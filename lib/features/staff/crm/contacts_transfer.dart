import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';

// Contacts Export (Contacts.jsx handleExport + *_EXPORT_COLUMNS, Excel and
// CSV), the Additional contacts Import (ImportContactsModal.jsx) and the
// phone formatting shared by every contacts tab.

typedef _Col = (String label, String key);

const _leadCols = <_Col>[
  ('Reference ID', 'referenceId'),
  ('Contact Name', 'name'),
  ('Phone Number', 'phone'),
  ('Email Address', 'email'),
  ('District', 'district'),
  ('Location', 'location'),
  ('Profession / Category', 'category'),
  ('Status', 'status'),
  ('Assigned To', 'assignedTo'),
  ('Created Date', 'createdAt'),
];

const _customerCols = <_Col>[
  ('Customer ID', 'referenceId'),
  ('Contact Name', 'name'),
  ('Phone Number', 'phone'),
  ('Email Address', 'email'),
  ('Company / Entity', 'company'),
  ('Category', 'category'),
  ('District', 'district'),
  ('Location', 'location'),
  ('Status', 'status'),
  ('Created Date', 'createdAt'),
];

const _staffCols = <_Col>[
  ('Staff Name', 'name'),
  ('Phone Number', 'phone'),
  ('Email Address', 'email'),
  ('Designation', 'designation'),
  ('Role / Department', 'role'),
  ('District', 'district'),
  ('Location', 'location'),
  ('Status', 'status'),
  ('Joined Date', 'createdAt'),
];

const _additionalCols = <_Col>[
  ('Contact Name', 'name'),
  ('Phone Number', 'phone'),
  ('Email Address', 'email'),
  ('Company / Entity', 'company'),
  ('Designation / Role', 'designation'),
  ('Category', 'category'),
  ('District', 'district'),
  ('Location / City', 'location'),
  ('Address', 'address'),
  ('Notes', 'notes'),
  ('Created Date', 'createdAt'),
];

const _companyContactCols = <_Col>[
  ('Company', 'company'),
  ('Company Phone Number', 'companyPhone'),
  ('Contact Name', 'name'),
  ('Designation', 'designation'),
  ('Email Address', 'email'),
  ('District', 'district'),
  ('Location', 'location'),
  ('Created Date', 'createdAt'),
];

const _allCols = <_Col>[
  ('Source Tab', 'source'),
  ('Reference ID', 'referenceId'),
  ('Contact Name', 'name'),
  ('Phone Number', 'phone'),
  ('Email Address', 'email'),
  ('Company / Entity', 'company'),
  ('Designation / Role', 'designation'),
  ('Category / Department', 'category'),
  ('District', 'district'),
  ('Location', 'location'),
  ('Status', 'status'),
  ('Date Added', 'createdAt'),
];

List<_Col> _colsFor(String tab) => switch (tab) {
  'leads' => _leadCols,
  'customers' => _customerCols,
  'staff' => _staffCols,
  'additional' => _additionalCols,
  'companyContacts' => _companyContactCols,
  _ => _allCols,
};

String contactTabLabel(String tab) => switch (tab) {
  'leads' => 'Lead',
  'customers' => 'Customer',
  'staff' => 'Staff',
  'additional' => 'Additional',
  'companyContacts' => 'Company',
  _ => 'Contact',
};

/// Column headers of an export: the directory set for "all", else the tab's.
List<String> contactExportHeaders(String tab, {bool all = false}) => [
  for (final col in all ? _allCols : _colsFor(tab)) col.$1,
];

/// One export cell (the export helpers' getValue): the raw field as text, and
/// "Created Date" as DD MMM YYYY ("—" when missing).
String contactExportCell(Json row, String key) {
  if (key == 'createdAt') return Fmt.date(dateOrNull(row, const ['createdAt']));
  final v = row[key];
  if (v == null) return '';
  if (v is Map) return str(asJson(v), const ['name', 'fullName', 'label']);
  if (v is List) return v.join(',');
  return '$v';
}

List<List<Object?>> _exportRows(String tab, bool all, List<Json> rows) => [
  for (final r in rows) [for (final col in all ? _allCols : _colsFor(tab)) contactExportCell(r, col.$2)],
];

/// `RPC_All_Contacts_Directory_<date>` or `RPC_<TAB>_Contacts_<date>`; the
/// date is the UTC day, like `new Date().toISOString().slice(0, 10)`.
String contactExportFileBase(String tab, {required bool all, DateTime? now}) {
  final day = (now ?? DateTime.now()).toUtc().toIso8601String().substring(0, 10);
  return 'RPC_${all ? 'All_Contacts_Directory' : '${tab.toUpperCase()}_Contacts'}_$day';
}

/// The web's CSV text: a header line and one line per row, a value quoted
/// when it holds a double quote, comma or newline.
String contactsCsv(List<String> headers, List<List<Object?>> rows) {
  String cell(Object? v) {
    final t = '${v ?? ''}';
    return RegExp(r'[",\n]').hasMatch(t) ? '"${t.replaceAll('"', '""')}"' : t;
  }

  return '${headers.map(cell).join(',')}\n${rows.map((r) => r.map(cell).join(',')).join('\n')}';
}

/// The export menu (scope, format, label), in the web's order.
List<(String, String, String)> contactExportOptions(String tab) {
  final label = contactTabLabel(tab);
  return [
    ('current', 'excel', 'Export $label Contacts (Excel)'),
    ('current', 'csv', 'Export $label Contacts (CSV)'),
    ('all', 'excel', 'Export All Contacts Directory (Excel)'),
    ('all', 'csv', 'Export All Contacts Directory (CSV)'),
  ];
}

Future<bool> _saveExport(String fileBase, List<String> headers, List<List<Object?>> rows, {required bool csv}) async {
  if (csv) {
    final uri = await fp.FilePicker.saveFile(
      fileName: '$fileBase.csv',
      bytes: Uint8List.fromList(utf8.encode(contactsCsv(headers, rows))),
      mimeType: 'text/csv',
      dialogTitle: 'Save export',
    );
    return uri != null;
  }
  return saveXlsxBytes('$fileBase.xlsx', buildXlsx(sheetName: 'Data', headers: headers, rows: rows));
}

/// Export menu: the current tab or the whole directory as Excel or CSV, read
/// from GET /contacts/export with the active search / district / category.
/// When that call fails the rows of the current page are exported instead.
Future<void> exportContactsFlow(
  BuildContext context, {
  required String tab,
  String? search,
  String? district,
  String? category,
  List<Json> loadedRows = const [],
}) async {
  final pick = await showPanelSheet<(String, String)>(
    context,
    title: 'Export',
    builder: (ctx) {
      final c = ctx.panel;
      final options = contactExportOptions(tab);
      final colors = [c.success, c.primary, c.action, const Color(0xFF7C3AED)];
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i == 2) const Divider(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                options[i].$2 == 'csv' ? Icons.description_outlined : Icons.table_view_rounded,
                color: colors[i],
              ),
              title: Text(
                options[i].$3,
                style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
              ),
              onTap: () => Navigator.pop(ctx, (options[i].$1, options[i].$2)),
            ),
          ],
        ],
      );
    },
  );
  if (pick == null || !context.mounted) return;
  final all = pick.$1 == 'all';
  final csv = pick.$2 == 'csv';
  final repo = CrmRecordsRepository.of(context);
  showSnack(context, 'Preparing contacts for export...');
  try {
    final rows = await repo.exportContacts(
      tab: all ? 'all' : tab,
      search: search ?? '',
      district: district,
      category: category,
    );
    if (!context.mounted) return;
    if (rows.isEmpty) {
      showSnack(context, 'No contacts found matching current criteria to export.');
      return;
    }
    final saved = await _saveExport(
      contactExportFileBase(tab, all: all),
      contactExportHeaders(tab, all: all),
      _exportRows(tab, all, rows),
      csv: csv,
    );
    if (saved && context.mounted) {
      showSnack(context, 'Exported ${rows.length} contacts to ${csv ? 'CSV' : 'Excel'} successfully!');
    }
  } catch (e) {
    if (!context.mounted) return;
    if (loadedRows.isEmpty) {
      showCrmError(context, e);
      return;
    }
    try {
      final saved = await _saveExport(
        'RPC_${tab}_Contacts_Page',
        contactExportHeaders(tab),
        _exportRows(tab, false, loadedRows),
        csv: csv,
      );
      if (saved && context.mounted) showSnack(context, 'Exported ${loadedRows.length} visible contacts.');
    } catch (e) {
      if (context.mounted) showCrmError(context, e);
    }
  }
}

// ─── Phone helpers (Contacts.jsx formatPhone / cleanPhoneForLink) ────────────

/// "+91 98765 43210" for 10-digit or 91-prefixed 12-digit numbers, otherwise
/// the number keeping only digits and "+"; null when there is no number.
String? contactPhoneDisplay(String? phone) {
  if (phone == null || phone.isEmpty) return null;
  final t = phone.replaceAll(RegExp(r'[^\d+]'), '').trim();
  if (t.isEmpty) return null;
  final n = t.replaceAll(RegExp(r'\D'), '');
  if (n.length == 10) return '+91 ${n.substring(0, 5)} ${n.substring(5)}';
  if (n.length == 12 && n.startsWith('91')) {
    final e = n.substring(2);
    return '+91 ${e.substring(0, 5)} ${e.substring(5)}';
  }
  return t;
}

/// Digits for the tel: / wa.me links: a 10-digit number gets the 91 prefix.
String contactDialDigits(String? phone) {
  final t = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  return t.length == 10 ? '91$t' : t;
}

final _phonePattern = RegExp(r'^[0-9+\s-]{7,15}$');
final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

String _phoneDigits(String phone) {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// Additional contacts import. [categories] are the category master names;
/// a super admin may introduce a new category (created on import).
CrmImportSpec contactImportSpec(
  CrmRecordsRepository repo,
  List<String> categories, {
  required bool superAdmin,
}) {
  const defaultCategory = 'General';
  const sampleName = 'Ramesh Kumar';
  const samplePhone = '9876543210';

  List<String> validate(Map<String, dynamic> row) {
    final errors = <String>[];
    String v(String k) => '${row[k] ?? ''}'.trim();

    if (v('name').isEmpty) {
      errors.add('Full Name is required');
    } else if (v('name').length > 100) {
      errors.add('Full Name cannot exceed 100 characters');
    }

    if (v('phone').isEmpty) {
      errors.add('Phone Number is required');
    } else if (!_phonePattern.hasMatch(v('phone')) || _phoneDigits(v('phone')).length < 7) {
      errors.add('Phone must be 7–15 characters (digits, +, spaces, dashes)');
    }

    if (v('email').isNotEmpty && !_emailRe.hasMatch(v('email'))) errors.add('Invalid email format');

    for (final k in const ['company', 'designation', 'location']) {
      if (v(k).length > 100) {
        errors.add('${k[0].toUpperCase()}${k.substring(1)} cannot exceed 100 characters');
      }
    }
    if (v('notes').length > 500) errors.add('Notes cannot exceed 500 characters');

    if (v('category').isNotEmpty) {
      final match = [
        defaultCategory,
        ...categories,
      ].where((c) => c.toLowerCase() == v('category').toLowerCase()).firstOrNull;
      if (match != null) {
        row['category'] = match;
      } else if (!superAdmin) {
        errors.add('"${v('category')}" is not an existing contact category');
      }
    } else {
      row['category'] = defaultCategory;
    }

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

    if (_phoneDigits(v('phone')) == samplePhone && v('name').toLowerCase() == sampleName.toLowerCase()) {
      errors.insert(0, 'Sample row — delete it before uploading');
    }
    return errors;
  }

  return CrmImportSpec(
    title: 'Import Contacts',
    noun: 'contact',
    templateFile: 'RPC_Contacts_Import_Template.xlsx',
    sheetName: 'Contact Import',
    uniqueKey: 'phone',
    uniqueValue: _phoneDigits,
    columns: const [
      CrmImportColumn(
        'name',
        'Full Name',
        required: true,
        example: sampleName,
        aliases: ['fullname', 'name', 'contactname', 'person'],
      ),
      CrmImportColumn(
        'phone',
        'Phone Number',
        required: true,
        example: samplePhone,
        aliases: ['phonenumber', 'phone', 'mobile', 'mobilenumber', 'contactnumber'],
      ),
      CrmImportColumn(
        'email',
        'Email Address',
        example: 'ramesh@apexbuilders.com',
        aliases: ['emailaddress', 'email', 'emailid', 'mail'],
      ),
      CrmImportColumn(
        'company',
        'Company / Entity',
        example: 'Apex Builders Ltd',
        aliases: [
          'companyentity',
          'company',
          'entity',
          'companyname',
          'organization',
          'organisation',
          'firm',
        ],
      ),
      CrmImportColumn(
        'designation',
        'Designation / Role',
        example: 'Project Manager',
        aliases: ['designationrole', 'designation', 'role', 'jobtitle', 'position'],
      ),
      CrmImportColumn(
        'category',
        'Contact Category',
        example: defaultCategory,
        aliases: ['contactcategory', 'category', 'contacttype', 'group'],
      ),
      CrmImportColumn('district', 'District', example: 'Chennai', aliases: ['district']),
      CrmImportColumn(
        'location',
        'Location / City',
        example: 'Guindy',
        aliases: ['locationcity', 'location', 'city', 'area', 'town'],
      ),
      CrmImportColumn(
        'notes',
        'Notes & Background Info',
        example: 'Key contact for upcoming residential projects',
        aliases: ['notesbackgroundinfo', 'notes', 'note', 'remarks', 'comments'],
      ),
    ],
    notes: [
      'NOTES — READ BEFORE UPLOADING (everything from this line down is ignored during import)',
      '1. Row 2 is a SAMPLE entry only. Please DELETE the sample row and enter your own contacts starting from row 2 before uploading.',
      '2. Columns marked with * are MANDATORY: Full Name, Phone Number. All other columns are optional.',
      '3. Phone Number: 7–15 characters using digits, +, spaces or dashes (e.g. 9876543210 or 0424-2251234). Each phone number must be unique.',
      '4. Contact Category: must be an existing category (${[defaultCategory, ...categories].join(', ')}). Leave blank for "$defaultCategory".',
      '5. District: must be a Tamil Nadu district.',
      '6. Do not rename, reorder or delete the header row (row 1).',
      '7. Duplicate phone numbers: choose "Skip Existing" or "Update Existing" on the import screen. Maximum 2000 contacts per file.',
    ],
    validate: validate,
    submit: repo.importContacts,
  );
}
