import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'configurations_tab.dart';
import 'integration_catalog.dart';
import 'invoice_settings_tab.dart';
import 'settings_repository.dart';

/// System Settings (web `n7`): Integrations / Configurations / Invoice
/// Settings tabs. Each tab's route needs its Settings submodule on the web, so
/// a tab shows only to users who may open it.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.initialTab});

  /// `integrations`, `configurations` or `invoice` (from `?tab=`).
  final String? initialTab;

  static const title = 'System Settings';

  static String? normalizeTab(String? tab) => switch (tab) {
    'invoice' || 'invoice-settings' => 'invoice',
    'integrations' || 'configurations' => tab,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: SettingsKeys.module,
      title: title,
      child: _SettingsBody(initialTab: normalizeTab(initialTab)),
    );
  }
}

class _SettingsBody extends StatelessWidget {
  const _SettingsBody({this.initialTab});
  final String? initialTab;

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final c = context.panel;
    final tabs = <(String, String, IconData)>[
      if (p.hasAccess(SettingsKeys.module, SettingsKeys.integrations))
        ('integrations', 'Integrations', Icons.api_rounded),
      if (p.hasAccess(SettingsKeys.module, SettingsKeys.configurations))
        ('configurations', 'Configurations', Icons.tune_rounded),
      if (p.hasAccess(SettingsKeys.module, SettingsKeys.invoice))
        ('invoice', 'Invoice Settings', Icons.description_outlined),
    ];
    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text(SettingsScreen.title)), flexibleSpace: const AppBarSkyline()),
        body: const MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Access Denied',
          message:
              'Your account does not have permission to access this section. Please contact your Super Administrator.',
        ),
      );
    }
    final index = tabs.indexWhere((t) => t.$1 == initialTab);
    return DefaultTabController(
      key: ValueKey('${tabs.map((t) => t.$1).join()}-$initialTab'),
      length: tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text(SettingsScreen.title)),
flexibleSpace: const AppBarSkyline(),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(72 + 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text(
                    'Centrally manage system integrations, configurations, and customer invoice templates.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12, height: 1.35, color: c.textMuted),
                  ),
                ),
                TabBar(
                  labelColor: c.action,
                  indicatorColor: c.action,
                  unselectedLabelColor: c.textMuted,
                  tabs: [
                    for (final t in tabs) Tab(text: t.$2, icon: Icon(t.$3, size: 20), iconMargin: EdgeInsets.zero),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            for (final t in tabs)
              switch (t.$1) {
                'integrations' => const IntegrationsTab(),
                'configurations' => const ConfigurationsTab(),
                _ => const InvoiceSettingsTab(),
              },
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Integrations catalogue (web `i1e` list view)
// ═══════════════════════════════════════════════════════════════════════════

class IntegrationsTab extends StatefulWidget {
  const IntegrationsTab({super.key});

  @override
  State<IntegrationsTab> createState() => _IntegrationsTabState();
}

class _IntegrationsTabState extends State<IntegrationsTab> with AutomaticKeepAliveClientMixin {
  late final SettingsRepository _repo = SettingsRepository.of(context);
  final _state = IntegrationCatalogState.instance;
  String _search = '';
  String _filter = 'ALL';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _state.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _state.removeListener(_changed);
    // The web keeps the catalogue's state only while the page is open.
    _state.reset();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// GET the IndiaMART and WhatsApp settings for their status (a failed call
  /// leaves the platform "not configured", as on the web).
  Future<void> _reload() async {
    await Future.wait([
      for (final id in const ['indiamart', 'whatsapp'])
        _repo.integration(id).then((s) => _state.setLive(id, s)).catchError((Object _) {}),
    ]);
  }

  Future<void> _open(IntegrationEntry item) async {
    await context.push('/staff/settings/integrations/${item.id}');
    if (mounted && item.live) _reload();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final list = filterCatalog(
      integrationCatalog,
      query: _search,
      filter: _filter,
      connected: _state.isConnected,
      descriptionOf: _state.descriptionOf,
    );
    final active = _state.activeCount;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Text(
            'Third-Party Integrations',
            style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Connect third-party platforms to power email notifications, lead generation, accounting, and messaging '
            'workflows.',
            style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: c.bgMuted,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active > 0 ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    activeIntegrationsLabel(active),
                    style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search integration platforms by name, category, or features...',
            onChanged: (v) => setState(() => _search = v),
          ),
          ChipFilterBar(
            options: catalogFilters.keys.toList(),
            selected: _filter,
            labelOf: (k) => catalogFilters[k]!,
            onSelected: (f) => setState(() => _filter = f),
          ),
          const SizedBox(height: 4),
          if (list.isEmpty)
            const MessageView(
              icon: Icons.search_off_rounded,
              title: 'No integration platforms match your filter criteria.',
            ),
          for (final item in list) ...[
            IntegrationCard(
              item: item,
              description: _state.descriptionOf(item),
              connected: _state.isConnected(item),
              onTap: () => _open(item),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// The platform's logo, the website's own artwork (36 px on the cards).
class IntegrationLogo extends StatelessWidget {
  const IntegrationLogo({super.key, required this.item, this.size = 36});
  final IntegrationEntry item;
  final double size;

  @override
  Widget build(BuildContext context) => BrandLogo(item.id, size: size);
}

/// One catalogue card: logo, CONNECTED / CONNECT, name and description.
class IntegrationCard extends StatelessWidget {
  const IntegrationCard({
    super.key,
    required this.item,
    required this.description,
    required this.connected,
    required this.onTap,
  });

  final IntegrationEntry item;
  final String description;
  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final green = const Color(0xFF16A34A);
    return PanelCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IntegrationLogo(item: item),
              const Spacer(),
              Material(
                color: connected ? green.withValues(alpha: c.isDark ? 0.2 : 0.1) : c.action,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (connected) ...[
                          Icon(Icons.check_rounded, size: 13, color: green),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          connected ? 'CONNECTED' : 'CONNECT',
                          style: AppFonts.panel(
                            size: 11.5,
                            weight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: connected ? green : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(item.name, style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary)),
          const SizedBox(height: 4),
          Text(description, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary)),
        ],
      ),
    );
  }
}
