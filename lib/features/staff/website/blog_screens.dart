import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../vendors/module_kit.dart' show InlineEmpty;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'blog_api.dart';
import 'website_common.dart';

// Blog management — the live panel's /admin/blogs/{banner,category,blogs}
// page (yN) and /admin/blogs/create|edit/:id (nG). The web's Tiptap editor is
// a plain multi-line field here; unchanged text keeps the stored HTML and new
// text is saved as HTML paragraphs.

/// Shows the API error message, else the web's fallback text.
void _failSnack(BuildContext context, Object error, String fallback) =>
    showSnack(context, error is ApiException && error.message.isNotEmpty ? error.message : fallback);

/// Runs [action]; shows [success] or the error (with the web's [fallback]).
Future<bool> _run(BuildContext context, Future<void> Function() action, String success, String fallback) async {
  try {
    await action();
    if (context.mounted) showSnack(context, success);
    return true;
  } catch (e) {
    if (context.mounted) _failSnack(context, e, fallback);
    return false;
  }
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

// ═══════════════════════════════════════════════════════════════════════════
// Tabs: Banner · Category · Blogs
// ═══════════════════════════════════════════════════════════════════════════

class WebsiteBlogsScreen extends StatefulWidget {
  const WebsiteBlogsScreen({super.key, this.initialTab = 0});

  /// 0 = Banner, 1 = Category, 2 = Blogs (the web's /blogs/:tab).
  final int initialTab;

  @override
  State<WebsiteBlogsScreen> createState() => _WebsiteBlogsScreenState();
}

class _WebsiteBlogsScreenState extends State<WebsiteBlogsScreen> {
  final _pageKey = GlobalKey<AsyncBuilderState<BlogPageData>>();
  late final BlogRepository _repo = BlogRepository(context.read<ApiClient>());

  Future<void> _reload() async => _pageKey.currentState?.reload();

  Future<void> _addCategory(BlogPageData data) async {
    final saved = await _showCategorySheet(context, _repo, newId: nextBlogCategoryId(data.categories));
    if (saved == true) await _reload();
  }

  Future<void> _newBlog() async {
    final created = await context.push<bool>('/staff/website/blogs/new');
    if (created == true) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final perms = WebsitePerms.of(context, WebsiteSub.blogs);
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.blogs,
      title: 'Blog Management',
      child: AsyncBuilder<BlogPageData>(
        key: _pageKey,
        load: _repo.page,
        frame: (child) => Scaffold(
          appBar: AppBar(title: const LiveTitle(Text('Blog Management')), flexibleSpace: const AppBarSkyline()),
          body: child,
        ),
        builder: (context, data, reload) => WebsiteTabbedPage(
          title: 'Blog Management',
          initialIndex: widget.initialTab,
          tabs: [
            WebsiteTab(
              label: 'Banner',
              child: _BannerTab(data: data, repo: _repo, perms: perms, reload: reload),
            ),
            WebsiteTab(
              label: 'Category',
              child: _CategoryTab(data: data, repo: _repo, perms: perms, reload: reload),
              fabLabel: perms.canCreate ? 'Add Category' : null,
              onFab: perms.canCreate ? () => _addCategory(data) : null,
            ),
            WebsiteTab(
              label: 'Blogs',
              child: _BlogsTab(data: data, repo: _repo, perms: perms, reload: reload),
              fabLabel: perms.canCreate ? 'Add New Blog' : null,
              onFab: perms.canCreate ? _newBlog : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Shared pieces ───────────────────────────────────────────────────────────

/// Text field with the web's own "required" message.
class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.requiredMessage,
    this.hint,
    this.maxLines = 1,
    this.enabled = true,
    this.readOnly = false,
    this.onChanged,
    this.prefixText,
    this.suffix,
    this.keyboardType,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String? requiredMessage;
  final String? hint;
  final int maxLines;
  final bool enabled;
  final bool readOnly;
  final ValueChanged<String>? onChanged;
  final String? prefixText;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final String? Function(String value)? validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      readOnly: readOnly,
      maxLines: maxLines,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: requiredMessage == null ? label : '$label *',
        hintText: hint,
        alignLabelWithHint: maxLines > 1,
        prefixText: prefixText,
        suffixIcon: suffix,
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (requiredMessage != null && value.isEmpty) return requiredMessage;
        if (value.isEmpty) return null;
        return validator?.call(value);
      },
    );
  }
}

/// Card title with the web's Edit button (Cancel / Save sit at the bottom).
class _CardTitle extends StatelessWidget {
  const _CardTitle({required this.icon, required this.title, this.onEdit});
  final IconData icon;
  final String title;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Icon(icon, size: 19, color: c.action),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
        ),
        if (onEdit != null)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit'),
          ),
      ],
    );
  }
}

class _CancelSaveRow extends StatelessWidget {
  const _CancelSaveRow({required this.saving, required this.onCancel, required this.onSave});
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: saving ? null : onCancel,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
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
            label: const Text('Save'),
          ),
        ),
      ],
    );
  }
}

/// "‹ 1 / 3 ›" pager for the web table's fixed page size.
class _Pager extends StatelessWidget {
  const _Pager({required this.total, required this.page, required this.pageSize, required this.onPage});
  final int total;
  final int page;
  final int pageSize;
  final ValueChanged<int> onPage;

