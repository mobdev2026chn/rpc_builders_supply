import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'documents_models.dart';
import 'documents_repository.dart';
import 'documents_widgets.dart';

/// /staff/documents/:id/edit — loads the document when it was not passed in.
class DocumentEditLoader extends StatelessWidget {
  const DocumentEditLoader({super.key, required this.id, this.initial});
  final String id;
  final DocItem? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return DocumentFormScreen(existing: initial);
    return AsyncBuilder<DocItem>(
      load: () => DocumentsRepository.of(context).document(id),
      frame: (child) => Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Document Details')), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (_, doc, _) => DocumentFormScreen(existing: doc),
    );
  }
}

/// Upload (web DocumentUploadModal) and edit (DocumentEditModal).
/// Files go to POST /documents/upload one by one, then one record holding all
/// of them is saved with POST /documents or PUT /documents/:id.
class DocumentFormScreen extends StatefulWidget {
  const DocumentFormScreen({super.key, this.category, this.defaultCategory, this.existing});

  /// Locks the category (the category tabs' upload buttons).
  final String? category;

  /// Pre-selects a category the user may still change (the hub's button).
  final String? defaultCategory;
  final DocItem? existing;

  @override
  State<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends State<DocumentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _number;
  late final TextEditingController _notes;
  late String _category;
  late String _subType;
  String? _entityId;
  DateTime? _issue;
  DateTime? _expiry;
  String _status = 'VERIFIED';
  List<DocFile> _existingFiles = [];
  List<PickedUpload> _picked = [];
  List<EntityOption> _entities = const [];
  bool _loadingEntities = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;
  bool get _categoryLocked => widget.category != null;

  @override
  void initState() {
    super.initState();
    final d = widget.existing;
    _category = (d?.category ?? widget.category ?? widget.defaultCategory ?? 'EMPLOYEE').toUpperCase();
    if (!docSubTypes.containsKey(_category)) _category = 'GENERAL';
    _subType = d == null ? docSubTypes[_category]!.first.$1 : (d.subType.isEmpty ? 'OTHER' : d.subType);
    _title = TextEditingController(text: d?.title ?? '');
    _number = TextEditingController(text: d?.documentNumber ?? '');
    _notes = TextEditingController(text: d?.notes ?? '');
    if (d != null) {
      _entityId = d.entityId.isEmpty ? null : d.entityId;
      _issue = d.issueDate;
      _expiry = d.expiryDate;
      _status = d.status.isEmpty ? 'VERIFIED' : d.status;
      _existingFiles = d.files;
    }
    _loadEntities();
  }

  @override
  void dispose() {
    _title.dispose();
    _number.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadEntities() async {
    if (_category == 'GENERAL') {
      setState(() => _entities = const []);
      return;
    }
    setState(() => _loadingEntities = true);
    try {
      final list = await DocumentsRepository.of(context).entities(_category);
      if (mounted) setState(() => _entities = list);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _loadingEntities = false);
    }
  }

  void _setCategory(String cat) {
    if (_categoryLocked || _editing || cat == _category) return;
    setState(() {
      _category = cat;
      _subType = docSubTypes[cat]!.first.$1;
      _entityId = null;
    });
    _loadEntities();
  }

  static String _stripExt(String name) => name.replaceFirst(RegExp(r'\.[^/.]+$'), '');

