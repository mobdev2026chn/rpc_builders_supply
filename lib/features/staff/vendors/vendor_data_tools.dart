import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../crm/crm_records_widgets.dart' show CrmImportColumn, CrmImportSpec;
import '../crm/customer_import.dart' show parseImportDate;
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// The Vendor Management toolbar tools of the deployed web page: Export
// (GET /vendors/export → RPC_Vendors_Directory_YYYYMMDD), Import (the
// "Vendor Import" template → POST /vendors/bulk-import) and the Vendor
// Activities Timeline (GET /vendors/activities).

// ─── Export ──────────────────────────────────────────────────────────────────

String _text(Json v, String key) => str(v, [key]);

/// Export columns (label → value) in the web's order.
final List<(String, Object? Function(Json))> vendorExportColumns = [
  ('Vendor ID', (v) => _text(v, 'vendorCode')),
  ('Company Name', (v) => _text(v, 'companyName')),
  ('Contact Person', (v) => str(v, const ['contactPerson', 'vendorName'])),
  ('Date of Birth', (v) => _text(v, 'dob')),
  ('Phone', (v) => _text(v, 'phone')),
  ('Alternate Phone', (v) => _text(v, 'alternatePhone')),
  ('Email', (v) => _text(v, 'email')),
  ('GSTIN', (v) => _text(v, 'gstin')),
  ('Category', (v) => _text(v, 'vendorCategory')),
  ('Vendor Type', (v) => _text(v, 'vendorType')),
  ('District', (v) => _text(v, 'district')),
  ('City', (v) => _text(v, 'city')),
  ('Taluk', (v) => _text(v, 'taluk')),
  ('Pincode', (v) => _text(v, 'pincode')),
  ('Address', (v) => _text(v, 'address')),
  ('Status', (v) => str(v, const ['status'], 'active').toUpperCase()),
  ('Rating', (v) => _nonZero(v, const ['rating', 'vendorRating'])),
  ('Credit Days', (v) => _nonZero(v, const ['creditDays'])),
  ('Credit Limit (₹)', (v) => _nonZero(v, const ['creditLimit'])),
  ('Commission (%)', (v) => _nonZero(v, const ['commission'])),
  (
    'Created Date',
    (v) {
      final d = dateOrNull(v, const ['createdAt']);
      return d == null ? '' : DateFormat('yyyy-MM-dd').format(d.toLocal());
    },
  ),
];

/// `value || '0'` — the first truthy number among [keys], else '0'.
Object _nonZero(Json v, List<String> keys) {
  for (final k in keys) {
    final n = numOrNull(v, [k]);
    if (n != null && n != 0) return n;
  }
  return '0';
}

/// Rows of the export sheet for [vendors].
List<List<Object?>> vendorExportRows(List<Json> vendors) => [
  for (final v in vendors) [for (final (_, value) in vendorExportColumns) value(v)],
];

/// `RPC_Vendors_Directory_YYYYMMDD`.
String vendorExportFileBase([DateTime? now]) =>
    'RPC_Vendors_Directory_${DateFormat('yyyyMMdd').format(now ?? DateTime.now())}';