  static int pages(int total, int size) => total <= 0 ? 1 : (total + size - 1) ~/ size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = pages(total, pageSize);
    final p = page.clamp(1, count);
    final start = (p - 1) * pageSize + 1;
    final end = (p * pageSize).clamp(0, total);
    return Row(
      children: [
        Expanded(
          child: Text('$start-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        ),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 1 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text('$p / $count', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < count ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Image from a URL or a `data:` URL (an upload waiting to sync on save).
class _MediaImage extends StatelessWidget {
  const _MediaImage(this.url);
  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      try {
        return Image.memory(base64Decode(url.substring(comma + 1)), fit: BoxFit.cover);
      } catch (_) {
        return Icon(Icons.image_outlined, color: context.panel.textMuted);
      }
    }
    return AppNetworkImage(url, fit: BoxFit.cover);
  }
}

// ─── Banner tab ──────────────────────────────────────────────────────────────

class _BannerTab extends StatelessWidget {
  const _BannerTab({required this.data, required this.repo, required this.perms, required this.reload});
  final BlogPageData data;
  final BlogRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
        children: [_BannerCard(settings: data.settings, repo: repo, canUpdate: perms.canUpdate, onSaved: reload)],
      ),
    );
  }
}

class _BannerCard extends StatefulWidget {
  const _BannerCard({required this.settings, required this.repo, required this.canUpdate, required this.onSaved});
  final BlogSettings settings;
  final BlogRepository repo;
  final bool canUpdate;
  final Future<void> Function() onSaved;

  @override
  State<_BannerCard> createState() => _BannerCardState();
}

class _BannerCardState extends State<_BannerCard> {
  final _formKey = GlobalKey<FormState>();
  final _tag = TextEditingController();
  final _heading = TextEditingController();
  final _sub = TextEditingController();
  final _desc = TextEditingController();
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant _BannerCard old) {
    super.didUpdateWidget(old);
    if (!_editing && old.settings != widget.settings) _reset();
  }

  void _reset() {
    final s = widget.settings;
    _tag.text = s.bannerTagName;
    _heading.text = s.bannerHeading;
    _sub.text = s.bannerSubHeading;
    _desc.text = s.bannerDescription;
  }

  @override
  void dispose() {
    for (final c in [_tag, _heading, _sub, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _edit() {
    _reset();
    setState(() => _editing = true);
  }

  void _cancel() {
    _reset();
    setState(() => _editing = false);
    showSnack(context, 'Banner edits cancelled');
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await _run(
      context,
      () => widget.repo.updateBanner(
        tagName: _tag.text.trim(),
        heading: _heading.text.trim(),
        subHeading: _sub.text.trim(),
        description: _desc.text.trim(),
      ),
      'Banner saved successfully!',
      'Failed to save banner settings',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _editing = false;
    });
    if (ok) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final on = _editing && !_saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelCard(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CardTitle(
                  icon: Icons.image_outlined,
                  title: 'Hero Banner Fields',
                  onEdit: widget.canUpdate && !_editing ? _edit : null,
                ),
                const SizedBox(height: 14),
                _Field(controller: _tag, label: 'Tag Name', hint: 'e.g. Knowledge Centre', enabled: on),
                const SizedBox(height: 12),
                _Field(
                  controller: _heading,
                  label: 'Heading',
                  requiredMessage: 'Please enter banner heading',
                  hint: 'e.g. Construction Guides & Builder’s Blog',
                  enabled: on,
                ),
                const SizedBox(height: 12),
                _Field(
                  controller: _sub,
                  label: 'Sub Heading',
                  hint: 'e.g. Material Know-How, Site Practices & Practical Checklists',
                  enabled: on,
                ),
                const SizedBox(height: 12),
                _Field(
                  controller: _desc,
                  label: 'Description',
                  requiredMessage: 'Please enter banner description',
                  hint: 'e.g. Straightforward guides on cement, sand, steel, bricks...',
                  maxLines: 3,
                  enabled: on,
                ),
                const SizedBox(height: 12),
                if (_editing)
                  _CancelSaveRow(saving: _saving, onCancel: _cancel, onSave: _save)
                else if (widget.canUpdate)
                  const HintText('View mode (locked). Tap Edit to modify the banner settings.'),
              ],
            ),
          ),
        ),
        PanelSectionTitle(
          'Live Storefront Hero Preview',
          trailing: Text('Updates live while editing', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([_tag, _heading, _sub, _desc]),
          builder: (context, _) => _BannerPreview(
            tag: _tag.text.isEmpty ? BlogSettings.defaultTagName : _tag.text,
            heading: _heading.text.isEmpty ? BlogSettings.defaultHeading : _heading.text,
            subHeading: _sub.text.isEmpty ? BlogSettings.defaultSubHeading : _sub.text,
            description: _desc.text.isEmpty
                ? 'Straightforward guides on cement, sand, steel, bricks and site planning.'
                : _desc.text,
          ),
        ),
      ],
    );
  }
}

/// The storefront blog hero (dark banner, centred white text).
class _BannerPreview extends StatelessWidget {
  const _BannerPreview({
    required this.tag,
    required this.heading,
    required this.subHeading,
    required this.description,
  });
  final String tag;
  final String heading;
  final String subHeading;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F172A), Color(0xFF163B8A)],
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFEA580C).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFEA580C).withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.menu_book_rounded, size: 13, color: Color(0xFFFDBA74)),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    tag,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: const Color(0xFFFDBA74)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            heading,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: Colors.white, height: 1.2),
          ),
          const SizedBox(height: 8),
          Text(
            subHeading,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: Colors.white70),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 13, color: const Color(0xFFCBD5E1), height: 1.45),
          ),
        ],
      ),
    );
  }
}

// ─── Category tab ────────────────────────────────────────────────────────────

class _CategoryTab extends StatefulWidget {
  const _CategoryTab({required this.data, required this.repo, required this.perms, required this.reload});
  final BlogPageData data;
  final BlogRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;

  @override
  State<_CategoryTab> createState() => _CategoryTabState();
}

