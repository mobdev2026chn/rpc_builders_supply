import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../widgets/common.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../reports/ops_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'documents_models.dart';
import 'documents_repository.dart';

// Shared pieces of the Document Management tabs: antd tag colours, KPI row,
// Export / Refresh toolbar, client pager, row actions and the preview sheet.

/// Antd preset tag colour → panel colour.
Color docTagColor(PanelColors c, String name) => switch (name) {
  'blue' => const Color(0xFF1677FF),
  'processing' => c.info,
  'purple' => const Color(0xFF722ED1),
  'green' => const Color(0xFF389E0D),
  'success' => c.success,
  'gold' => const Color(0xFFD48806),
  'cyan' => const Color(0xFF08979C),
  'geekblue' => const Color(0xFF2F54EB),
  'magenta' => const Color(0xFFC41D7F),
  'orange' => const Color(0xFFD46B08),
  'warning' => c.warning,
  'error' || 'red' => c.danger,
  _ => c.textMuted,
};

class DocTag extends StatelessWidget {
  const DocTag(this.label, this.color, {super.key});
  final String label;
  final String color;

  @override
  Widget build(BuildContext context) => Pill(label, color: docTagColor(context.panel, color), dense: true);
}

/// The four `rpc-kpi-card`s of a tab (blue, green, orange, red).
class DocKpiRow extends StatelessWidget {
  const DocKpiRow(this.kpis, {super.key, required this.icons});
  final List<DocKpiValue> kpis;
  final List<IconData> icons;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final colors = [c.primary, c.success, c.warning, c.danger];
    return KpiGrid(
      tiles: [
        for (final (i, k) in kpis.indexed)
          CrmKpi(
            label: k.$1,
            value: '${k.$2}',
            caption: k.$3,
            icon: icons[i % icons.length],
            color: colors[i % colors.length],
          ),
      ],
    );
  }
}

/// Export (Excel / CSV) button of each tab's header.
class DocToolbar extends StatelessWidget {
  const DocToolbar({super.key, required this.onExport});
  final ValueChanged<bool> onExport;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        PopupMenuButton<bool>(
          tooltip: 'Export',
          onSelected: onExport,
          itemBuilder: (_) => const [
            PopupMenuItem(value: false, child: Text('Export as Excel (.xlsx)')),
            PopupMenuItem(value: true, child: Text('Export as CSV (.csv)')),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_rounded, size: 17, color: c.textSecondary),
                const SizedBox(width: 6),
                Text('Export', style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One export column: header and the row's value (the web's `exportValue`).
typedef DocExportColumn<T> = (String, Object? Function(T));

/// The web's Export menu: `<fileBase>_YYYY-MM-DD.xlsx|.csv` of the loaded rows.
Future<void> exportDocRows<T>(
  BuildContext context, {
  required List<T> rows,
  required List<DocExportColumn<T>> columns,
  required String fileBase,
  required String noun,
  required bool csv,
}) async {
  if (rows.isEmpty) {
    showSnack(context, 'No data to export');
    return;
  }
  final headers = [for (final col in columns) col.$1];
  final data = [
    for (final r in rows) [for (final col in columns) col.$2(r)],
  ];
  try {
    final bool saved;
    if (csv) {
      String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
      final text = [headers.map(cell).join(','), for (final r in data) r.map(cell).join(',')].join('\n');
      final uri = await fp.FilePicker.saveFile(
        fileName: '${fileBase}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
        bytes: Uint8List.fromList(utf8.encode('﻿$text')),
        mimeType: 'text/csv',
        dialogTitle: 'Save export',
      );
      saved = uri != null;
    } else {
      saved = await exportXlsx(fileBase: fileBase, headers: headers, rows: data);
    }
    if (saved && context.mounted) showSnack(context, '$noun exported as ${csv ? 'CSV' : 'Excel'}');
  } catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// Client-side table pagination (`1-12 of 50`), hidden when one page fits.
class DocPager extends StatelessWidget {
  const DocPager({
    super.key,
    required this.page,
    required this.count,
    required this.pageSize,
    required this.onPage,
  });
  final int page;
  final int count;
  final int pageSize;
  final ValueChanged<int> onPage;

  static int pagesFor(int count, int pageSize) => count == 0 ? 1 : (count / pageSize).ceil();

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pages = pagesFor(count, pageSize);
    if (pages <= 1) return const SizedBox(height: 8);
    final p = page.clamp(0, pages - 1);
    final start = p * pageSize + 1;
    final end = ((p + 1) * pageSize).clamp(0, count);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('$start-$end of $count', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 0 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          '${p + 1} / $pages',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
        ),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < pages - 1 ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Rows of the current client page.
List<T> docPageSlice<T>(List<T> rows, int page, int pageSize) {
  final pages = DocPager.pagesFor(rows.length, pageSize);
  final p = page.clamp(0, pages - 1);
  return rows.skip(p * pageSize).take(pageSize).toList();
}

/// Empty table text (icon, title, hint).
class DocEmpty extends StatelessWidget {
  const DocEmpty({super.key, required this.icon, required this.title, required this.hint});
  final IconData icon;
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Icon(icon, size: 36, color: c.textSubtle),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 14, weight: FontWeight.w500, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(hint, textAlign: TextAlign.center, style: AppFonts.panel(size: 12, color: c.textMuted)),
        ],
      ),
    );
  }
}

