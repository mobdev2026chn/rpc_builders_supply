import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'footer_api.dart';
import 'website_common.dart';

// Footer Management — the live panel's /admin/footer page: Quick Links, Office
// Locations (Reach Us), Social Media Links, Brand & Identity, Delivery Graphic &
// Bottom Bar and Live Preview tabs, with Refresh and Reset to Default.

/// Rows per page of the web's footer tables (`pageSize: 8, hideOnSinglePage`).
const kFooterPageSize = 8;

// antd tag colours used by the web tables.
const _blue = Color(0xFF1677FF);
const _cyan = Color(0xFF13C2C2);
const _gold = Color(0xFFFAAD14);
const _orange = Color(0xFFFB923C);

/// Platform tag colours of the Social Media Links table.
const footerPlatformColors = <String, Color>{
  'instagram': Color(0xFFEB2F96),
  'facebook': _blue,
  'twitter': _cyan,
  'linkedin': Color(0xFF2F54EB),
  'youtube': Color(0xFFF5222D),
  'whatsapp': Color(0xFF52C41A),
};

class WebsiteFooterScreen extends StatefulWidget {
  const WebsiteFooterScreen({super.key});

  @override
  State<WebsiteFooterScreen> createState() => _WebsiteFooterScreenState();
}

class _WebsiteFooterScreenState extends State<WebsiteFooterScreen> {
  final _key = GlobalKey<AsyncBuilderState<FooterData>>();
  late final FooterRepository _repo = FooterRepository(context.read<ApiClient>());

  Future<void> _reload() async => _key.currentState?.reload();