class _CategoryTabState extends State<_CategoryTab> {
  static const _pageSize = 6;
  static const _statuses = {'ALL': 'All Status', 'Active': 'Active Only', 'Inactive': 'Inactive Only'};

  String _query = '';
  String _status = 'ALL';
  int _page = 1;

  Future<void> _edit(BlogCategory cat) async {
    final saved = await _showCategorySheet(context, widget.repo, existing: cat);
    if (saved == true) await widget.reload();
  }

  Future<void> _toggle(BlogCategory cat) async {
    final next = cat.isActive ? 'Inactive' : 'Active';
    final ok = await _run(
      context,
      () => widget.repo.setCategoryStatus(cat.id, next),
      'Category set to $next',
      'Failed to update category status',
    );
    if (ok) await widget.reload();
  }

  Future<void> _delete(BlogCategory cat) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Category?',
      message: 'Are you sure you want to remove "${cat.name}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final ok = await _run(
      context,
      () => widget.repo.deleteCategory(cat.id),
      'Category deleted',
      'Failed to delete category',
    );
    if (ok) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = widget.perms;
    final all = widget.data.categories;
    final visible = filterBlogCategories(all, _query, _status);
    final pages = _Pager.pages(visible.length, _pageSize);
    final page = _page.clamp(1, pages);
    final rows = visible.skip((page - 1) * _pageSize).take(_pageSize).toList();

    return RefreshIndicator(
      onRefresh: widget.reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          _CategorySettingsCard(
            settings: widget.data.settings,
            repo: widget.repo,
            canUpdate: perms.canUpdate,
            onSaved: widget.reload,
          ),
          const PanelSectionTitle('Categories', padding: EdgeInsets.fromLTRB(2, 16, 2, 2)),
          const HintText('Manage categories and active status filters for organizing construction articles.'),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search category by name or ID...',
            onChanged: (v) => setState(() {
              _query = v;
              _page = 1;
            }),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final e in _statuses.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _status == e.key,
                  showCheckmark: false,
                  selectedColor: c.actionSoft,
                  onSelected: (_) => setState(() {
                    _status = e.key;
                    _page = 1;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Showing ${visible.length} of ${all.length} categories',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          if (visible.isEmpty) const InlineEmpty('No data'),
          for (final cat in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CategoryCard(
                category: cat,
                blogCount: widget.data.blogsIn(cat.name),
                perms: perms,
                onEdit: () => _edit(cat),
                onToggle: () => _toggle(cat),
                onDelete: () => _delete(cat),
              ),
            ),
          if (visible.length > _pageSize)
            _Pager(
              total: visible.length,
              page: page,
              pageSize: _pageSize,
              onPage: (p) => setState(() => _page = p),
            ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.blogCount,
    required this.perms,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
  });
  final BlogCategory category;
  final int blogCount;
  final WebsitePerms perms;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cat = category;
    return WebsiteItemCard(
      icon: Icons.label_outline_rounded,
      thumbSize: 46,
      title: cat.name,
      onTap: perms.canUpdate ? onEdit : null,
      pills: [
        Pill(cat.id, color: c.info, dense: true),
        Pill('Blogs: $blogCount', color: blogCount > 0 ? c.success : c.textMuted, dense: true),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cat.description.isEmpty ? 'No description provided' : cat.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(
              size: 12.5,
              color: cat.description.isEmpty ? c.textSubtle : c.textMuted,
              height: 1.35,
            ).copyWith(fontStyle: cat.description.isEmpty ? FontStyle.italic : null),
          ),
          Row(
            children: [
              Text(
                cat.isActive ? 'Active' : 'Inactive',
                style: AppFonts.panel(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: cat.isActive ? c.success : c.textMuted,
                ),
              ),
              const Spacer(),
              Switch.adaptive(
                value: cat.isActive,
                activeThumbColor: c.success,
                onChanged: perms.canUpdate ? (_) => onToggle() : null,
              ),
            ],
          ),
        ],
      ),
      actions: [
        if (perms.canUpdate) CardAction('Edit Category', Icons.edit_outlined, onEdit),
        if (perms.canDelete) CardAction('Delete Category', Icons.delete_outline_rounded, onDelete, destructive: true),
      ],
    );
  }
}

class _CategorySettingsCard extends StatefulWidget {
  const _CategorySettingsCard({
    required this.settings,
    required this.repo,
    required this.canUpdate,
    required this.onSaved,
  });
  final BlogSettings settings;
  final BlogRepository repo;
  final bool canUpdate;
  final Future<void> Function() onSaved;

  @override
  State<_CategorySettingsCard> createState() => _CategorySettingsCardState();
}

class _CategorySettingsCardState extends State<_CategorySettingsCard> {
  final _formKey = GlobalKey<FormState>();
  final _tag = TextEditingController();
  final _header = TextEditingController();
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant _CategorySettingsCard old) {
    super.didUpdateWidget(old);
    if (!_editing && old.settings != widget.settings) _reset();
  }

  void _reset() {
    _tag.text = widget.settings.categoryTagName;
    _header.text = widget.settings.categoryMainHeader;
  }

  @override
  void dispose() {
    _tag.dispose();
    _header.dispose();
    super.dispose();
  }

  void _cancel() {
    _reset();
    setState(() => _editing = false);
    showSnack(context, 'Category settings edits cancelled');
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await _run(
      context,
      () => widget.repo.updateCategorySettings(tagName: _tag.text.trim(), mainHeader: _header.text.trim()),
      'Category settings saved successfully!',
      'Failed to save category settings',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _editing = false;
    });
    if (ok) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final on = _editing && !_saving;
    return PanelCard(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CardTitle(
              icon: Icons.sell_outlined,
              title: 'Category Settings',
              onEdit: widget.canUpdate && !_editing
                  ? () {
                      _reset();
                      setState(() => _editing = true);
                    }
                  : null,
            ),
            const SizedBox(height: 14),
            _Field(
              controller: _tag,
              label: 'Tag Name',
              requiredMessage: 'Please enter eyebrow title',
              hint: 'e.g. KNOWLEDGE TOPICS',
              enabled: on,
            ),
            const SizedBox(height: 12),
            _Field(
              controller: _header,
              label: 'Main Header',
              requiredMessage: 'Please enter main header',
              hint: 'e.g. Browse Construction & Building Guides by Category',
              maxLines: 2,
              enabled: on,
            ),
            if (_editing) ...[
              const SizedBox(height: 12),
              _CancelSaveRow(saving: _saving, onCancel: _cancel, onSave: _save),
            ],
          ],
        ),
      ),
    );
  }
}

