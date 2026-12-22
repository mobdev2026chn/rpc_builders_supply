import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../core/utils/spreadsheet.dart';
import '../../../../widgets/common.dart';
import '../hr_repository.dart';
import 'employee_models.dart';

// "Import Employees (CSV / Excel)" (Employees.jsx): pick a sheet, preview
// the rows (First Name, Last Name, Mobile, Email, Role), then POST
// /employees for each. Failed rows stay for another try.

Future<void> showEmployeeImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => const _ImportSheet(),
  );
}

class _ImportSheet extends StatefulWidget {
  const _ImportSheet();

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  List<Json> _rows = [];
  String _fileName = '';
  bool _importing = false;

  /// `handleDownloadTemplate`.
  Future<void> _template() async {
    try {
      final saved = await saveXlsxBytes(
        'employees-import-template.xlsx',
        buildXlsx(
          sheetName: 'Employees',
          headers: employeeImportTemplateHeaders,
          rows: const [employeeImportTemplateRow],
        ),
      );
      if (saved && mounted) showSnack(context, 'Sample template downloaded.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// `handleImportFile`.
  Future<void> _pick() async {
    SheetData? sheet;
    try {
      sheet = await pickSpreadsheet();
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Could not parse file. Please use a valid CSV or Excel file.');
      }
      return;
    }
    if (sheet == null || !mounted) return;
    final mapped = [for (final r in sheet.rows) ?employeeFromImportRow(r)];
    setState(() {
      _rows = mapped;
      _fileName = sheet!.fileName;
    });
    if (mapped.isEmpty) {
      showSnack(context, 'No valid employee rows found in the uploaded file.');
    }
  }

  /// `handleConfirmImport`: every row at once; failed rows are kept.
  Future<void> _import() async {
    if (_rows.isEmpty) return;
    setState(() => _importing = true);
    final repo = HrRepository.of(context);
    final results = await Future.wait(
      _rows.map<Future<Object?>>((row) async {
        try {
          await repo.createEmployee(row);
          return null;
        } catch (e) {
          return e;
        }
      }),
    );
    if (!mounted) return;
    final imported = results.where((r) => r == null).length;
    final failed = [
      for (var i = 0; i < _rows.length; i++)
        if (results[i] != null) _rows[i],
    ];
    setState(() => _importing = false);
    if (failed.isNotEmpty) {
      final error = results.firstWhere((r) => r != null);
      final m = error is ApiException ? error.message.trim() : '';
      setState(() => _rows = failed);
      showSnack(context, '$imported employee(s) imported. ${m.isEmpty ? 'Some rows could not be imported.' : m}');
      return;
    }
    showSnack(context, 'Imported $imported employee(s) successfully.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Row(
                children: [
                  Icon(Icons.table_view_outlined, color: c.action, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Import Employees (CSV / Excel)',
                      style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.infoLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.info.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, size: 18, color: c.info),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Upload a .xlsx or .csv file matching the sample template columns.',
                            style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _importing ? null : _pick,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 14),
                      decoration: BoxDecoration(
                        color: c.bgMuted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        children: [
                          Icon(Icons.inbox_outlined, size: 34, color: c.action),
                          const SizedBox(height: 8),
                          Text(
                            _fileName.isNotEmpty ? 'Selected: $_fileName' : 'Tap to choose an Excel/CSV file',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text('Supports .xlsx and .csv files', style: AppFonts.panel(size: 12, color: c.textMuted)),
                        ],
                      ),
                    ),
                  ),
                  if (_rows.isNotEmpty) ...[const SizedBox(height: 14), for (final r in _rows) _RowCard(row: r)],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _template,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Download Sample Template'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _importing ? null : () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _rows.isEmpty || _importing ? null : _import,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.action,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(46),
                          ),
                          child: _importing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                )
                              : Text('Import${_rows.isNotEmpty ? ' (${_rows.length})' : ''}'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A preview row: First Name, Last Name, Mobile, Email, Role.
class _RowCard extends StatelessWidget {
  const _RowCard({required this.row});
  final Json row;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    String v(String k) {
      final s = str(row, [k]);
      return s.isEmpty ? '—' : s;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${v('firstName')} ${str(row, const ['lastName'])}'.trim(),
            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Mobile: ${v('mobileNumber')}  ·  Role: ${v('role')}',
            style: AppFonts.panel(size: 12, color: c.textSecondary),
          ),
          Text('Email: ${v('emailAddress')}', style: AppFonts.panel(size: 12, color: c.textMuted)),
        ],
      ),
    );
  }
}
