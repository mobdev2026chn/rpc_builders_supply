import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'services_api.dart';
import 'website_common.dart';
import '../../../widgets/web_dropdown.dart';

// Website → Services: mirrors the live web page `SOe` (/admin/services) and
// its sub-services panel `COe`. Each category card shows its icon, title and
// /services/<slug>; expanding it lists the sub-services
// (GET /sub-categories/category/:id) with their variants.

IconData serviceIconData(String key) => switch (key) {
  'truck' => Icons.local_shipping_outlined,
  'shield' => Icons.shield_outlined,
  'discount' => Icons.percent_rounded,
  'warehouse' => Icons.warehouse_outlined,
  'building' => Icons.apartment_outlined,
  'layers' => Icons.layers_outlined,
  'hardhat' => Icons.engineering_outlined,
  'clipboard' => Icons.assignment_turned_in_outlined,
  'star' => Icons.star_outline_rounded,
  'starhalf' || 'starHalf' => Icons.star_half_rounded,
  'chevronRight' => Icons.chevron_right_rounded,
  'chevronLeft' => Icons.chevron_left_rounded,
  'clock' => Icons.schedule_rounded,
  'cart' => Icons.shopping_cart_outlined,
  'flame' => Icons.local_fire_department_outlined,
  'calculator' => Icons.calculate_outlined,
  'headset' => Icons.headset_mic_outlined,
  'droplets' => Icons.water_drop_outlined,
  'wrench' => Icons.build_outlined,
  'container' => Icons.all_inbox_outlined,
  'gauge' => Icons.speed_rounded,
  'flask' => Icons.science_outlined,
  _ => Icons.inventory_2_outlined,
};

/// The page subtitle: "N service categor(y|ies) · manage categories and their sub-services".
String servicesSubtitle(int n) => '$n service categor${n == 1 ? 'y' : 'ies'} · manage categories and their sub-services';

ServicesRepository _repo(BuildContext context) {
  try {
    return Provider.of<ServicesRepository>(context, listen: false);
  } on ProviderNotFoundException {
    return ServicesRepository(context.read<ApiClient>());
  }
}

class WebsiteServicesScreen extends StatelessWidget {
  const WebsiteServicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.services,
      title: 'Services',
      child: _ServicesPage(),
    );
  }
}

class _ServicesPage extends StatefulWidget {
  const _ServicesPage();