/// Add / edit category sheet (the web's "Add New Category" / "Edit Category"
/// modal). [newId] is the generated `CAT-00n` for a new category.
Future<bool?> _showCategorySheet(
  BuildContext context,
  BlogRepository repo, {
  BlogCategory? existing,
  String? newId,
}) {
  return showPanelSheet<bool>(
    context,
    title: existing == null ? 'Add New Category' : 'Edit Category',
    builder: (ctx) => _CategoryForm(repo: repo, existing: existing, newId: newId),
  );
}

class _CategoryForm extends StatefulWidget {
  const _CategoryForm({required this.repo, this.existing, this.newId});
  final BlogRepository repo;
  final BlogCategory? existing;
  final String? newId;

  @override
  State<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<_CategoryForm> {
  final _formKey = GlobalKey<FormState>();
  late final _id = TextEditingController(text: widget.existing?.id ?? widget.newId ?? '');
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _desc = TextEditingController(text: widget.existing?.description ?? '');
  late String _status = widget.existing?.status ?? 'Active';
  bool _saving = false;

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final name = _name.text.trim();
    final editing = widget.existing != null;
    final ok = await _run(
      context,
      () => widget.repo.saveCategory(
        id: widget.existing?.id,
        newId: widget.newId,
        name: name,
        description: _desc.text,
        status: _status,
      ),
      editing ? 'Category "$name" updated successfully' : 'Category "$name" created successfully',
      'Failed to save category',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final editing = widget.existing != null;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Field(controller: _id, label: 'Category ID (Auto-generated)', readOnly: true, enabled: false),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Status',
            value: _status,
            items: const ['Active', 'Inactive'],
            onChanged: (v) => setState(() => _status = v ?? 'Active'),
          ),
          const SizedBox(height: 12),
          _Field(
            controller: _name,
            label: 'Category Name',
            requiredMessage: 'Please enter category name',
            hint: 'e.g. Steel & TMT, Cement & Concrete',
          ),
          const SizedBox(height: 12),
          _Field(
            controller: _desc,
            label: 'Description (Optional)',
            hint: 'Brief description for this category (optional)...',
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
            ),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? (editing ? 'Updating...' : 'Saving...') : 'Save'),
          ),
        ],
      ),
    );
  }
}

// ─── Blogs tab ───────────────────────────────────────────────────────────────

class _BlogsTab extends StatefulWidget {
  const _BlogsTab({required this.data, required this.repo, required this.perms, required this.reload});
  final BlogPageData data;
  final BlogRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;

  @override
  State<_BlogsTab> createState() => _BlogsTabState();
}

class _BlogsTabState extends State<_BlogsTab> {
  String _query = '';
  String _category = 'ALL';

  Future<void> _edit(BlogPost blog) async {
    final changed = await context.push<bool>('/staff/website/blogs/${Uri.encodeComponent(blog.id)}');
    if (changed == true) await widget.reload();
  }

  Future<void> _preview(BlogPost blog) =>
      _showBlogPreview(context, blog, onEdit: widget.perms.canUpdate ? () => _edit(blog) : null);

