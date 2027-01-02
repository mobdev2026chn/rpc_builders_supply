import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';

// Shared building blocks for the Website Management screens (home, about,
// services, products, deals, blogs, footer). Everything here is local to the
// module so the other ERP modules are not affected.

/// Module key used by the web panel (`website-management`).
const kWebsiteModule = 'website-management';

/// Submodule keys from `data/erpModules.js` / `permissionUtils.js`.
class WebsiteSub {
  WebsiteSub._();
  static const dashboard = 'website-dashboard';
  static const home = 'website-home';
  static const about = 'website-about';
  static const services = 'website-services';
  static const products = 'website-products';
  static const stages = 'website-stages';
  static const deals = 'website-deals';
  static const blogs = 'website-blogs';
  static const footer = 'website-footer';
}

/// Create / update / delete rights for one website submodule — the same
/// `hasPermission('website-management.<sub>', action)` checks the panel and
/// the backend `requirePermission(...)` middleware use.
class WebsitePerms {
  const WebsitePerms({required this.canCreate, required this.canUpdate, required this.canDelete});

  factory WebsitePerms.of(BuildContext context, String submodule) {
    final p = staffPermissions(context);
    return WebsitePerms(
      canCreate: p.canCreate(kWebsiteModule, submodule),
      canUpdate: p.canUpdate(kWebsiteModule, submodule),
      canDelete: p.canDelete(kWebsiteModule, submodule),
    );
  }

  /// Everything allowed (used by tests and previews).
  static const all = WebsitePerms(canCreate: true, canUpdate: true, canDelete: true);

  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;
}

// ─── Media helpers ───────────────────────────────────────────────────────────

/// URL of a stored media value: a plain string, `{url, key}` or `{secure_url}`.
String mediaUrl(dynamic value) {
  if (value == null) return '';
  if (value is String) return value.trim();
  if (value is Map) {
    final m = asJson(value);
    return str(m, const ['url', 'secure_url', 'location', 'src', 'path']);
  }
  return '';
}

/// URLs of a list of media values (strings or `{url}` objects).
List<String> mediaUrls(dynamic value) {
  if (value is List) return value.map(mediaUrl).where((u) => u.isNotEmpty).toList();
  final single = mediaUrl(value);
  return single.isEmpty ? const [] : [single];
}

/// `{url, key}` references of a list of stored media (what the backend
/// expects back in `existing…` fields).
List<Json> mediaRefs(dynamic value) {
  if (value is! List) return const [];
  final out = <Json>[];
  for (final v in value) {
    final url = mediaUrl(v);
    if (url.isEmpty) continue;
    final key = v is Map ? str(asJson(v), const ['key']) : '';
    out.add({'url': url, if (key.isNotEmpty) 'key': key});
  }
  return out;
}

bool looksLikeVideo(String url) =>
    RegExp(r'\.(mp4|mov|webm|ogg|mkv|m4v)(\?|$)', caseSensitive: false).hasMatch(url);

/// Text of a number for a form field ("12" rather than "12.0").
String numText(num? value) {
  if (value == null) return '';
  if (value % 1 == 0) return value.toInt().toString();
  return value.toString();
}

/// Parses a form field into a number (commas allowed); null when blank.
num? parseNum(String text) {
  final t = text.replaceAll(',', '').trim();
  if (t.isEmpty) return null;
  return num.tryParse(t);
}

// ─── Async list with pull-to-refresh, loading / error / empty states ─────────

/// Loads a list, shows it as cards and refreshes on pull. Keep a
/// `GlobalKey<WebsiteAsyncListState<T>>` to call [WebsiteAsyncListState.reload]
/// after a create / edit / delete.
class WebsiteAsyncList<T> extends StatefulWidget {
  const WebsiteAsyncList({
    super.key,
    required this.load,
    required this.itemBuilder,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage,
    this.header,
    this.searchText,
    this.searchHint = 'Search…',
    this.padding = const EdgeInsets.fromLTRB(14, 8, 14, 96),
    this.separator = 10,
  });

  final Future<List<T>> Function() load;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptyMessage;

  /// Optional widget shown above the items (summary, hint, filters…).
  final Widget Function(BuildContext context, List<T> all, Future<void> Function() reload)? header;

  /// Enables a search box that filters on the returned text.
  final String Function(T item)? searchText;
  final String searchHint;
  final EdgeInsetsGeometry padding;
  final double separator;

  @override
  State<WebsiteAsyncList<T>> createState() => WebsiteAsyncListState<T>();
}