  @override
  State<_ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<_ServicesPage> {
  List<ServiceCategory>? _categories;
  Object? _error;
  bool _loading = true;

  /// Slug of the expanded category (one at a time, as on the web).
  String? _expanded;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await _repo(context).categories();
      if (!mounted) return;
      setState(() {
        _categories = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_categories != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([ServiceCategory? category]) async {
    final saved = await showPanelSheet<bool>(
      context,
      title: category == null ? 'New Category' : 'Edit Category',
      builder: (_) => _CategoryForm(category: category, repo: _repo(context)),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(ServiceCategory cat) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Category',
      message: 'Delete "${cat.title}" and its sub-services?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(
      context,
      () => _repo(context).deleteCategory(cat.id.isNotEmpty ? cat.id : cat.slug),
      success: 'Service category "${cat.title}" deleted successfully.',
    );
    if (!done) return;
    if (_expanded == cat.slug) setState(() => _expanded = null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = WebsitePerms.of(context, WebsiteSub.services);
    final cats = _categories;
    return Scaffold(
      appBar: AppBar(title: const LiveTitle(Text('Services')), flexibleSpace: const AppBarSkyline()),
      floatingActionButton: perms.canCreate && cats != null && cats.isNotEmpty
          ? FloatingActionButton.extended(
              heroTag: 'website-services-fab',
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Category'),
            )
          : null,
      body: cats == null
          ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
                children: [
                  Text(servicesSubtitle(cats.length), style: AppFonts.panel(size: 13, color: c.textMuted)),
                  const SizedBox(height: 12),
                  if (cats.isEmpty)
                    PanelCard(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          children: [
                            Icon(Icons.inbox_outlined, size: 34, color: c.textSubtle),
                            const SizedBox(height: 8),
                            Text('No service categories yet', style: AppFonts.panel(size: 13.5, color: c.textMuted)),
                            if (perms.canCreate) ...[
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                                onPressed: () => _openForm(),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Add Category'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  for (final cat in cats) ...[
                    _CategoryCard(
                      category: cat,
                      expanded: _expanded == cat.slug,
                      perms: perms,
                      onToggle: () => setState(() => _expanded = _expanded == cat.slug ? null : cat.slug),
                      onEdit: () => _openForm(cat),
                      onDelete: () => _delete(cat),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.expanded,
    required this.perms,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final ServiceCategory category;
  final bool expanded;
  final WebsitePerms perms;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.action.withValues(alpha: c.isDark ? 0.18 : 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(serviceIconData(category.icon), size: 17, color: c.action),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.title.toUpperCase(),
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text('/services/${category.slug}', style: AppFonts.panel(size: 11, color: c.textMuted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: expanded ? 'Collapse' : 'Expand',
                  visualDensity: VisualDensity.compact,
                  onPressed: onToggle,
                  icon: Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.textMuted),
                ),
                if (perms.canUpdate)
                  IconButton(
                    tooltip: 'Edit Category',
                    visualDensity: VisualDensity.compact,
                    onPressed: onEdit,
                    icon: Icon(Icons.edit_outlined, size: 20, color: c.action),
                  ),
                if (perms.canDelete)
                  IconButton(
                    tooltip: 'Delete Category',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
                  ),
              ],
            ),
          ),
          if (expanded)
            Container(
              decoration: BoxDecoration(
                color: c.bgMuted.withValues(alpha: 0.5),
                border: Border(top: BorderSide(color: c.borderSubtle)),
              ),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: _SubServicesPanel(category: category, perms: perms),
            ),
        ],
      ),
    );
  }
}

/// The web's `COe`: "Sub-services (n)", "Add Sub-service" and one row per
/// sub-service (name, variants joined with " · ", Edit / Delete).
class _SubServicesPanel extends StatefulWidget {
  const _SubServicesPanel({required this.category, required this.perms});
  final ServiceCategory category;
  final WebsitePerms perms;

  @override
  State<_SubServicesPanel> createState() => _SubServicesPanelState();
}

class _SubServicesPanelState extends State<_SubServicesPanel> {
  List<ServiceItem> _items = const [];
  bool _loading = true;

  String get _categoryKey => widget.category.id.isNotEmpty ? widget.category.id : widget.category.slug;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final items = await _repo(context).itemsByCategory(_categoryKey);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([ServiceItem? item]) async {
    final saved = await showPanelSheet<bool>(
      context,
      title: item == null ? 'Add Sub-service' : 'Edit',
      builder: (_) => _ItemForm(category: widget.category, item: item, repo: _repo(context)),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(ServiceItem item) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Sub-service',
      message: 'Delete "${item.name}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(
      context,
      () => _repo(context).deleteItem(item.id),
      success: 'Sub-service "${item.name}" deleted successfully.',
    );
    if (done) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'SUB-SERVICES (${_items.length})',
                style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textSubtle),
              ),
            ),
            if (widget.perms.canCreate)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: c.action, visualDensity: VisualDensity.compact),
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Sub-service'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_loading && _items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          )
        else if (_items.isEmpty)
          Text('No sub-services yet for this category.', style: AppFonts.panel(size: 12, color: c.textMuted))
        else
          for (final item in _items) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(
                color: c.bgCard,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        if (item.variants.isNotEmpty)
                          Text(item.variants.join(' · '), style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                      ],
                    ),
                  ),
                  if (widget.perms.canUpdate)
                    IconButton(
                      tooltip: 'Edit',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openForm(item),
                      icon: Icon(Icons.edit_outlined, size: 18, color: c.action),
                    ),
                  if (widget.perms.canDelete)
                    IconButton(
                      tooltip: 'Delete',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _delete(item),
                      icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

/// New / Edit Category: Title, Slug, Icon and Description, then Cancel / Save.
class _CategoryForm extends StatefulWidget {
  const _CategoryForm({required this.repo, this.category});
  final ServicesRepository repo;
  final ServiceCategory? category;

  @override
  State<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<_CategoryForm> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.category?.title ?? '');
  late final _slug = TextEditingController(text: widget.category?.slug ?? '');
  late final _text = TextEditingController(text: widget.category?.description ?? '');
  late String _icon = widget.category?.icon ?? 'package';
  bool _saving = false;

  bool get _create => widget.category == null;

  @override
  void dispose() {
    _title.dispose();
    _slug.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_title.text.trim().isEmpty || _text.text.trim().isEmpty) {
      showSnack(context, 'Please fill in title and description.');
      return;
    }
    setState(() => _saving = true);
    final cat = widget.category;
    final ok = await runAction(
      context,
      () => widget.repo.saveCategory(
        id: cat == null ? null : (cat.id.isNotEmpty ? cat.id : cat.slug),
        title: _title.text,
        slug: _slug.text,
        icon: _icon,
        description: _text.text,
      ),
      success: _create ? 'Service category added successfully!' : 'Service category updated successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final icons = [...serviceIconKeys, if (!serviceIconKeys.contains(_icon)) _icon];
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _title,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. WATERPROOFING'),
            validator: (v) => (v ?? '').isEmpty ? 'Please enter title' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _slug,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: _create ? 'Slug (optional — auto)' : 'Slug',
              hintText: 'e.g. waterproofing',
            ),
          ),
          const SizedBox(height: 12),
          WebDropdownField<String>(
            initialValue: _icon,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Icon', hintText: 'Select an icon'),
            items: [
              for (final k in icons)
                DropdownMenuItem(
                  value: k,
                  child: Row(
                    children: [Icon(serviceIconData(k), size: 18), const SizedBox(width: 10), Text(k)],
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _icon = v ?? _icon),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _text,
            minLines: 3,
            maxLines: 5,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Description *',
              hintText: 'Enter service category description',
              alignLabelWithHint: true,
            ),
            validator: (v) => (v ?? '').isEmpty ? 'Please enter description' : null,
          ),
          const SizedBox(height: 16),
          _SheetButtons(saving: _saving, saveLabel: 'Save', onSave: _save),
        ],
      ),
    );
  }
}