  Future<void> _delete(BlogPost blog) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Blog?',
      message: 'Are you sure you want to remove this blog card?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final ok = await _run(
      context,
      () => widget.repo.deleteBlog(blog.id),
      'Blog deleted successfully',
      'Failed to delete blog',
    );
    if (ok) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = widget.perms;
    final data = widget.data;
    final heroId = data.hero?.id;
    final visible = filterBlogs(data.blogs, _query, _category);

    return RefreshIndicator(
      onRefresh: widget.reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          _HeroCard(
            data: data,
            repo: widget.repo,
            canUpdate: perms.canUpdate,
            onSaved: widget.reload,
            onPreview: _preview,
          ),
          PanelSectionTitle(
            'All Blog Cards Catalog (${data.blogs.length})',
            padding: const EdgeInsets.fromLTRB(2, 16, 2, 2),
          ),
          const HintText('Publish and manage construction guides, tips, and site procedures.'),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search blogs by heading, category, slug or ID...',
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final cat in ['ALL', ...data.categories.map((e) => e.name)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(cat == 'ALL' ? 'All Categories' : cat),
                      selected: _category == cat,
                      showCheckmark: false,
                      selectedColor: c.actionSoft,
                      onSelected: (_) => setState(() => _category = cat),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Showing ${visible.length} of ${data.blogs.length} articles',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          if (visible.isEmpty) const InlineEmpty('No data'),
          for (final blog in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: WebsiteItemCard(
                imageUrl: blog.image,
                icon: Icons.article_outlined,
                title: blog.heading,
                subtitle: blog.path,
                onTap: () => _preview(blog),
                pills: [
                  Pill(blog.category, color: c.action, dense: true),
                  Pill(blog.id, color: c.info, dense: true),
                  if (blog.id == heroId) Pill('★ Hero Article', color: c.action, dense: true),
                  Pill(_plural(blog.images.length, 'image'), color: c.textMuted, dense: true),
                  if (blog.videos.isNotEmpty)
                    Pill(_plural(blog.videos.length, 'video'), color: c.textMuted, dense: true),
                  Pill('${numText(blog.readingTime)} min read', color: c.textMuted, dense: true),
                ],
                body: Text(
                  blogExcerpt(blog.description, 140),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.4),
                ),
                actions: [
                  CardAction('Preview Article', Icons.visibility_outlined, () => _preview(blog)),
                  if (perms.canUpdate) CardAction('Edit Blog', Icons.edit_outlined, () => _edit(blog)),
                  if (perms.canDelete)
                    CardAction('Delete Blog', Icons.delete_outline_rounded, () => _delete(blog), destructive: true),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "Blog Hero Featured Article": the selected article (activeHeroBlogId),
/// changed with Edit → choose → Save (PUT /blogs/hero/:id, `none` to clear).
class _HeroCard extends StatefulWidget {
  const _HeroCard({
    required this.data,
    required this.repo,
    required this.canUpdate,
    required this.onSaved,
    required this.onPreview,
  });
  final BlogPageData data;
  final BlogRepository repo;
  final bool canUpdate;
  final Future<void> Function() onSaved;
  final Future<void> Function(BlogPost blog) onPreview;

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  bool _editing = false;
  bool _saving = false;
  String? _pending;

  String? get _current => widget.data.hero?.id;

  static const _heroHint = 'Choose an existing blog to feature as storefront hero...';

  String _heroLabel(String id) {
    if (id == 'none') return '-- None (Do not show featured hero guide) --';
    final b = _find(id);
    return b == null ? id : '[${b.id}] ${b.heading} — (${b.category})';
  }

  BlogPost? _find(String? key) {
    if (key == null || key == 'none' || key == 'null') return null;
    for (final b in widget.data.blogs) {
      if (b.id == key || b.mongoId == key || b.slug == key) return b;
    }
    return null;
  }

  void _cancel() {
    setState(() {
      _pending = _current;
      _editing = false;
    });
    showSnack(context, 'Hero blog selection cancelled');
  }

  Future<void> _save() async {
    final id = _pending != null && _pending != 'none' ? _pending! : 'none';
    setState(() => _saving = true);
    final ok = await _run(
      context,
      () => widget.repo.setHero(id),
      id == 'none' ? 'Featured hero guide removed from website' : 'Hero blog updated successfully!',
      'Failed to update hero blog',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _editing = false;
    });
    if (ok) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final selected = _editing ? _pending : _current;
    final shown = _find(selected);
    final blogs = widget.data.blogs;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(
            icon: Icons.star_outline_rounded,
            title: 'Blog Hero Featured Article',
            onEdit: widget.canUpdate && !_editing
                ? () => setState(() {
                    _pending = _current;
                    _editing = true;
                  })
                : null,
          ),
          const SizedBox(height: 12),
          const HintText('Select existing blog: choose which article to feature as the storefront hero guide.'),
          const SizedBox(height: 8),
          if (_editing)
            PanelDropdown<String>(
              key: ValueKey('hero-$selected'),
              label: 'Featured article',
              value: selected,
              hint: _heroHint,
              items: ['none', for (final b in blogs) b.id],
              itemLabel: _heroLabel,
              onChanged: _saving ? null : (v) => setState(() => _pending = v),
            )
          else
            // Locked: a disabled dropdown would show its hint, not the value.
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Featured article', enabled: false),
              child: Text(
                shown == null ? _heroHint : _heroLabel(shown.id),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 14, color: shown == null ? c.textMuted : c.textSecondary),
              ),
            ),
          const SizedBox(height: 12),
          if (shown != null)
            _HeroPreview(blog: shown, onPreview: () => widget.onPreview(shown))
          else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.bgMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Column(
                children: [
                  Icon(Icons.star_border_rounded, color: c.textSubtle, size: 30),
                  const SizedBox(height: 6),
                  Text(
                    'No article selected as hero guide',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'The storefront website will not display a featured hero guide section. Tap “Edit” above if '
                    'you wish to choose and feature an article.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.4),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          if (_editing)
            _CancelSaveRow(saving: _saving, onCancel: _cancel, onSave: _save)
          else if (widget.canUpdate)
            const HintText('Hero selection is locked. Tap Edit to choose a different blog.'),
        ],
      ),
    );
  }
}

class _HeroPreview extends StatelessWidget {
  const _HeroPreview({required this.blog, required this.onPreview});
  final BlogPost blog;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WebsiteBannerImage(url: blog.image, aspectRatio: 16 / 9, icon: Icons.article_outlined),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Pill(blog.category, color: c.action, dense: true),
            Pill('ID: ${blog.id}', color: c.info, dense: true),
            Pill('${numText(blog.readingTime)} mins read', color: c.textMuted, dense: true),
            Pill('★ Active Storefront Hero', color: c.success, dense: true),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          blog.heading,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          blogExcerpt(blog.description, 160),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.4),
        ),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: c.action),
          onPressed: onPreview,
          child: const Text('Preview Full Article'),
        ),
      ],
    );
  }
}