/// Exports the vendor directory like the web Export menu: the server export
/// (with the GST filter), falling back to the [local] list when the export
/// call fails for any reason other than a missing permission.
Future<void> exportVendors(
  BuildContext context, {
  required VendorRepository repo,
  required String format,
  required List<VendorRecord> local,
  String gst = 'all',
}) async {
  final label = format == 'csv' ? 'CSV' : 'Excel';
  List<Json> rows;
  var fallback = false;
  try {
    rows = await repo.exportVendors(gst: gst == 'all' ? null : gst);
  } on ApiException catch (e) {
    if (e.isForbidden) {
      if (context.mounted) {
        showSnack(context, e.message.isNotEmpty ? e.message : 'You do not have permission to export vendors.');
      }
      return;
    }
    rows = [for (final v in local) v.raw];
    fallback = true;
  } catch (_) {
    rows = [for (final v in local) v.raw];
    fallback = true;
  }
  final base = vendorExportFileBase();
  final headers = [for (final (h, _) in vendorExportColumns) h];
  final data = vendorExportRows(rows);
  try {
    final saved = format == 'csv'
        ? await _saveCsv('$base.csv', headers, data)
        : await saveXlsxBytes('$base.xlsx', buildXlsx(sheetName: 'Data', headers: headers, rows: data));
    if (!saved || !context.mounted) return;
    showSnack(
      context,
      fallback
          ? 'Exported ${rows.length} vendors to $label.'
          : 'Exported ${rows.length} vendors to $label successfully!',
    );
  } catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

Future<bool> _saveCsv(String fileName, List<String> headers, List<List<Object?>> rows) async {
  String cell(Object? v) {
    final s = '${v ?? ''}';
    return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final text = StringBuffer('﻿')..writeln(headers.map(cell).join(','));
  for (final r in rows) {
    text.writeln(r.map(cell).join(','));
  }
  final uri = await fp.FilePicker.saveFile(
    fileName: fileName,
    bytes: Uint8List.fromList(utf8.encode(text.toString())),
    mimeType: 'text/csv',
    dialogTitle: 'Save export',
  );
  return uri != null;
}

/// The Export menu ("Export to Excel (.xls)" / "Export to CSV (.csv)").
Future<String?> pickExportFormat(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  backgroundColor: context.panel.bgCard,
  builder: (ctx) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.table_chart_outlined, color: Color(0xFF16A34A)),
          title: const Text('Export to Excel (.xls)'),
          onTap: () => Navigator.pop(ctx, 'excel'),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined, color: Color(0xFF0284C7)),
          title: const Text('Export to CSV (.csv)'),
          onTap: () => Navigator.pop(ctx, 'csv'),
        ),
        const SizedBox(height: 8),
      ],
    ),
  ),
);

// ─── Import ──────────────────────────────────────────────────────────────────

const _sampleCompany = 'Sri Balaji Steels & Cement';
const _samplePhone = '9842154321';
final _gstRe = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');
final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _mobileRe = RegExp(r'^[6-9]\d{9}$');

String _lastTenDigits(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// Per-row checks of the web import (normalises [row] in place).
List<String> validateVendorImportRow(Map<String, dynamic> row) {
  final errors = <String>[];
  String v(String k) => '${row[k] ?? ''}'.trim();

  if (v('companyName').isEmpty) errors.add('Company Name is required');

  final phone = _lastTenDigits(v('phone'));
  if (phone.isEmpty) {
    errors.add('Phone Number is required');
  } else if (_mobileRe.hasMatch(phone)) {
    row['phone'] = phone;
  } else {
    errors.add('Phone must be 10 digits starting 6-9');
  }

  if (v('alternatePhone').isNotEmpty) {
    final alt = _lastTenDigits(v('alternatePhone'));
    if (_mobileRe.hasMatch(alt)) {
      row['alternatePhone'] = alt;
    } else {
      errors.add('Alternate Mobile must be 10 digits starting 6-9');
    }
  }

  if (v('email').isNotEmpty && !_emailRe.hasMatch(v('email'))) errors.add('Invalid email format');

  if (v('dob').isNotEmpty) {
    final dob = parseImportDate(v('dob'));
    if (dob == null) {
      errors.add('Date of Birth must be DD-MM-YYYY');
    } else {
      row['dob'] = dob;
    }
  }

  if (v('gstin').isNotEmpty) {
    final gst = v('gstin').toUpperCase().replaceAll(RegExp(r'\s'), '');
    row['gstin'] = gst;
    if (!_gstRe.hasMatch(gst)) errors.add('Invalid GSTIN (15 characters)');
  }

  if (v('pincode').isNotEmpty) {
    final pin = v('pincode').replaceAll(RegExp(r'\s'), '');
    row['pincode'] = pin;
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) errors.add('Pincode must be 6 digits');
  }

  if (v('vendorType').isNotEmpty) {
    final match = defaultVendorTypes.where((t) => t.toLowerCase() == v('vendorType').toLowerCase()).firstOrNull;
    if (match != null) row['vendorType'] = match;
  }

  row['country'] = 'India';
  row['state'] = 'Tamil Nadu';

  if (v('district').isNotEmpty) {
    final match = tamilNaduDistricts.where((d) => d.toLowerCase() == v('district').toLowerCase()).firstOrNull;
    if (match != null) {
      row['district'] = match;
    } else {
      errors.add('"${v('district')}" is not a Tamil Nadu district');
    }
  }

  for (final key in const ['creditDays', 'creditLimit', 'commission']) {
    if (v(key).isEmpty) continue;
    final n = num.tryParse(v(key));
    if (n == null || n < 0) {
      errors.add('$key must be a non-negative number');
    } else {
      row[key] = n;
    }
  }

  if (phone == _samplePhone && v('companyName').toLowerCase() == _sampleCompany.toLowerCase()) {
    errors.insert(0, 'Sample row — delete it before uploading');
  }
  return errors;
}