/// Add / edit a sub-service: name and comma-separated variants.
class _ItemForm extends StatefulWidget {
  const _ItemForm({required this.category, required this.repo, this.item});
  final ServiceCategory category;
  final ServicesRepository repo;
  final ServiceItem? item;

  @override
  State<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<_ItemForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _variants = TextEditingController(text: (widget.item?.variants ?? const []).join(', '));
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _variants.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Please enter a sub-service name.');
      return;
    }
    setState(() => _saving = true);
    final create = widget.item == null;
    final cat = widget.category;
    final ok = await runAction(
      context,
      () => widget.repo.saveItem(
        id: widget.item?.id,
        categoryId: cat.id,
        categorySlug: cat.slug,
        name: name,
        variants: ServicesRepository.parseVariants(_variants.text),
      ),
      success: create ? 'Sub-service "$name" added successfully!' : 'Sub-service "$name" updated successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Sub-service name'),
            validator: (v) => (v ?? '').isEmpty ? 'Enter name' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _variants,
            decoration: const InputDecoration(hintText: 'Variants, comma separated'),
          ),
          const SizedBox(height: 16),
          _SheetButtons(saving: _saving, saveLabel: widget.item == null ? 'Add' : 'Save', onSave: _save),
        ],
      ),
    );
  }
}

class _SheetButtons extends StatelessWidget {
  const _SheetButtons({required this.saving, required this.saveLabel, required this.onSave});
  final bool saving;
  final String saveLabel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: saving ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
            onPressed: saving ? null : onSave,
            icon: saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.save_outlined, size: 18),
            label: Text(saveLabel),
          ),
        ),
      ],
    );
  }
}