/// The web's "Article Preview" modal: first two photos, tags, heading,
/// attached videos and the article text, with "Edit This Article".
Future<void> _showBlogPreview(BuildContext context, BlogPost blog, {VoidCallback? onEdit}) {
  return showPanelSheet<void>(
    context,
    title: 'Article Preview',
    builder: (ctx) {
      final c = ctx.panel;
      final images = blog.images.take(2).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (images.isNotEmpty) ...[
            Row(
              children: [
                for (var i = 0; i < images.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: WebsiteBannerImage(url: images[i], aspectRatio: 4 / 3)),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(blog.category, color: c.action, dense: true),
              Pill(blog.id, color: c.info, dense: true),
              Pill(blog.path, color: c.textMuted, dense: true),
              Pill('${numText(blog.readingTime)} mins read', color: c.textMuted, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          Text(blog.heading, style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary)),
          if (blog.videos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Attached Video Guides (${blog.videos.length}):',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 6),
            for (final v in blog.videos)
              _VideoTile(
                name: str(v, const ['name']),
                type: str(v, const ['type']),
                onOpen: () => _openVideo(str(v, const ['url'])),
              ),
          ],
          const SizedBox(height: 12),
          Text(
            blogPlainText(blog.description),
            style: AppFonts.panel(size: 13.5, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
              ),
              if (onEdit != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onEdit();
                    },
                    child: const Text('Edit This Article'),
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    },
  );
}

Future<void> _openVideo(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Video entry (file upload or link); played outside the app.
class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.name, required this.type, this.onRemove, this.onOpen});
  final String name;
  final String type;
  final VoidCallback? onRemove;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderSubtle),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          child: Row(
            children: [
              Icon(Icons.play_circle_outline_rounded, color: c.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
              Pill(type == 'url' ? 'Link' : 'File', color: c.info, dense: true),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Delete Video',
                  onPressed: onRemove,
                  icon: Icon(Icons.close_rounded, size: 20, color: c.danger),
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Create / edit blog (/admin/blogs/create, /admin/blogs/edit/:id)
// ═══════════════════════════════════════════════════════════════════════════

class _BlogFormData {
  _BlogFormData(this.categories, this.blog, this.blogs);
  final List<BlogCategory> categories;
  final BlogPost? blog;

  /// All articles (create only: the next BLOG-00n id).
  final List<BlogPost> blogs;
}

class BlogFormScreen extends StatelessWidget {
  const BlogFormScreen({super.key, this.blogId});

  /// Blog id (`BLOG-001`), slug or Mongo id; null to create.
  final String? blogId;

  @override
  Widget build(BuildContext context) {
    final editing = blogId != null && blogId!.isNotEmpty;
    final title = editing ? 'Edit Blog' : 'Create Blog';
    final perms = WebsitePerms.of(context, WebsiteSub.blogs);
    final allowed = editing ? perms.canUpdate : perms.canCreate;
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.blogs,
      title: title,
      child: !allowed
          ? Scaffold(
              appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
              body: MessageView(
                icon: Icons.lock_outline_rounded,
                title: 'Not allowed',
                message: editing ? 'Your role cannot edit blogs.' : 'Your role cannot create blogs.',
              ),
            )
          : Builder(
              builder: (context) {
                final repo = BlogRepository(context.read<ApiClient>());
                return AsyncBuilder<_BlogFormData>(
                  load: () async {
                    final r = await Future.wait<Object>([
                      repo.categories(),
                      if (editing) repo.blog(blogId!) else repo.blogs(),
                    ]);
                    final cats = r[0] as List<BlogCategory>;
                    return editing
                        ? _BlogFormData(cats, r[1] as BlogPost, const [])
                        : _BlogFormData(cats, null, r[1] as List<BlogPost>);
                  },
                  frame: (child) => Scaffold(
                    appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
                    body: child,
                  ),
                  builder: (context, data, _) => _BlogForm(repo: repo, data: data, title: title),
                );
              },
            ),
    );
  }
}

class _BlogForm extends StatefulWidget {
  const _BlogForm({required this.repo, required this.data, required this.title});
  final BlogRepository repo;
  final _BlogFormData data;
  final String title;

  @override
  State<_BlogForm> createState() => _BlogFormState();
}

class _BlogFormState extends State<_BlogForm> {
  /// multer's per-file limit on the backend.
  static const _maxFileBytes = 50 * 1024 * 1024;

  final _formKey = GlobalKey<FormState>();
  late final BlogPost? _blog = widget.data.blog;
  late final String _blogId = _blog?.id ?? nextBlogId(widget.data.blogs);
  late final _id = TextEditingController(text: _blogId);
  late final _heading = TextEditingController(text: _blog?.heading ?? '');
  late final _slug = TextEditingController(text: _initialSlug(_blog));
  late final _readingTime = TextEditingController(text: numText(_initialReadingTime(_blog)));

  /// Stored (or the web's default) HTML; unchanged text keeps it as-is.
  late final String _originalHtml = _blog?.description ?? kNewBlogDescription;
  late final String _originalPlain = blogPlainText(_originalHtml);
  late final _content = TextEditingController(text: _originalPlain);

  late bool _slugTouched = _blog != null;
  late String _category = _initialCategory();
  late final List<String> _images = [...?_blog?.images];
  late final List<Json> _videos = [...?_blog?.videos];
  int _uploadingPhotos = 0;
  bool _uploadingVideo = false;
  bool _saving = false;

  /// `slug || fN(heading || id)` when editing; empty for a new article.
  static String _initialSlug(BlogPost? b) {
    if (b == null) return '';
    if (b.slug.isNotEmpty) return b.slug;
    return blogSlugify(b.heading.isNotEmpty ? b.heading : b.id);
  }

  /// `readingTime || 5`.
  static num _initialReadingTime(BlogPost? b) => b == null || b.readingTime == 0 ? 5 : b.readingTime;

  String _initialCategory() {
    final cats = widget.data.categories;
    final current = _blog?.category ?? '';
    if (_blog != null) return current.isNotEmpty ? current : (cats.isEmpty ? kDefaultBlogCategory : cats.first.name);
    for (final c in cats) {
      if (c.status == 'Active') return c.name;
    }
    return cats.isEmpty ? kDefaultBlogCategory : cats.first.name;
  }

  List<String> get _categoryNames {
    final names = widget.data.categories.map((c) => c.name).toList();
    if (_category.isNotEmpty && !names.contains(_category)) names.insert(0, _category);
    return names;
  }

  String _categoryLabel(String name) {
    for (final c in widget.data.categories) {
      if (c.name == name && c.status == 'Inactive') return '$name (Inactive)';
    }
    return name;
  }

  @override
  void dispose() {
    for (final c in [_id, _heading, _slug, _readingTime, _content]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onHeading(String v) {
    if (!_slugTouched) _slug.text = blogSlugify(v);
  }

  Future<bool> _tooLarge(PickedUpload f) async {
    if (await f.length() <= _maxFileBytes) return false;
    if (mounted) showSnack(context, '"${f.name}" is larger than 50 MB.');
    return true;
  }

  /// Uploads each photo to S3 (POST /blogs/upload-media); on failure keeps it
  /// as a data URL the backend uploads on save — the web's flow.
  Future<void> _addPhotos({bool camera = false}) async {
    List<PickedUpload> files;
    try {
      files = await pickImages(multiple: !camera, camera: camera);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
      return;
    }
    for (final f in files) {
      if (!mounted || await _tooLarge(f)) continue;
      setState(() => _uploadingPhotos++);
      try {
        final url = await widget.repo.uploadMedia(f);
        if (!mounted) return;
        setState(() => _images.add(url));
        showSnack(context, 'Photo "${f.name}" uploaded to S3 successfully!');
      } catch (e) {
        try {
          final data = await blogDataUrl(f);
          if (!mounted) return;
          setState(() => _images.add(data));
          showSnack(context, 'Photo attached; will sync to S3 on save');
        } catch (_) {
          if (mounted) _failSnack(context, e, 'Failed to upload image "${f.name}"');
        }
      } finally {
        if (mounted) setState(() => _uploadingPhotos--);
      }
    }
  }

  Future<void> _uploadVideo() async {
    List<PickedUpload> files;
    try {
      files = await pickDocuments(extensions: const ['mp4', 'webm', 'mov', 'ogg', 'mkv']);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    final f = files.first;
    if (await _tooLarge(f)) return;
    setState(() => _uploadingVideo = true);
    Json entry(String url) => {
      'id': 'VID-${DateTime.now().millisecondsSinceEpoch}',
      'name': f.name,
      'url': url,
      'type': 'file',
    };
    try {
      final url = await widget.repo.uploadMedia(f);
      if (!mounted) return;
      setState(() => _videos.add(entry(url)));
      showSnack(context, 'Video "${f.name}" uploaded to S3 successfully!');
    } catch (e) {
      try {
        final data = await blogDataUrl(f);
        if (!mounted) return;
        setState(() => _videos.add(entry(data)));
        showSnack(context, 'Video attached; will sync to S3 on save');
      } catch (_) {
        if (mounted) _failSnack(context, e, 'Failed to upload video "${f.name}"');
      }
    } finally {
      if (mounted) setState(() => _uploadingVideo = false);
    }
  }

  Future<void> _addVideoLink() async {
    final link = await showPanelSheet<Json>(
      context,
      title: 'Add Video URL',
      builder: (ctx) => _VideoLinkForm(count: _videos.length),
    );
    if (link == null || !mounted) return;
    setState(() => _videos.add(link));
    showSnack(context, 'Video link added to article');
  }

  void _removeVideo(Json v) {
    setState(() => _videos.remove(v));
    showSnack(context, 'Video removed from article');
  }

  Future<void> _save() async {
    if (_uploadingPhotos > 0 || _uploadingVideo) {
      showSnack(context, 'Please wait for the uploads to finish');
      return;
    }
    if (!_formKey.currentState!.validate()) {
      showSnack(context, 'Please complete all required fields');
      return;
    }
    final text = _content.text.trim();
    final description = text == _originalPlain.trim() ? _originalHtml : blogTextToHtml(text);
    if (description.trim().isEmpty || description == '<p></p>') {
      showSnack(context, 'Please provide article content in the description editor');
      return;
    }
    final heading = _heading.text.trim();
    final input = BlogInput(
      heading: heading,
      slug: _slug.text.trim(),
      category: _category,
      readingTime: num.tryParse(_readingTime.text.trim()) ?? 5,
      description: description,
      images: _images,
      videos: _videos,
    );
    setState(() => _saving = true);
    try {
      await widget.repo.saveBlog(id: _blog?.id, newId: _blogId, input: input);
      if (!mounted) return;
      showSnack(
        context,
        _blog == null ? 'Blog "$heading" created successfully!' : 'Blog "$heading" updated successfully!',
      );
      context.pop(true);
    } catch (e) {
      if (mounted) _failSnack(context, e, 'Failed to save blog article');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final editing = _blog != null;
    return WebsiteFormPage(
      title: widget.title,
      formKey: _formKey,
      saving: _saving,
      onSubmit: _save,
      submitLabel: 'Save',
      children: [
        PanelCard(
          margin: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    editing ? 'Edit Blog Article — $_blogId' : 'Add New Blog Card',
                    style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                  Pill(editing ? 'Editing' : 'New Article', color: editing ? c.info : c.success, dense: true),
                ],
              ),
              const SizedBox(height: 4),
              const HintText(
                'Publish construction guides with multiple photos, video demonstrations, SEO slug, and rich '
                'formatting.',
              ),
            ],
          ),
        ),
        FormSection(
          title: 'Blog Card Details & Meta',
          icon: Icons.sell_outlined,
          children: [
            _Field(controller: _id, label: 'Blog ID', readOnly: true, enabled: false),
            PanelDropdown<String>(
              label: 'Category',
              required: true,
              value: _category,
              items: _categoryNames,
              itemLabel: _categoryLabel,
              hint: 'Choose category',
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            _Field(
              controller: _readingTime,
              label: 'Time (mins)',
              requiredMessage: 'Time is required',
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = num.tryParse(v);
                return n == null || n < 1 || n > 120 ? 'Enter 1 to 120 minutes' : null;
              },
            ),
            _Field(
              controller: _heading,
              label: 'Heading',
              requiredMessage: 'Please enter blog heading / title',
              hint: 'e.g. Reinforcement Checklist: 9 Things to Verify Before Every Concrete Pour',
              maxLines: 2,
              onChanged: _onHeading,
            ),
            _Field(
              controller: _slug,
              label: 'Slug',
              requiredMessage: 'Slug is required',
              prefixText: '/blogs/',
              hint: 'e.g. reinforcement-checklist-9-things-to-verify',
              onChanged: (_) => _slugTouched = true,
              suffix: IconButton(
                tooltip: 'Regenerate slug from current heading',
                icon: Icon(Icons.refresh_rounded, size: 20, color: c.action),
                onPressed: () {
                  _slug.text = blogSlugify(_heading.text);
                  _slugTouched = false;
                  showSnack(context, 'Slug re-generated from heading');
                },
              ),
            ),
          ],
        ),
        FormSection(
          title: 'Media Assets (Multiple Images & Videos)',
          icon: Icons.perm_media_outlined,
          children: [
            _MediaHeading(
              title: 'Images',
              hint: 'Upload high-resolution job-site photos, material samples, and diagram captures.',
              count: _plural(_images.length, 'image'),
            ),
            if (_images.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _images.length; i++)
                    _PhotoTile(
                      url: _images[i],
                      cover: i == 0,
                      onDelete: _saving ? null : () => setState(() => _images.removeAt(i)),
                    ),
                ],
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _addPhotos(),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: const Text('Add Photos'),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _addPhotos(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Camera'),
                ),
                if (_uploadingPhotos > 0) _Uploading('Uploading...'),
              ],
            ),
            const Divider(height: 8),
            _MediaHeading(
              title: 'Videos & Video Links',
              hint: 'Attach site walkthrough clips, material testing recordings, or YouTube / streaming links.',
              count: _plural(_videos.length, 'video'),
            ),
            if (_videos.isEmpty)
              const HintText('No videos attached yet. Upload a video file or paste an external video link below.'),
            for (final v in [..._videos])
              _VideoTile(
                name: str(v, const ['name']),
                type: str(v, const ['type']),
                onOpen: () => _openVideo(str(v, const ['url'])),
                onRemove: _saving ? null : () => _removeVideo(v),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving || _uploadingVideo ? null : _uploadVideo,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(_uploadingVideo ? 'Uploading Video to S3...' : 'Upload Video File (MP4, WebM)'),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _addVideoLink,
                  icon: const Icon(Icons.add_link_rounded, size: 18),
                  label: const Text('Add Video URL'),
                ),
              ],
            ),
          ],
        ),
        FormSection(
          title: 'Description with Text Editor',
          icon: Icons.notes_rounded,
          children: [
            PanelTextField(
              controller: _content,
              label: 'Description',
              maxLines: 14,
              hint: 'Write the article. Leave a blank line between paragraphs.',
            ),
            const HintText(
              'The web editor adds headings, checklists and quotes. Leave the text unchanged to keep that '
              'formatting; edited text is saved as plain paragraphs.',
            ),
          ],
        ),
      ],
    );
  }
}