/// The vendor import (template RPC_Vendors_Import_Template.xlsx, sheet
/// "Vendor Import", Skip / Update Existing, max 2000 rows).
CrmImportSpec vendorImportSpec(VendorRepository repo) {
  final types = defaultVendorTypes.join(', ');
  return CrmImportSpec(
    title: 'Import Vendors',
    noun: 'vendor',
    templateFile: 'RPC_Vendors_Import_Template.xlsx',
    sheetName: 'Vendor Import',
    uniqueKey: 'phone',
    uniqueValue: _lastTenDigits,
    columns: [
      const CrmImportColumn(
        'companyName',
        'Company Name',
        required: true,
        example: _sampleCompany,
        aliases: ['companyname', 'company', 'firm', 'firmname', 'businessname', 'vendorcompany'],
      ),
      const CrmImportColumn(
        'vendorName',
        'Contact Person / Vendor Name',
        example: 'R. Subramaniam',
        aliases: [
          'contactpersonvendorname',
          'vendorname',
          'contactperson',
          'fullname',
          'name',
          'person',
          'contactname',
        ],
      ),
      const CrmImportColumn(
        'phone',
        'Phone Number',
        required: true,
        example: _samplePhone,
        aliases: [
          'phonenumber',
          'phone',
          'mobile',
          'mobilenumber',
          'mobile1',
          'mobilenumber1',
          'contactphone',
          'contactnumber',
          'mobileno',
        ],
      ),
      const CrmImportColumn(
        'alternatePhone',
        'Alternate Mobile',
        example: '9443210987',
        aliases: ['alternatemobile', 'alternatephone', 'mobile2', 'mobilenumber2', 'phone2', 'altphone'],
      ),
      const CrmImportColumn(
        'email',
        'Email ID',
        example: 'subramaniam@balajisteels.com',
        aliases: ['emailid', 'email', 'emailaddress', 'mail'],
      ),
      const CrmImportColumn(
        'dob',
        'Date of Birth (DD-MM-YYYY)',
        example: '20-05-1985',
        aliases: ['dateofbirth', 'dob', 'birthdate'],
      ),
      const CrmImportColumn(
        'gstin',
        'GSTIN',
        example: '33AABCS1429B1Z8',
        aliases: ['gstin', 'gst', 'gstnumber', 'taxid'],
      ),
      const CrmImportColumn(
        'vendorCategory',
        'Vendor Category',
        example: 'Standard',
        aliases: ['vendorcategory', 'category', 'scale', 'standing', 'class'],
      ),
      const CrmImportColumn(
        'vendorType',
        'Vendor Type',
        example: 'Distributor',
        aliases: ['vendortype', 'type', 'businessoperation', 'operationtype'],
      ),
      const CrmImportColumn('district', 'District', example: 'Erode', aliases: ['district', 'statedistrict']),
      const CrmImportColumn(
        'city',
        'City / Town',
        example: 'Erode',
        aliases: ['citytown', 'city', 'location', 'town', 'area'],
      ),
      const CrmImportColumn('taluk', 'Taluk', example: 'Erode', aliases: ['taluk', 'tehsil', 'block']),
      const CrmImportColumn(
        'pincode',
        'Pincode',
        example: '638001',
        aliases: ['pincode', 'pin', 'postalcode', 'zip', 'zipcode'],
      ),
      const CrmImportColumn(
        'address',
        'Full Address',
        example: '42 Brough Road, Near Bus Stand',
        aliases: ['fulladdress', 'address', 'street', 'officeaddress'],
      ),
      const CrmImportColumn('creditDays', 'Credit Days', example: '30', aliases: ['creditdays', 'days', 'creditterm']),
      const CrmImportColumn(
        'creditLimit',
        'Credit Limit',
        example: '500000',
        aliases: ['creditlimit', 'limit', 'creditamount'],
      ),
      const CrmImportColumn(
        'commission',
        'Commission %',
        example: '2.5',
        aliases: ['commission', 'commissionpercentage', 'commissionpercent'],
      ),
    ],
    notes: [
      'NOTES — READ BEFORE UPLOADING (everything from this line down is ignored during import)',
      '1. Row 2 is a SAMPLE entry only. Please DELETE the sample row and enter your own vendors starting from row 2 before uploading.',
      '2. Columns marked with * are MANDATORY: Company Name, Phone Number. All other columns are optional.',
      '3. Phone Number: 10 digits starting with 6, 7, 8 or 9 — no +91, spaces or dashes. Each phone number must be unique.',
      '4. Vendor Type: $types (blank = Distributor). New Vendor Categories/Types are created automatically if not found.',
      '5. Date of Birth: use DD-MM-YYYY format, e.g. 20-05-1985.',
      '6. Country (India) and State (Tamil Nadu) are filled automatically. District must be a Tamil Nadu district — see the "Instructions" sheet.',
      '7. Pincode: 6 digits. GSTIN: 15 characters (e.g. 33AABCS1429B1Z8). Do not rename, reorder or delete the header row (row 1).',
      '8. Duplicate phone numbers: choose "Skip Existing" or "Update Existing" on the import screen. Maximum 2000 vendors per file.',
    ],
    validate: validateVendorImportRow,
    submit: repo.importVendors,
  );
}

