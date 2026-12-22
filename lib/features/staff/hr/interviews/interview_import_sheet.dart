import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../core/utils/spreadsheet.dart';
import '../../../../widgets/common.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'interview_models.dart';

// "Import Candidates (CSV / Excel)" modal of Interviews.jsx: pick a file,
// preview the mapped rows, download the sample template, and create one
// interview per row. Rows that fail stay in the preview. Returns true when
// anything was imported, so the list reloads.

Future<bool?> showInterviewImportSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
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
  bool _importedAny = false;
  int _page = 0;

  static const _pageSize = 5;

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
    final mapped = mapInterviewImportRows(sheet.rows);
    setState(() {
      _rows = mapped;
      _fileName = sheet!.fileName;
      _page = 0;
    });
    if (mapped.isEmpty) {
      showSnack(context, 'No valid candidate rows found in the uploaded file.');
    }
  }

  Future<void> _template() async {
    try {
      final bytes = buildXlsx(
        sheetName: 'Interviews',
        headers: interviewTemplateHeaders,
        rows: [interviewTemplateRow(DateTime.now())],
      );
      final saved = await saveXlsxBytes('interviews-import-template.xlsx', bytes);
      if (saved && mounted) showSnack(context, 'Sample template downloaded.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// `handleConfirmImport`: every row at once; failed rows remain.
  Future<void> _import() async {
    if (_rows.isEmpty) return;
    setState(() => _importing = true);
    final repo = HrRepository.of(context);
    final results = await Future.wait(
      _rows.map((row) async {
        try {
          await repo.createInterview(row);
          return null;
        } catch (e) {
          return e;
        }
      }),
    );
    if (!mounted) return;
    final imported = results.where((r) => r == null).length;
    if (imported > 0) _importedAny = true;
    final failed = [
      for (var i = 0; i < _rows.length; i++)
        if (results[i] != null) _rows[i],
    ];
    setState(() => _importing = false);
    if (failed.isNotEmpty) {
      final reason = results.firstWhere((r) => r != null);
      final m = reason is ApiException && reason.message.trim().isNotEmpty
          ? reason.message.trim()
          : 'Some rows could not be imported.';
      setState(() {
        _rows = failed;
        _page = 0;
      });
      showSnack(context, '$imported candidate(s) imported. $m');
      return;
    }
    showSnack(context, 'Imported $imported candidate(s).');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pages = _rows.isEmpty ? 1 : (_rows.length / _pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final start = page * _pageSize;
    final end = (start + _pageSize).clamp(0, _rows.length);
    return PopScope(
      canPop: !_importing,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.table_chart_outlined, color: c.action, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Import Candidates (CSV / Excel)',
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const NoticeBanner(text: 'Upload a .xlsx or .csv file matching the sample template columns.'),
            const SizedBox(height: 14),
            InkWell(
              onTap: _importing ? null : _pick,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 14),
                decoration: BoxDecoration(
                  color: c.bgSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  children: [
                    Icon(Icons.inbox_outlined, size: 34, color: c.action),
                    const SizedBox(height: 8),
                    Text(
                      _fileName.isNotEmpty ? 'Selected: $_fileName' : 'Tap to choose an Excel/CSV file to upload',
                      textAlign: TextAlign.center,
                      style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text('Supports .xlsx and .csv files', style: AppFonts.panel(size: 12, color: c.textMuted)),
                  ],
                ),
              ),
            ),
            if (_rows.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (var i = start; i < end; i++) _PreviewRow(row: _rows[i]),
              if (pages > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text('${page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _template, child: const Text('Download Sample Template')),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _importing ? null : () => Navigator.pop(context, _importedAny),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _rows.isEmpty || _importing ? null : _import,
                    style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                    child: _importing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                          )
                        : Text('Import ${_rows.isNotEmpty ? '(${_rows.length})' : ''}'.trim()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A preview table row: First Name, Last Name, Mobile, Designation, Role.
class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.row});
  final Json row;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    String v(String k) => '${row[k] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: CardFieldGrid(
        children: [
          CardField('First Name', v('firstName')),
          CardField('Last Name', v('lastName')),
          CardField('Mobile', v('mobileNumber')),
          CardField('Designation', v('appliedFor')),
          CardField('Role', v('role')),
        ],
      ),
    );
  }
}