// ─── Row actions (the ⋯ dropdown of every document table) ───────────────────

enum DocAction { preview, edit, download, delete }

class DocActionsButton extends StatelessWidget {
  const DocActionsButton({super.key, required this.previewLabel, required this.onSelected});
  final String previewLabel;
  final ValueChanged<DocAction> onSelected;

  @override
  Widget build(BuildContext context) {
    PopupMenuItem<DocAction> item(DocAction a, IconData icon, String label, Color color) => PopupMenuItem(
      value: a,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Text(label, style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: color)),
        ],
      ),
    );
    return PopupMenuButton<DocAction>(
      tooltip: 'Actions',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: onSelected,
      itemBuilder: (_) => [
        item(DocAction.preview, Icons.visibility_outlined, previewLabel, const Color(0xFF0284C7)),
        item(DocAction.edit, Icons.edit_outlined, 'Edit Document', const Color(0xFFEA580C)),
        item(DocAction.download, Icons.download_rounded, 'Download File', const Color(0xFF16A34A)),
        const PopupMenuDivider(),
        item(DocAction.delete, Icons.delete_outline_rounded, 'Delete Document', const Color(0xFFEF4444)),
      ],
    );
  }
}

/// Runs a row action. [onChanged] reloads the list after an edit or delete.
Future<void> runDocAction(
  BuildContext context,
  DocItem doc,
  DocAction action, {
  required Future<void> Function() onChanged,
  required String deletedMessage,
  String? deleteFailedMessage,
}) async {
  switch (action) {
    case DocAction.preview:
      await showDocumentPreview(context, doc);
    case DocAction.edit:
      final changed = await context.push<bool>('/staff/documents/${doc.id}/edit', extra: doc);
      if (changed == true) await onChanged();
    case DocAction.download:
      if (doc.fileUrl.isEmpty) {
        showSnack(context, 'No file attached');
        return;
      }
      await openFileUrl(context, doc.fileUrl);
    case DocAction.delete:
      final ok = await confirmAction(
        context,
        title: 'Delete Document',
        message: 'Are you sure you want to permanently delete "${doc.title}"?',
        confirmLabel: 'Delete Document',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      try {
        await DocumentsRepository.of(context).deleteDocument(doc.id);
        if (context.mounted) showSnack(context, deletedMessage);
        await onChanged();
      } catch (e) {
        if (!context.mounted) return;
        if (deleteFailedMessage != null) {
          showSnack(context, deleteFailedMessage);
        } else {
          showErrorSnack(context, e);
        }
      }
  }
}

/// Up to four file thumbnails and "+N" (shown when a record has 2+ files).
class DocThumbStrip extends StatelessWidget {
  const DocThumbStrip({super.key, required this.files, this.size = 24});
  final List<DocFile> files;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (files.length <= 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          for (final f in files.take(4))
            Container(
              width: size,
              height: size,
              margin: const EdgeInsets.only(right: 4),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: c.border),
              ),
              child: f.fileType.startsWith('image/') ||
                      RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false).hasMatch(f.fileName)
                  ? AppNetworkImage(f.fileUrl, fit: BoxFit.cover)
                  : Container(
                      color: const Color(0x1AEF4444),
                      child: const Icon(Icons.picture_as_pdf_outlined, size: 13, color: Color(0xFFEF4444)),
                    ),
            ),
          if (files.length > 4)
            Text('+${files.length - 4}', style: AppFonts.panel(size: 11, color: c.textMuted)),
        ],
      ),
    );
  }
}

/// Expiry tag of the Vehicle and Asset tabs: "No Expiry", "Expired (d/M/yyyy)",
/// "Nd · d/M/yyyy" (within 30 days) or "Valid · d/M/yyyy".
class ExpiryTag extends StatelessWidget {
  const ExpiryTag({super.key, required this.doc});
  final DocItem doc;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final days = doc.daysToExpiry;
    final date = docLocaleDate(doc.expiryDate);
    return switch (doc.expiryState) {
      ExpiryState.none => Text('No Expiry', style: AppFonts.panel(size: 12, color: c.textMuted)),
      ExpiryState.expired => DocTag('Expired ($date)', 'error'),
      ExpiryState.soon => DocTag('${days}d · $date', 'warning'),
      ExpiryState.valid => DocTag('Valid · $date', 'success'),
    };
  }
}

// ─── Preview sheet (DocumentPreviewModal) ───────────────────────────────────

Future<void> showDocumentPreview(BuildContext context, DocItem doc) {
  final files = doc.files;
  return showPanelSheet<void>(
    context,
    title: doc.title.isNotEmpty ? doc.title : (files.isEmpty ? doc.fileName : files.first.fileName),
    builder: (_) => _DocumentPreview(doc: doc),
  );
}