  Future<void> _reset() async {
    final ok = await confirmAction(
      context,
      title: 'Reset Footer to Defaults?',
      message: 'This will restore all default quick links, office addresses, and brand settings. Are you sure?',
      confirmLabel: 'Yes, Reset',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(context, _repo.reset, success: 'Footer content reset to default state');
    if (done) await _reload();
  }

  Future<void> _openSheet(String title, Widget form) async {
    final saved = await showPanelSheet<bool>(context, title: title, builder: (_) => form);
    if (saved == true) await _reload();
  }

  /// Tab label with the web's count badge (hidden at zero).
  static String _counted(String label, int n) => n > 0 ? '$label · $n' : label;

  @override
  Widget build(BuildContext context) {
    final perms = WebsitePerms.of(context, WebsiteSub.footer);
    const title = 'Footer Management';
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.footer,
      title: title,
      child: AsyncBuilder<FooterData>(
        key: _key,
        load: _repo.footer,
        frame: (child) => Scaffold(
          appBar: AppBar(title: const LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
          body: child,
        ),
        builder: (context, data, reload) {
          final links = data.quickLinks;
          final offices = data.officeLocations;
          final socials = data.socialLinks;
          return WebsiteTabbedPage(
            title: title,
            actions: [
              IconButton(tooltip: 'Refresh', onPressed: reload, icon: const Icon(Icons.refresh_rounded)),
              if (perms.canDelete)
                IconButton(
                  tooltip: 'Reset to Default',
                  onPressed: _reset,
                  icon: const Icon(Icons.settings_backup_restore_rounded),
                ),
            ],
            tabs: [
              WebsiteTab(
                label: _counted('Quick Links', links.length),
                icon: Icons.link_rounded,
                fabLabel: perms.canCreate ? 'Add Quick Link' : null,
                onFab: perms.canCreate
                    ? () => _openSheet('Add New Quick Link', _QuickLinkForm(repo: _repo, nextOrder: links.length))
                    : null,
                child: _QuickLinksTab(links: links, repo: _repo, perms: perms, reload: reload, open: _openSheet),
              ),
              WebsiteTab(
                label: _counted('Office Locations (Reach Us)', offices.length),
                icon: Icons.location_on_outlined,
                fabLabel: perms.canCreate ? 'Add Office Location' : null,
                onFab: perms.canCreate
                    ? () => _openSheet('Add New Office Location', _OfficeForm(repo: _repo, nextOrder: offices.length))
                    : null,
                child: _OfficesTab(offices: offices, repo: _repo, perms: perms, reload: reload, open: _openSheet),
              ),
              WebsiteTab(
                label: _counted('Social Media Links', socials.length),
                icon: Icons.share_outlined,
                fabLabel: perms.canCreate ? 'Add Social Link' : null,
                onFab: perms.canCreate
                    ? () => _openSheet('Add New Social Link', _SocialForm(repo: _repo, nextOrder: socials.length))
                    : null,
                child: _SocialTab(socials: socials, repo: _repo, perms: perms, reload: reload, open: _openSheet),
              ),
              WebsiteTab(
                label: 'Brand & Identity',
                icon: Icons.image_outlined,
                child: _KeepAlive(
                  child: _SettingsScroll(
                    reload: reload,
                    child: _BrandForm(
                      key: ValueKey('brand-${data.updatedAt}'),
                      data: data,
                      repo: _repo,
                      canUpdate: perms.canUpdate,
                      onSaved: reload,
                    ),
                  ),
                ),
              ),
              WebsiteTab(
                label: 'Delivery Graphic & Bottom Bar',
                icon: Icons.local_shipping_outlined,
                child: _KeepAlive(
                  child: _SettingsScroll(
                    reload: reload,
                    child: _GraphicBarForm(
                      key: ValueKey('graphic-${data.updatedAt}'),
                      data: data,
                      repo: _repo,
                      canUpdate: perms.canUpdate,
                      onSaved: reload,
                    ),
                  ),
                ),
              ),
              WebsiteTab(
                label: 'Live Preview',
                icon: Icons.visibility_outlined,
                child: _SettingsScroll(
                  reload: reload,
                  child: _LivePreview(data: data, onSync: reload),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

typedef _OpenSheet = Future<void> Function(String title, Widget form);

Future<void> _launch(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || url.isEmpty) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Section title + description shown above each tab's content.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, this.description, {this.trailing});
  final String title;
  final String description;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 3),
                HintText(description),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// Pull-to-refresh list of footer rows, 8 per page like the web table.
class _EntryList extends StatefulWidget {
  const _EntryList({
    required this.reload,
    required this.header,
    required this.count,
    required this.itemBuilder,
  });
  final Future<void> Function() reload;
  final Widget header;
  final int count;
  final Widget Function(int index) itemBuilder;

  @override
  State<_EntryList> createState() => _EntryListState();
}

class _EntryListState extends State<_EntryList> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final total = widget.count;
    final pages = total <= 0 ? 1 : (total + kFooterPageSize - 1) ~/ kFooterPageSize;
    final page = _page.clamp(1, pages);
    final start = (page - 1) * kFooterPageSize;
    final end = (start + kFooterPageSize).clamp(0, total);
    return RefreshIndicator(
      onRefresh: widget.reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          widget.header,
          if (total == 0)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: MessageView(icon: Icons.inbox_outlined, title: 'No data'),
            ),
          for (var i = start; i < end; i++) ...[if (i > start) const SizedBox(height: 10), widget.itemBuilder(i)],
          if (pages > 1) _Pager(page: page, pages: pages, total: total, onPage: (p) => setState(() => _page = p)),
        ],
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({required this.page, required this.pages, required this.total, required this.onPage});
  final int page;
  final int pages;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final start = (page - 1) * kFooterPageSize + 1;
    final end = (page * kFooterPageSize).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Text('$start-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          IconButton(
            tooltip: 'Previous page',
            onPressed: page > 1 ? () => onPage(page - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text('$page / $pages', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
          IconButton(
            tooltip: 'Next page',
            onPressed: page < pages ? () => onPage(page + 1) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _SettingsScroll extends StatelessWidget {
  const _SettingsScroll({required this.reload, required this.child});
  final Future<void> Function() reload;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: reload,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
      children: [child],
    ),
  );
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// The table's Active / Hidden switch (disabled without update permission).
class _StatusSwitch extends StatelessWidget {
  const _StatusSwitch({required this.active, required this.onChanged});
  final bool active;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        SizedBox(
          height: 30,
          child: FittedBox(
            child: Switch.adaptive(value: active, activeThumbColor: c.action, onChanged: onChanged),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          active ? 'Active' : 'Hidden',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: active ? c.success : c.textMuted),
        ),
      ],
    );
  }
}

/// A tappable link line (URL / maps link).
class _LinkText extends StatelessWidget {
  const _LinkText(this.text, {required this.url, this.icon});
  final String text;
  final String url;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _launch(url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 14, color: _orange), const SizedBox(width: 4)],
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: icon == null ? _blue : _orange),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Runs the table switch (PUT with the whole row and the new `isActive`).
Future<void> _toggle(
  BuildContext context,
  Future<void> Function() action,
  String success,
  Future<void> Function() reload,
) async {
  final ok = await runAction(context, action, success: success);
  if (ok) await reload();
}

/// The table's delete popconfirm.
Future<void> _delete(
  BuildContext context, {
  required String title,
  required String message,
  required Future<void> Function() action,
  required String success,
  required Future<void> Function() reload,
}) async {
  final ok = await confirmAction(context, title: title, message: message, confirmLabel: 'Delete', destructive: true);
  if (!ok || !context.mounted) return;
  final done = await runAction(context, action, success: success);
  if (done) await reload();
}

// ─── Quick links ─────────────────────────────────────────────────────────────

class _QuickLinksTab extends StatelessWidget {
  const _QuickLinksTab({
    required this.links,
    required this.repo,
    required this.perms,
    required this.reload,
    required this.open,
  });
  final List<FooterQuickLink> links;
  final FooterRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;
  final _OpenSheet open;

  @override
  Widget build(BuildContext context) {
    void edit(FooterQuickLink l) => open('Edit Quick Link', _QuickLinkForm(repo: repo, existing: l));
    return _EntryList(
      reload: reload,
      header: const _SectionHeader(
        'Navigation & Information Links',
        'Links rendered under the Quick Links column in the public footer.',
      ),
      count: links.length,
      itemBuilder: (i) {
        final l = links[i];
        return WebsiteItemCard(
          icon: Icons.link_rounded,
          thumbSize: 44,
          title: l.label,
          subtitle: l.url,
          onTap: perms.canUpdate ? () => edit(l) : null,
          pills: [
            Pill('Order ${numText(l.order)}', color: _blue, dense: true),
            if (l.openInNewTab) const Pill('New Tab', color: _cyan, dense: true),
          ],
          body: _StatusSwitch(
            active: l.isActive,
            onChanged: perms.canUpdate
                ? (v) => _toggle(
                    context,
                    () => repo.saveQuickLink(l.id, footerToggleBody(l.raw, v)),
                    'Quick link marked as ${v ? 'active' : 'inactive'}',
                    reload,
                  )
                : null,
          ),
          actions: [
            if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => edit(l)),
            if (perms.canDelete)
              CardAction(
                'Delete',
                Icons.delete_outline_rounded,
                () => _delete(
                  context,
                  title: 'Delete Quick Link?',
                  message: 'Are you sure you want to remove "${l.label}"?',
                  action: () => repo.deleteQuickLink(l.id),
                  success: 'Quick link deleted successfully',
                  reload: reload,
                ),
                destructive: true,
              ),
          ],
        );
      },
    );
  }
}

class _QuickLinkForm extends StatefulWidget {
  const _QuickLinkForm({required this.repo, this.existing, this.nextOrder = 0});
  final FooterRepository repo;
  final FooterQuickLink? existing;
  final int nextOrder;

  @override
  State<_QuickLinkForm> createState() => _QuickLinkFormState();
}

class _QuickLinkFormState extends State<_QuickLinkForm> {
  final _formKey = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.existing?.label ?? '');
  late final _url = TextEditingController(text: widget.existing?.url ?? '');
  late final _order = TextEditingController(text: numText(widget.existing?.formOrder ?? widget.nextOrder));
  late bool _newTab = widget.existing?.openInNewTab ?? false;
  late bool _active = widget.existing?.isActive ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_label, _url, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = footerQuickLinkBody(
      label: _label.text.trim(),
      url: _url.text.trim(),
      order: parseNum(_order.text),
      openInNewTab: _newTab,
      isActive: _active,
    );
    final ok = await runAction(
      context,
      () => widget.repo.saveQuickLink(widget.existing?.id, body),
      success: widget.existing == null ? 'Quick link added successfully' : 'Quick link updated successfully',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FooterField(
            controller: _label,
            label: 'Display Label',
            requiredMessage: 'Please enter link label',
            hint: 'e.g. Terms of Service, Careers, Privacy Policy',
          ),
          const SizedBox(height: 12),
          _FooterField(
            controller: _url,
            label: 'Target URL or Path',
            requiredMessage: 'Please enter target URL',
            hint: 'e.g. /about or https://example.com',
            help: 'Can be internal path (/about, /privacy) or external URL (https://...)',
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 12),
          _OrderField(controller: _order),
          PanelSwitchTile(
            label: 'Open in New Tab',
            subtitle: _newTab ? 'Yes' : 'No',
            value: _newTab,
            onChanged: (v) => setState(() => _newTab = v),
          ),
          PanelSwitchTile(
            label: 'Status',
            subtitle: _active ? 'Active (Visible)' : 'Hidden',
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
          const SizedBox(height: 12),
          _SaveButton(label: 'Save Link', saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

// ─── Office locations ────────────────────────────────────────────────────────

class _OfficesTab extends StatelessWidget {
  const _OfficesTab({
    required this.offices,
    required this.repo,
    required this.perms,
    required this.reload,
    required this.open,
  });
  final List<FooterOffice> offices;
  final FooterRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;
  final _OpenSheet open;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    void edit(FooterOffice o) => open('Edit Office Location', _OfficeForm(repo: repo, existing: o));
    return _EntryList(
      reload: reload,
      header: const _SectionHeader(
        'Branches & Reach Us Contacts',
        'Office locations displayed with pulsing map pin icons and Google Maps integration.',
      ),
      count: offices.length,
      itemBuilder: (i) {
        final o = offices[i];
        return WebsiteItemCard(
          icon: Icons.location_on_outlined,
          thumbSize: 44,
          title: o.label,
          subtitle: o.address.isEmpty ? 'No address specified' : o.address,
          onTap: perms.canUpdate ? () => edit(o) : null,
          pills: [
            Pill('Order ${numText(o.order)}', color: _blue, dense: true),
            o.isHeadOffice
                ? const Pill('Head Office', color: _gold, dense: true)
                : Pill('Branch', color: c.textMuted, dense: true),
          ],
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (o.query.isNotEmpty)
                _LinkText('Test Google Maps Link', url: footerMapsUrl(o.query), icon: Icons.public_rounded),
              _StatusSwitch(
                active: o.isActive,
                onChanged: perms.canUpdate
                    ? (v) => _toggle(
                        context,
                        () => repo.saveOfficeLocation(o.id, footerToggleBody(o.raw, v)),
                        'Location marked as ${v ? 'active' : 'inactive'}',
                        reload,
                      )
                    : null,
              ),
            ],
          ),
          actions: [
            if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => edit(o)),
            if (perms.canDelete)
              CardAction(
                'Delete',
                Icons.delete_outline_rounded,
                () => _delete(
                  context,
                  title: 'Delete Office Location?',
                  message: 'Remove "${o.label}" from website footer?',
                  action: () => repo.deleteOfficeLocation(o.id),
                  success: 'Office location deleted successfully',
                  reload: reload,
                ),
                destructive: true,
              ),
          ],
        );
      },
    );
  }
}

class _OfficeForm extends StatefulWidget {
  const _OfficeForm({required this.repo, this.existing, this.nextOrder = 0});
  final FooterRepository repo;
  final FooterOffice? existing;
  final int nextOrder;

  @override
  State<_OfficeForm> createState() => _OfficeFormState();
}

class _OfficeFormState extends State<_OfficeForm> {
  final _formKey = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.existing?.label ?? '');
  late final _address = TextEditingController(text: widget.existing?.address ?? '');
  late final _query = TextEditingController(text: widget.existing?.formQuery ?? '');
  late final _order = TextEditingController(text: numText(widget.existing?.formOrder ?? widget.nextOrder));
  late bool _headOffice = widget.existing?.isHeadOffice ?? false;
  late bool _active = widget.existing?.isActive ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_label, _address, _query, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = footerOfficeBody(
      label: _label.text.trim(),
      address: _address.text.trim(),
      query: _query.text.trim(),
      order: parseNum(_order.text),
      isHeadOffice: _headOffice,
      isActive: _active,
    );
    final ok = await runAction(
      context,
      () => widget.repo.saveOfficeLocation(widget.existing?.id, body),
      success: widget.existing == null ? 'Office location added successfully' : 'Office location updated successfully',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FooterField(
            controller: _label,
            label: 'Branch / City Label',
            requiredMessage: 'Please enter branch label',
            hint: 'e.g. Erode (Head Office), Coimbatore Branch',
          ),
          const SizedBox(height: 12),
          _FooterField(
            controller: _address,
            label: 'Full Physical Address',
            requiredMessage: 'Please enter address',
            hint: 'e.g. RSF NO.114/C, Ashokapuram, M.S.Mangalam Kasbapettai, Erode, Tamil Nadu, India - 638115',
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          _FooterField(
            controller: _query,
            label: 'Google Maps Search Query or Direct URL',
            hint: 'e.g. https://www.google.com/maps/place/... or Coimbatore, Tamil Nadu',
            help:
                'Direct Google Maps URL (e.g. https://www.google.com/maps/place/...) or search query '
                '(defaults to address if blank)',
          ),
          const SizedBox(height: 12),
          _OrderField(controller: _order),
          PanelSwitchTile(
            label: 'Is Head Office',
            subtitle: _headOffice ? 'Head Office' : 'Branch',
            value: _headOffice,
            onChanged: (v) => setState(() => _headOffice = v),
          ),
          PanelSwitchTile(
            label: 'Status',
            subtitle: _active ? 'Active (Visible)' : 'Hidden',
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
          const SizedBox(height: 12),
          _SaveButton(label: 'Save Location', saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

// ─── Social links ────────────────────────────────────────────────────────────

/// The platform's real logo in a 44 px slot, or null for an unknown platform.
Widget? _platformLogo(String platform) => BrandLogo.has(platform)
    ? SizedBox(width: 44, height: 44, child: Center(child: BrandLogo(platform, size: 36)))
    : null;

class _SocialTab extends StatelessWidget {
  const _SocialTab({
    required this.socials,
    required this.repo,
    required this.perms,
    required this.reload,
    required this.open,
  });
  final List<FooterSocial> socials;
  final FooterRepository repo;
  final WebsitePerms perms;
  final Future<void> Function() reload;
  final _OpenSheet open;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    void edit(FooterSocial s) => open('Edit Social Link', _SocialForm(repo: repo, existing: s));
    return _EntryList(
      reload: reload,
      header: const _SectionHeader('Social Media Channels', 'Icons rendered directly under the brand logo in the footer.'),
      count: socials.length,
      itemBuilder: (i) {
        final s = socials[i];
        return WebsiteItemCard(
          icon: Icons.public_rounded,
          leading: _platformLogo(s.platform),
          thumbSize: 44,
          title: s.label,
          onTap: perms.canUpdate ? () => edit(s) : null,
          pills: [
            Pill(s.platform.toUpperCase(), color: footerPlatformColors[s.platform] ?? c.textMuted, dense: true),
          ],
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.url.isNotEmpty) _LinkText(s.url, url: s.url),
              _StatusSwitch(
                active: s.isActive,
                onChanged: perms.canUpdate
                    ? (v) => _toggle(
                        context,
                        () => repo.saveSocialLink(s.id, footerToggleBody(s.raw, v)),
                        'Social link marked as ${v ? 'active' : 'inactive'}',
                        reload,
                      )
                    : null,
              ),
            ],
          ),
          actions: [
            if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => edit(s)),
            if (perms.canDelete)
              CardAction(
                'Delete',
                Icons.delete_outline_rounded,
                () => _delete(
                  context,
                  title: 'Delete Social Link?',
                  message: 'Are you sure you want to remove this social link?',
                  action: () => repo.deleteSocialLink(s.id),
                  success: 'Social link deleted successfully',
                  reload: reload,
                ),
                destructive: true,
              ),
          ],
        );
      },
    );
  }
}

class _SocialForm extends StatefulWidget {
  const _SocialForm({required this.repo, this.existing, this.nextOrder = 0});
  final FooterRepository repo;
  final FooterSocial? existing;
  final int nextOrder;

  @override
  State<_SocialForm> createState() => _SocialFormState();
}

class _SocialFormState extends State<_SocialForm> {
  final _formKey = GlobalKey<FormState>();
  late String _platform = widget.existing?.formPlatform ?? 'instagram';
  late final _label = TextEditingController(text: widget.existing == null ? 'Instagram' : widget.existing!.label);
  late final _url = TextEditingController(text: widget.existing?.url ?? '');
  late final _order = TextEditingController(text: numText(widget.existing?.formOrder ?? widget.nextOrder));
  late bool _active = widget.existing?.isActive ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_label, _url, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = footerSocialBody(
      platform: _platform,
      label: _label.text.trim(),
      url: _url.text.trim(),
      order: parseNum(_order.text),
      isActive: _active,
    );
    final ok = await runAction(
      context,
      () => widget.repo.saveSocialLink(widget.existing?.id, body),
      success: widget.existing == null ? 'Social link added successfully' : 'Social link updated successfully',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final platforms = footerPlatforms.keys.toList();
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Platform',
            required: true,
            value: platforms.contains(_platform) ? _platform : null,
            items: platforms,
            itemLabel: (p) => footerPlatforms[p] ?? p,
            onChanged: (v) => setState(() => _platform = v ?? _platform),
          ),
          const SizedBox(height: 12),
          _FooterField(controller: _label, label: 'Display Label', hint: 'e.g. Instagram, Facebook, Official YouTube'),
          const SizedBox(height: 12),
          _FooterField(
            controller: _url,
            label: 'Profile / Channel URL',
            requiredMessage: 'Please enter target URL',
            hint: 'https://instagram.com/rpc_groups',
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 12),
          _OrderField(controller: _order),
          PanelSwitchTile(
            label: 'Status',
            subtitle: _active ? 'Active' : 'Hidden',
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
          const SizedBox(height: 12),
          _SaveButton(label: 'Save Social Link', saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

// ─── Brand & identity ────────────────────────────────────────────────────────

class _BrandForm extends StatefulWidget {
  const _BrandForm({
    super.key,
    required this.data,
    required this.repo,
    required this.canUpdate,
    required this.onSaved,
  });
  final FooterData data;
  final FooterRepository repo;
  final bool canUpdate;
  final Future<void> Function() onSaved;

  @override
  State<_BrandForm> createState() => _BrandFormState();
}

class _BrandFormState extends State<_BrandForm> {
  final _formKey = GlobalKey<FormState>();
  late final _company = TextEditingController(text: widget.data.companyName);
  late final _tagline = TextEditingController(text: widget.data.tagline);
  late final _copyright = TextEditingController(text: widget.data.copyrightText);
  PickedUpload? _logo;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_company, _tagline, _copyright]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.updateBrand(
        companyName: _company.text.trim(),
        tagline: _tagline.text.trim(),
        copyrightText: _copyright.text.trim(),
        logo: _logo,
      ),
      success: 'Brand details updated successfully',
    );
    if (mounted) setState(() => _saving = false);
    if (ok) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.canUpdate && !_saving;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeader(
            'Brand Logo & Copyright Information',
            'Configure the footer logo image and copyright attribution text.',
          ),
          FormSection(
            title: 'Brand & Identity',
            icon: Icons.business_outlined,
            children: [
              _FooterField(
                controller: _company,
                label: 'Company Name',
                requiredMessage: 'Company Name is required',
                hint: 'e.g. RPC Builders',
                enabled: enabled,
              ),
              _FooterField(
                controller: _tagline,
                label: 'Tagline / Summary',
                hint: 'e.g. Builders Supply & Construction Hub',
                enabled: enabled,
              ),
              _FooterField(
                controller: _copyright,
                label: 'Copyright Attribution Text',
                requiredMessage: 'Copyright text is required',
                hint: '© {year} RPC Builders. All rights reserved.',
                help: 'Tip: You can use {year} to dynamically output the current calendar year.',
                enabled: enabled,
              ),
            ],
          ),
          FormSection(
            title: 'Brand Logo Asset',
            icon: Icons.image_outlined,
            children: [
              _AssetPreview(url: widget.data.logoUrl, fallbackAsset: 'assets/images/logo.png', size: 96),
              const HintText(
                'Upload a replacement logo for the footer. Recommended size: 200x200px PNG or SVG with '
                'transparent background.',
              ),
              if (widget.canUpdate)
                SingleImageField(
                  label: 'Select New Logo File',
                  existingUrl: '',
                  picked: _logo,
                  onPicked: (f) => setState(() => _logo = f),
                ),
              if (_logo != null) _ReadyToUpload(_logo!.name),
            ],
          ),
          if (widget.canUpdate) _SaveButton(label: 'Save Brand Settings', saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

// ─── Delivery graphic & bottom bar ───────────────────────────────────────────

class _GraphicBarForm extends StatefulWidget {
  const _GraphicBarForm({
    super.key,
    required this.data,
    required this.repo,
    required this.canUpdate,
    required this.onSaved,
  });
  final FooterData data;
  final FooterRepository repo;
  final bool canUpdate;
  final Future<void> Function() onSaved;

  @override
  State<_GraphicBarForm> createState() => _GraphicBarFormState();
}

class _GraphicBarFormState extends State<_GraphicBarForm> {
  final _formKey = GlobalKey<FormState>();
  late bool _truckEnabled = widget.data.truckEnabled;
  late final _alt = TextEditingController(text: widget.data.truckAltText);
  late bool _barEnabled = widget.data.bottomBarEnabled;
  late final _gstin = TextEditingController(text: widget.data.gstin);
  late final _extra = TextEditingController(text: widget.data.extraText);
  PickedUpload? _truck;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_alt, _gstin, _extra]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.updateGraphicAndBar(
        truckEnabled: _truckEnabled,
        truckAltText: _alt.text.trim(),
        truckImage: _truck,
        bottomBarEnabled: _barEnabled,
        gstin: _gstin.text.trim(),
        extraText: _extra.text.trim(),
      ),
      success: 'Graphic & bottom bar settings updated successfully',
    );
    if (mounted) setState(() => _saving = false);
    if (ok) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.canUpdate && !_saving;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeader(
            'Delivery Truck Graphic & Bottom Bar GSTIN',
            'Configure the delivery illustration on the right side and bottom bar statutory credentials.',
          ),
          FormSection(
            title: 'Delivery Truck Graphic',
            icon: Icons.local_shipping_outlined,
            children: [
              PanelSwitchTile(
                label: _truckEnabled ? 'Visible' : 'Hidden',
                subtitle: 'Displays a delivery truck graphic illustration on larger screens.',
                value: _truckEnabled,
                onChanged: enabled ? (v) => setState(() => _truckEnabled = v) : null,
              ),
              _AssetPreview(url: widget.data.truckImageUrl, fallbackAsset: 'assets/images/truck.png', size: 96),
              _FooterField(
                controller: _alt,
                label: 'Alt Text / Accessibility',
                hint: 'RPC Delivery Truck',
                enabled: enabled,
              ),
              if (widget.canUpdate)
                SingleImageField(
                  label: 'Change Graphic File',
                  existingUrl: '',
                  picked: _truck,
                  onPicked: (f) => setState(() => _truck = f),
                ),
              if (_truck != null) _ReadyToUpload(_truck!.name),
            ],
          ),
          FormSection(
            title: 'Bottom Bar (Statutory Details)',
            icon: Icons.horizontal_rule_rounded,
            children: [
              PanelSwitchTile(
                label: _barEnabled ? 'Visible' : 'Hidden',
                subtitle: 'Bottom strip displaying legal GSTIN registration and disclaimer text.',
                value: _barEnabled,
                onChanged: enabled ? (v) => setState(() => _barEnabled = v) : null,
              ),
              // The web labels this field "SIN Number" (its message says GSTIN).
              _FooterField(
                controller: _gstin,
                label: 'SIN Number',
                requiredMessage: 'GSTIN is required',
                hint: 'GSTIN: 33GDHPS2804C1ZT',
                enabled: enabled,
              ),
              _FooterField(
                controller: _extra,
                label: 'Extra Notes / Disclaimer (Optional)',
                hint: 'All materials adhere to IS 383:2016 standards',
                enabled: enabled,
              ),
            ],
          ),
          if (widget.canUpdate) _SaveButton(label: 'Save Graphic & Bar Settings', saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

// ─── Live preview ────────────────────────────────────────────────────────────

/// The web's "Interactive Footer Preview": active rows only, in sort order.
class _LivePreview extends StatelessWidget {
  const _LivePreview({required this.data, required this.onSync});
  final FooterData data;
  final Future<void> Function() onSync;

  static const _bg = Color(0xFF0B1A2C);

  @override
  Widget build(BuildContext context) {
    final white = Colors.white;
    final socials = data.socialLinks.where((s) => s.isActive).toList();
    final links = data.quickLinks.where((l) => l.isActive).toList();
    final offices = data.officeLocations.where((o) => o.isActive).toList();
    TextStyle heading() =>
        AppFonts.panel(size: 13, weight: FontWeight.w800, color: white).copyWith(letterSpacing: 1.1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          'Interactive Footer Preview',
          'Visual simulation of how the footer renders on the public website with current active settings.',
          trailing: OutlinedButton.icon(
            onPressed: onSync,
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Sync Data'),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 72,
                height: 72,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(12)),
                child: _image(data.logoUrl, 'assets/images/logo.png'),
              ),
              const SizedBox(height: 12),
              Text(
                data.previewCopyright(DateTime.now().year),
                style: AppFonts.panel(size: 12, color: white.withValues(alpha: 0.7), height: 1.5),
              ),
              if (socials.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in socials)
                      InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _launch(s.url),
                        child: Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: white.withValues(alpha: 0.1), shape: BoxShape.circle),
                          child: Text(
                            s.initials,
                            style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: _orange),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Text('QUICK LINKS', style: heading()),
              const SizedBox(height: 10),
              for (final l in links)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(l.label, style: AppFonts.panel(size: 13.5, color: white.withValues(alpha: 0.75))),
                ),
              const SizedBox(height: 14),
              Text('REACH US', style: heading()),
              const SizedBox(height: 10),
              for (final o in offices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('📍', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: GestureDetector(
                                  onTap: () => _launch(o.previewMapsUrl),
                                  child: Text(
                                    o.label,
                                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: white),
                                  ),
                                ),
                              ),
                              if (o.address.isNotEmpty)
                                TextSpan(
                                  text: ' — ${o.address}',
                                  style: AppFonts.panel(size: 13.5, color: white.withValues(alpha: 0.8)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (data.truckEnabled) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280, maxHeight: 140),
                    child: _image(data.truckImageUrl, 'assets/images/truck.png'),
                  ),
                ),
              ],
              if (data.bottomBarEnabled) ...[
                const SizedBox(height: 24),
                Divider(height: 1, color: white.withValues(alpha: 0.15)),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    data.previewBottomBar,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: white.withValues(alpha: 0.7)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static Widget _image(String url, String fallbackAsset) => url.isEmpty
      ? Image.asset(fallbackAsset, fit: BoxFit.contain)
      : AppNetworkImage(url, fit: BoxFit.contain, background: Colors.transparent);
}

// ─── Small shared pieces ─────────────────────────────────────────────────────

/// Text field with the web's own required message (`rules: [{ required, message }]`)
/// and help line.
class _FooterField extends StatelessWidget {
  const _FooterField({
    required this.controller,
    required this.label,
    this.requiredMessage,
    this.hint,
    this.help,
    this.maxLines = 1,
    this.keyboardType,
    this.enabled = true,
  });
  final TextEditingController controller;
  final String label;
  final String? requiredMessage;
  final String? hint;
  final String? help;
  final int maxLines;
  final TextInputType? keyboardType;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      maxLines: maxLines,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
      decoration: InputDecoration(
        labelText: requiredMessage != null ? '$label *' : label,
        hintText: hint,
        helperText: help,
        helperMaxLines: 3,
        alignLabelWithHint: maxLines > 1,
      ),
      validator: (v) => requiredMessage != null && (v ?? '').trim().isEmpty ? requiredMessage : null,
    );
  }
}

/// The web's `InputNumber min={0}` sort order (blank allowed → sent as null).
class _OrderField extends StatelessWidget {
  const _OrderField({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => PanelTextField(
    controller: controller,
    label: 'Sort Order',
    hint: '0',
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    icon: Icons.sort_rounded,
    validator: (v) {
      final n = parseNum(v);
      return n == null || n < 0 ? 'Enter 0 or more' : null;
    },
  );
}

/// Current image (or the website's default asset) like the web's preview box.
class _AssetPreview extends StatelessWidget {
  const _AssetPreview({required this.url, required this.fallbackAsset, this.size = 96});
  final String url;
  final String fallbackAsset;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.borderSubtle),
        ),
        child: url.isEmpty
            ? Image.asset(fallbackAsset, fit: BoxFit.contain)
            : AppNetworkImage(url, fit: BoxFit.contain, background: Colors.white),
      ),
    );
  }
}

class _ReadyToUpload extends StatelessWidget {
  const _ReadyToUpload(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Icon(Icons.check_circle_outline_rounded, size: 15, color: c.success),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            'Ready to upload: $name',
            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.success),
          ),
        ),
      ],
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.label, required this.saving, required this.onPressed});
  final String label;
  final bool saving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FilledButton.icon(
      onPressed: saving ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: saving
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
            )
          : const Icon(Icons.save_outlined, size: 20),
      label: Text(label),
    );
  }
}