class WebsiteAsyncListState<T> extends State<WebsiteAsyncList<T>> {
  List<T>? _items;
  Object? _error;
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (mounted) setState(() => _loading = true);
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _items = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: reload);
    }
    final search = widget.searchText;
    final q = _query.toLowerCase();
    final visible = search == null || q.isEmpty
        ? items
        : items.where((i) => search(i).toLowerCase().contains(q)).toList();
    final header = widget.header?.call(context, items, reload);
    final children = <Widget>[
      if (search != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PanelSearchField(hint: widget.searchHint, onChanged: (v) => setState(() => _query = v)),
        ),
      ?header,
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: MessageView(
            icon: widget.emptyIcon,
            title: q.isNotEmpty ? 'No matches' : widget.emptyTitle,
            message: q.isNotEmpty ? 'Try a different search.' : widget.emptyMessage,
          ),
        ),
      for (var i = 0; i < visible.length; i++) ...[
        if (i > 0) SizedBox(height: widget.separator),
        widget.itemBuilder(context, visible[i], reload),
      ],
    ];
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: widget.padding,
        children: children,
      ),
    );
  }
}

// ─── Tabs with a per-tab FAB ──────────────────────────────────────────────────

class WebsiteTab {
  const WebsiteTab({required this.label, required this.child, this.icon, this.fabLabel, this.onFab});

  final String label;
  final IconData? icon;
  final Widget child;

  /// When both are set, the tab shows an extended "create" FAB.
  final String? fabLabel;
  final VoidCallback? onFab;
}

/// Scaffold with a scrollable TabBar under the app bar; the FAB follows the
/// selected tab (mirrors the web's antd `Tabs` pages).
class WebsiteTabbedPage extends StatefulWidget {
  const WebsiteTabbedPage({
    super.key,
    required this.title,
    required this.tabs,
    this.actions,
    this.initialIndex = 0,
  });

  final String title;
  final List<WebsiteTab> tabs;
  final List<Widget>? actions;
  final int initialIndex;

  @override
  State<WebsiteTabbedPage> createState() => _WebsiteTabbedPageState();
}

class _WebsiteTabbedPageState extends State<WebsiteTabbedPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: widget.tabs.length,
    vsync: this,
    initialIndex: widget.initialIndex.clamp(0, widget.tabs.length - 1),
  )..addListener(_onTab);

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final current = widget.tabs[_tabs.index];
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(widget.title)),
flexibleSpace: const AppBarSkyline(),
        actions: widget.actions,
        bottom: TabBar(
          controller: _tabs,
          isScrollable: widget.tabs.length > 3,
          tabAlignment: widget.tabs.length > 3 ? TabAlignment.start : null,
          labelColor: c.action,
          indicatorColor: c.action,
          unselectedLabelColor: c.textMuted,
          labelStyle: AppFonts.panel(size: 13.5, weight: FontWeight.w700),
          unselectedLabelStyle: AppFonts.panel(size: 13.5, weight: FontWeight.w500),
          tabs: [
            for (final t in widget.tabs)
              Tab(
                height: 44,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (t.icon != null) ...[Icon(t.icon, size: 17), const SizedBox(width: 6)],
                    Text(t.label),
                  ],
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: current.fabLabel != null && current.onFab != null
          ? FloatingActionButton.extended(
              heroTag: 'website-fab-${_tabs.index}',
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              onPressed: current.onFab,
              icon: const Icon(Icons.add_rounded),
              label: Text(current.fabLabel!),
            )
          : null,
      body: TabBarView(controller: _tabs, children: [for (final t in widget.tabs) t.child]),
    );
  }
}

// ─── Cards ───────────────────────────────────────────────────────────────────

/// One entry of a card's overflow menu.
class CardAction {
  const CardAction(this.label, this.icon, this.onTap, {this.destructive = false});

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;
}

/// Standard list card: thumbnail (or icon), title, subtitle, pills and an
/// overflow menu with the permitted actions.
class WebsiteItemCard extends StatelessWidget {
  const WebsiteItemCard({
    super.key,
    required this.title,
    this.subtitle,
    this.imageUrl,
    this.icon = Icons.article_outlined,
    this.pills = const [],
    this.body,
    this.actions = const [],
    this.onTap,
    this.thumbSize = 58,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final String? imageUrl;
  final IconData icon;
  final List<Widget> pills;
  final Widget? body;
  final List<CardAction> actions;
  final VoidCallback? onTap;
  final double thumbSize;

  /// Replaces the thumbnail entirely when set.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final hasImage = (imageUrl ?? '').isNotEmpty;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ?? WebsiteThumb(url: hasImage ? imageUrl : null, icon: icon, size: thumbSize),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.isEmpty ? 'Untitled' : title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if ((subtitle ?? '').isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.35),
                  ),
                ],
                if (pills.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Wrap(spacing: 6, runSpacing: 6, children: pills),
                ],
                if (body != null) ...[const SizedBox(height: 8), body!],
              ],
            ),
          ),
          if (actions.isNotEmpty) WebsiteActionsMenu(actions: actions) else const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class WebsiteActionsMenu extends StatelessWidget {
  const WebsiteActionsMenu({super.key, required this.actions});
  final List<CardAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PopupMenuButton<int>(
      tooltip: 'Actions',
      icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
      onSelected: (i) => actions[i].onTap(),
      itemBuilder: (_) => [
        for (var i = 0; i < actions.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                Icon(actions[i].icon, size: 19, color: actions[i].destructive ? c.danger : c.textSecondary),
                const SizedBox(width: 10),
                Text(
                  actions[i].label,
                  style: AppFonts.panel(
                    size: 14,
                    color: actions[i].destructive ? c.danger : c.textPrimary,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Rounded square thumbnail for a media URL, with an icon fallback.
class WebsiteThumb extends StatelessWidget {
  const WebsiteThumb({
    super.key,
    this.url,
    this.icon = Icons.image_outlined,
    this.size = 58,
    this.radius = 12,
  });

  final String? url;
  final IconData icon;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final u = url ?? '';
    final video = u.isNotEmpty && looksLikeVideo(u);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.borderSubtle),
      ),
      child: u.isEmpty || video
          ? Icon(video ? Icons.play_circle_outline_rounded : icon, color: c.textMuted, size: size * 0.42)
          : AppNetworkImage(u, fit: BoxFit.cover, placeholderIcon: icon),
    );
  }
}

/// Wide image preview for banners (16:7 by default).
class WebsiteBannerImage extends StatelessWidget {
  const WebsiteBannerImage({
    super.key,
    required this.url,
    this.aspectRatio = 16 / 7,
    this.icon = Icons.image_outlined,
  });
  final String url;
  final double aspectRatio;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: url.isEmpty
            ? Container(
                color: c.bgMuted,
                child: Icon(icon, color: c.textMuted, size: 34),
              )
            : looksLikeVideo(url)
            ? Container(
                color: c.bgMuted,
                child: Icon(Icons.play_circle_outline_rounded, color: c.textMuted, size: 42),
              )
            : AppNetworkImage(url, fit: BoxFit.cover, placeholderIcon: icon),
      ),
    );
  }
}