  void _onPicked(List<PickedUpload> files) {
    setState(() => _picked = files);
    // Like the web: the first file added names an untitled upload.
    if (!_editing && _title.text.trim().isEmpty && files.isNotEmpty) _title.text = _stripExt(files.first.name);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_existingFiles.isEmpty && _picked.isEmpty) {
      setState(
        () => _error = _editing
            ? 'At least one file is required. Please keep or upload a file.'
            : 'Please select at least one file to upload.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = DocumentsRepository.of(context);
    try {
      final uploaded = <DocFile>[];
      for (final f in _picked) {
        uploaded.add(await repo.uploadFile(f, category: _category));
      }
      final files = [..._existingFiles, ...uploaded];
      final first = files.isEmpty ? null : files.first;
      final size = files.fold<num>(0, (s, f) => s + f.fileSize);
      final entity = _entities.where((e) => e.id == _entityId).firstOrNull;
      final entityName = entity == null ? null : (entity.name.isNotEmpty ? entity.name : entity.label);
      final entityModel = entity == null || entity.model.isEmpty ? null : entity.model;
      final common = <String, dynamic>{
        'subType': _subType,
        'documentNumber': _number.text.trim(),
        'entityId': _entityId,
        'issueDate': _issue?.toUtc().toIso8601String(),
        'expiryDate': _expiry?.toUtc().toIso8601String(),
        'status': _status,
        'notes': _notes.text.trim(),
        'fileUrl': first?.fileUrl ?? '',
        'fileKey': first?.fileKey ?? '',
        'fileName': first == null || first.fileName.isEmpty ? 'document' : first.fileName,
        'fileType': first == null || first.fileType.isEmpty ? 'application/pdf' : first.fileType,
        'fileSize': size,
      };
      if (_editing) {
        final d = widget.existing!;
        await repo.updateDocument(d.id, {
          'title': _title.text.trim(),
          ...common,
          // Entity: the picked option, else the stored one; none when cleared.
          'entityModel': _entityId == null ? null : (entity != null ? entityModel : _nullIfEmpty(d.entityModel)),
          'entityName': _entityId == null ? '' : (entityName ?? d.entityName),
          'files': [for (final f in files) f.toJson()],
        });
      } else {
        final title = _title.text.trim();
        await repo.createDocument({
          'title': title.isNotEmpty ? title : (first == null ? 'Document' : _stripExt(first.fileName)),
          'category': _category,
          ...common,
          'entityModel': entityModel,
          'entityName': entityName ?? '',
          'files': [for (final f in files) f.toJson()],
          'tags': <String>[],
        });
      }
      if (!mounted) return;
      showSnack(
        context,
        _editing
            ? 'Document updated successfully!'
            : 'Document with ${uploaded.length} file(s) uploaded and saved successfully!',
      );
      context.pop(true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : (_editing ? 'Failed to update document.' : 'Failed to save document.'),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String? _nullIfEmpty(String s) => s.isEmpty ? null : s;

  String get _entityLabel => switch (_category) {
    'EMPLOYEE' => 'Employee / Staff',
    'VEHICLE' => 'Vehicle',
    'CUSTOMER' => 'Customer',
    'VENDOR' => 'Vendor',
    _ => _editing ? 'Asset / Equipment' : 'Asset / Inventory',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cat = docCategory(_category);
    final label = docCategoryShortLabel(_category);
    final subTypes = [for (final s in docSubTypes[_category]!) s.$1];
    if (!subTypes.contains(_subType)) subTypes.add(_subType);
    final statuses = _editing ? [...docStatuses] : docStatuses.take(3).toList();
    if (!statuses.contains(_status)) statuses.add(_status);
    final title = _editing
        ? 'Edit Document Details'
        : _categoryLocked
        ? 'Upload $label Documents'
        : 'Upload New Documents';
    return RequireAccess(
      module: ModuleKeys.documents,
      title: 'Documents',
      child: Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        bottomNavigationBar: SubmitBar(
          label: _editing
              ? (_saving ? 'Saving Changes...' : 'Save Changes')
              : (_saving ? 'Uploading...' : 'Upload & Save (${_picked.length} Files)'),
          icon: Icons.cloud_upload_outlined,
          loading: _saving,
          onPressed: _save,
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_error != null) FormErrorBanner(_error!),
              FormSection(
                title: _editing ? 'Document' : 'Category & Type',
                icon: Icons.folder_open_outlined,
                children: [
                  if (_editing)
                    Align(alignment: Alignment.centerLeft, child: DocTag(_category, docCategoryTagColor(_category)))
                  else if (_categoryLocked)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          Icon(cat.icon, color: c.action),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Selected Module', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                                Text(
                                  '$label Management Documents',
                                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.action),
                                ),
                              ],
                            ),
                          ),
                          DocTag(label, 'blue'),
                        ],
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        Text(
                          'Select Document Category *',
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                        ),
                        const Spacer(),
                        Text('Current: $_category', style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final k in docCategories)
                          ChoiceChip(
                            showCheckmark: false,
                            avatar: Icon(k.icon, size: 16, color: _category == k.key ? context.panel.action : null),
                            label: Text(docCategoryShortLabel(k.key)),
                            selected: _category == k.key,
                            onSelected: (_) => _setCategory(k.key),
                          ),
                      ],
                    ),
                  ],
                  PanelDropdown<String>(
                    label: 'Document Type / Submodule',
                    required: true,
                    hint: 'Select document type',
                    value: _subType,
                    items: subTypes,
                    itemLabel: (v) => docSubTypeLabel(_category, v),
                    onChanged: (v) => setState(() => _subType = v ?? _subType),
                  ),
                  if (_category != 'GENERAL')
                    SearchPickerField<EntityOption>(
                      label: 'Link to $_entityLabel',
                      hint: 'Select ${_category.toLowerCase()}',
                      items: _entities,
                      loading: _loadingEntities,
                      value: _entityId,
                      labelOf: (e) => e.label,
                      idOf: (e) => e.id,
                      icon: cat.icon,
                      onChanged: (e) => setState(() => _entityId = e?.id),
                    ),
                ],
              ),
              FormSection(
                title: 'Document Details',
                icon: Icons.description_outlined,
                children: [
                  PanelTextField(
                    controller: _title,
                    label: _editing ? 'Document Title *' : 'Document Title',
                    hint: 'e.g. John Doe - Aadhaar Card Front & Back',
                    validator: (v) => _editing && v.isEmpty ? 'Please enter document title' : null,
                  ),
                  if (!_editing)
                    Text(
                      'Leave empty to auto-use uploaded file name',
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  PanelTextField(
                    controller: _number,
                    label: 'Document / Ref No.',
                    hint: 'e.g. XXXX-XXXX-1234 / TN-01-AB-1234',
                    icon: Icons.tag_rounded,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: PanelDateField(
                          label: 'Issue Date',
                          value: _issue,
                          onChanged: (d) => setState(() => _issue = d),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PanelDateField(
                          label: 'Expiry Date',
                          value: _expiry,
                          icon: Icons.event_busy_outlined,
                          onChanged: (d) => setState(() => _expiry = d),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Important for Insurance, RC, Driving License, Warranty',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                  PanelDropdown<String>(
                    label: 'Verification Status',
                    value: _status,
                    items: statuses,
                    itemLabel: docStatusLabel,
                    onChanged: (v) => setState(() => _status = v ?? _status),
                  ),
                  PanelTextField(
                    controller: _notes,
                    label: 'Notes / Remarks',
                    hint: _editing
                        ? 'Add any specific notes or instructions...'
                        : 'Add any specific notes or instructions regarding this document...',
                    maxLines: 2,
                  ),
                ],
              ),
              FormSection(
                title: _editing
                    ? 'Attached Files & Media (${_existingFiles.length + _picked.length})'
                    : 'Select / Drop Files *',
                icon: Icons.attach_file_rounded,
                children: [
                  if (_editing && _existingFiles.isNotEmpty) ...[
                    Text(
                      'Current Attached Files:',
                      style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                    ),
                    for (final (i, f) in _existingFiles.indexed)
                      _ExistingFileRow(
                        file: f,
                        index: i,
                        onRemove: () async {
                          final ok = await confirmAction(
                            context,
                            title: 'Remove attached file?',
                            message: f.fileName,
                            confirmLabel: 'Remove',
                            destructive: true,
                          );
                          if (ok && mounted) setState(() => _existingFiles = [..._existingFiles]..removeAt(i));
                        },
                      ),
                  ],
                  FilePickField(
                    label: _editing ? 'Upload Additional Files' : 'Click or pick files to upload',
                    picked: _picked,
                    onPicked: _onPicked,
                  ),
                  Text(
                    'Supports PDF, PNG, JPG, WEBP, MP4 files up to 50MB each.',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Current Attached Files" row of the edit modal: name, size and
/// "Primary Cover" / "File #n".
class _ExistingFileRow extends StatelessWidget {
  const _ExistingFileRow({required this.file, required this.index, required this.onRemove});
  final DocFile file;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
          child: file.isImage
              ? AppNetworkImage(file.fileUrl, fit: BoxFit.cover)
              : Icon(
                  file.isVideo
                      ? Icons.videocam_outlined
                      : file.isPdf
                      ? Icons.picture_as_pdf_outlined
                      : Icons.insert_drive_file_outlined,
                  color: c.action,
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: () => openFileUrl(context, file.fileUrl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.fileName.isEmpty ? 'File' : file.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
                Text(
                  '${docSizeLabel(file.fileSize)} • ${index == 0 ? 'Primary Cover' : 'File #${index + 1}'}',
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Remove attached file',
          onPressed: onRemove,
          icon: Icon(Icons.delete_outline_rounded, color: c.danger),
        ),
      ],
    );
  }
}