class _DocumentPreview extends StatefulWidget {
  const _DocumentPreview({required this.doc});
  final DocItem doc;

  @override
  State<_DocumentPreview> createState() => _DocumentPreviewState();
}

class _DocumentPreviewState extends State<_DocumentPreview> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = widget.doc;
    final files = d.files;
    final cur = files.isEmpty ? null : files[_i.clamp(0, files.length - 1)];
    final url = cur?.fileUrl ?? d.fileUrl;
    final name = cur?.fileName ?? (d.fileName.isEmpty ? 'document' : d.fileName);
    final type = (cur?.fileType ?? d.fileType).toLowerCase();
    final isImage = type.startsWith('image/') ||
        RegExp(r'\.(jpg|jpeg|png|webp|gif|svg|avif)$', caseSensitive: false).hasMatch(name.isEmpty ? url : name);
    // Same sum as the web modal: the record's fileSize plus every file's size.
    final totalSize = files.fold<num>(d.fileSize, (s, f) => s + f.fileSize);
    final expired = d.expiryDate != null && d.expiryDate!.isBefore(DateTime.now());
    void step(int by) => setState(() => _i = (_i + by + files.length) % files.length);

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          Expanded(child: value),
        ],
      ),
    );
    Text text(String v, {Color? color, FontWeight weight = FontWeight.w400}) =>
        Text(v, style: AppFonts.panel(size: 13, weight: weight, color: color ?? c.textPrimary));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (files.length > 1) DocTag('${files.length} Files Attached', 'geekblue'),
            DocTag(d.status, docPreviewStatusColor(d.status)),
            if (d.category.isNotEmpty) DocTag(d.category, 'blue'),
          ],
        ),
        const SizedBox(height: 12),
        if (files.length > 1)
          Row(
            children: [
              TextButton.icon(
                onPressed: () => step(-1),
                icon: const Icon(Icons.chevron_left_rounded),
                label: const Text('Prev'),
              ),
              Expanded(
                child: Text(
                  'File ${_i + 1} of ${files.length}: $name (${docSizeLabel(cur?.fileSize)})',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
              ),
              TextButton.icon(
                onPressed: () => step(1),
                icon: const Icon(Icons.chevron_right_rounded),
                label: const Text('Next'),
              ),
            ],
          ),
        Container(
          height: 220,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: isImage
              ? InkWell(onTap: () => openFileUrl(context, url), child: AppNetworkImage(url, fit: BoxFit.contain))
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        cur?.isVideo == true
                            ? Icons.play_circle_outline_rounded
                            : cur?.isPdf == true
                            ? Icons.picture_as_pdf_outlined
                            : Icons.description_outlined,
                        size: 40,
                        color: c.textSubtle,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        cur?.isVideo == true || cur?.isPdf == true
                            ? name
                            : 'Direct preview not available for $name (${type.isEmpty ? 'document' : type}).',
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 12.5, color: c.textMuted),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: url.isEmpty ? null : () => openFileUrl(context, url),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: Text(cur?.isVideo == true || cur?.isPdf == true ? 'Open' : 'Download to View'),
                      ),
                    ],
                  ),
                ),
        ),
        if (files.length > 1) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: files.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final f = files[i];
                return InkWell(
                  onTap: () => setState(() => _i = i),
                  child: Container(
                    width: 52,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: i == _i ? c.action : c.border, width: i == _i ? 2 : 1),
                    ),
                    child: f.isImage
                        ? AppNetworkImage(f.fileUrl, fit: BoxFit.cover)
                        : const Icon(Icons.picture_as_pdf_outlined, color: Color(0xFFEF4444)),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 12),
        row('Linked Entity', text(d.entityName.isEmpty ? 'General / Unassigned' : d.entityName, weight: FontWeight.w600)),
        row(
          'Document Type',
          Align(alignment: Alignment.centerLeft, child: DocTag(d.subType.isEmpty ? 'General' : d.subType, 'cyan')),
        ),
        row('Document No.', text(d.documentNumber.isEmpty ? 'N/A' : d.documentNumber)),
        row('Total File Count', text('${files.length} file(s)', weight: FontWeight.w600)),
        row('Total Size', text(docSizeLabel(totalSize))),
        row(
          'Expiry Date',
          d.expiryDate == null
              ? text('No Expiry')
              : text(
                  '${docLocaleDate(d.expiryDate)}${expired ? ' (Expired)' : ''}',
                  color: expired ? c.danger : c.textSecondary,
                ),
        ),
        row('Uploaded By', text(d.uploadedByName.isEmpty ? 'Admin' : d.uploadedByName)),
        row('Upload Date', text(docLocaleDateTime(d.createdAt))),
        row('Notes', text(d.notes.isEmpty ? 'None' : d.notes)),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Close'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: url.isEmpty ? null : () => openFileUrl(context, url),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(files.length > 1 ? 'Download File (${_i + 1}/${files.length})' : 'Download File'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