class _MediaHeading extends StatelessWidget {
  const _MediaHeading({required this.title, required this.hint, required this.count});
  final String title;
  final String hint;
  final String count;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Pill(count, color: c.action, dense: true),
          ],
        ),
        const SizedBox(height: 3),
        HintText(hint),
      ],
    );
  }
}

class _Uploading extends StatelessWidget {
  const _Uploading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 8),
        Text(text, style: AppFonts.panel(size: 12.5, color: context.panel.textMuted)),
      ],
    );
  }
}

/// Photo thumbnail with the web's "Cover" badge on the first image.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.url, required this.cover, this.onDelete});
  final String url;
  final bool cover;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(color: c.bgMuted, child: _MediaImage(url)),
            ),
          ),
          if (cover)
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('Cover', style: AppFonts.panel(size: 9.5, weight: FontWeight.w600, color: Colors.white)),
              ),
            ),
          if (onDelete != null)
            Positioned(
              right: 2,
              top: 2,
              child: InkWell(
                onTap: onDelete,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: c.danger, shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VideoLinkForm extends StatefulWidget {
  const _VideoLinkForm({required this.count});
  final int count;

  @override
  State<_VideoLinkForm> createState() => _VideoLinkFormState();
}

class _VideoLinkFormState extends State<_VideoLinkForm> {
  final _name = TextEditingController();
  final _url = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _attach() {
    final url = _url.text.trim();
    if (url.isEmpty) {
      showSnack(context, 'Please enter a valid video link (e.g. MP4 or YouTube stream)');
      return;
    }
    final name = _name.text.trim();
    Navigator.of(context).pop(<String, dynamic>{
      'id': 'VID-${DateTime.now().millisecondsSinceEpoch}',
      'name': name.isEmpty ? 'Online Video ${widget.count + 1}' : name,
      'url': url,
      'type': 'url',
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Field(controller: _name, label: 'Video title / caption...'),
        const SizedBox(height: 12),
        _Field(
          controller: _url,
          label: 'Video link',
          hint: 'https://example.com/video.mp4 or YouTube link',
          keyboardType: TextInputType.url,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                onPressed: _attach,
                child: const Text('Attach Video'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