/// Active / inactive pill.
class ActivePill extends StatelessWidget {
  const ActivePill(this.active, {super.key, this.onLabel = 'Active', this.offLabel = 'Inactive'});
  final bool active;
  final String onLabel;
  final String offLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Pill(active ? onLabel : offLabel, color: active ? c.success : c.textMuted, dense: true);
  }
}

// ─── Forms ───────────────────────────────────────────────────────────────────

/// Full-screen create / edit page: app bar, scrollable form and a pinned
/// save bar that is disabled while saving.
class WebsiteFormPage extends StatelessWidget {
  const WebsiteFormPage({
    super.key,
    required this.title,
    required this.formKey,
    required this.children,
    required this.saving,
    required this.onSubmit,
    this.submitLabel = 'Save',
    this.actions,
  });

  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final bool saving;
  final VoidCallback? onSubmit;
  final String submitLabel;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline(), actions: actions),
      bottomNavigationBar: SubmitBar(label: submitLabel, loading: saving, onPressed: onSubmit),
      body: Form(
        key: formKey,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 28), children: children),
      ),
    );
  }
}

/// One image (existing URL and / or a newly picked file), gallery or camera.
class SingleImageField extends StatelessWidget {
  const SingleImageField({
    super.key,
    required this.label,
    required this.existingUrl,
    required this.picked,
    required this.onPicked,
    this.onRemoveExisting,
    this.imagesOnly = true,
    this.extensions,
  });

  final String label;
  final String existingUrl;
  final PickedUpload? picked;
  final ValueChanged<PickedUpload?> onPicked;

  /// Shown as a remove button on the existing image when set.
  final VoidCallback? onRemoveExisting;
  final bool imagesOnly;
  final List<String>? extensions;

  @override
  Widget build(BuildContext context) {
    return FilePickField(
      label: label,
      multiple: false,
      imagesOnly: imagesOnly,
      extensions: extensions,
      existingUrls: picked == null && existingUrl.isNotEmpty ? [existingUrl] : const [],
      onRemoveExisting: onRemoveExisting == null ? null : (_) => onRemoveExisting!(),
      picked: picked == null ? const [] : [picked!],
      onPicked: (files) => onPicked(files.isEmpty ? null : files.first),
    );
  }
}

/// Small grey helper text under a field or section.
class HintText extends StatelessWidget {
  const HintText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppFonts.panel(size: 12, color: context.panel.textMuted, height: 1.4));
}

/// Asks to confirm a delete, runs it, reports the result and refreshes.
Future<void> confirmAndDelete(
  BuildContext context, {
  required String what,
  required String name,
  required Future<void> Function() action,
  Future<void> Function()? onDone,
  String? message,
}) async {
  final ok = await confirmAction(
    context,
    title: 'Delete $what?',
    message:
        message ?? '"${name.isEmpty ? what : name}" will be removed from the website. This cannot be undone.',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  final done = await runAction(context, action, success: '${_cap(what)} deleted');
  if (done) await onDone?.call();
}

String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Validator for URLs / site paths (`/products`, `https://…`).
String? linkValidator(String v) {
  if (v.startsWith('/') || v.startsWith('#')) return null;
  final uri = Uri.tryParse(v);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty) return null;
  if (v.startsWith('mailto:') || v.startsWith('tel:')) return null;
  return 'Enter a full URL (https://…) or a site path (/page)';
}