// ─── Vendor Activities Timeline ──────────────────────────────────────────────

/// Opens the "Vendor Activities Timeline" (the web's right-hand drawer).
Future<void> showVendorActivities(BuildContext context, VendorRepository repo) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: context.panel.bgCard,
  builder: (ctx) => SizedBox(
    height: MediaQuery.sizeOf(ctx).height * 0.85,
    child: _ActivitiesSheet(repo: repo),
  ),
);

class _ActivitiesSheet extends StatefulWidget {
  const _ActivitiesSheet({required this.repo});
  final VendorRepository repo;

  @override
  State<_ActivitiesSheet> createState() => _ActivitiesSheetState();
}

class _ActivitiesSheetState extends State<_ActivitiesSheet> {
  List<Json>? _items;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final items = await widget.repo.activities(page: 1, limit: 50);
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _colorOf(Json a) {
    final action = str(a, const ['action']);
    if (action == 'STAFF_ASSIGNED') return const Color(0xFF2563EB);
    if (str(a, const ['type']) == 'review') {
      return action == 'COMPLAINT_LOGGED' ? const Color(0xFFDC2626) : const Color(0xFFD97706);
    }
    return const Color(0xFFEA580C);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 8, 8),
          child: Row(
            children: [
              Icon(Icons.history_rounded, color: c.action, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Vendor Activities Timeline',
                  style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items == null
              ? (_loading
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(strokeWidth: 2.5),
                            const SizedBox(height: 12),
                            Text(
                              'Loading recent vendor activities...',
                              style: AppFonts.panel(size: 13, color: c.textMuted),
                            ),
                          ],
                        ),
                      )
                    : MessageView.error(_error ?? 'Error', onRetry: _load))
              : items.isEmpty
              ? const InlineEmpty('No recent vendor activities recorded', icon: Icons.history_rounded)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Showing ${items.length} recent activity logs across assigned vendors:',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
                      for (final a in items) _entry(a),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _entry(Json a) {
    final c = context.panel;
    final color = _colorOf(a);
    final vendor = asJson(a['vendor']);
    final by = asJson(a['performedBy']);
    final byName = str(by, const ['name']);
    final byRole = str(by, const ['role']);
    final description = str(a, const ['description']);
    final district = str(vendor, const ['district']);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              const SizedBox(height: 4),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 2),
                ),
              ),
              Expanded(child: Container(width: 1.5, color: c.borderSubtle)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Pill(str(a, const ['title'], 'Vendor Update'), color: color, dense: true),
                      Text(
                        Fmt.dateTime(dateOrNull(a, const ['timestamp'])?.toLocal()),
                        style: AppFonts.panel(size: 11, color: c.textSubtle),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_on_outlined, size: 14, color: c.action),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: str(vendor, const ['companyName'], 'Vendor'),
                            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                            children: [
                              if (district.isNotEmpty)
                                TextSpan(
                                  text: '  ($district)',
                                  style: AppFonts.panel(size: 11, color: c.textMuted),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(description, style: AppFonts.panel(size: 12, color: c.textSecondary)),
                    ),
                  if (byName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: MetaLine(
                        Icons.person_outline_rounded,
                        'By: $byName${byRole.isNotEmpty ? ' ($byRole)' : ''}',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
