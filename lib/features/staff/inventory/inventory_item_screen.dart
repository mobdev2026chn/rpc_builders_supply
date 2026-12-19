import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/table_kit.dart' show jsString;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Inventory item details — the live web's "Inventory Item Details" modal
// (bundle d2e) as a screen: "[SKU]" beside the title, the name / SKU / type /
// status header, the details list in the web's order (untitled, like the
// modal's bordered list), the item image, and "Edit Item".
// ═══════════════════════════════════════════════════════════════════════════

class InventoryItemScreen extends StatefulWidget {
  const InventoryItemScreen({super.key, required this.itemId});
  final String itemId;

  @override
  State<InventoryItemScreen> createState() => _InventoryItemScreenState();
}

class _InventoryItemScreenState extends State<InventoryItemScreen> {
  late final InventoryRepository _repo = InventoryRepository.of(context);
  StockItem? _item;
  Object? _error;
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final item = await _repo.item(widget.itemId);
      if (!mounted) return;
      setState(() {
        _item = item;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_item == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit(StockItem i) async {
    final saved = await context.push<bool>('/staff/inventory/${i.id}/edit');
    if (saved == true) {
      _changed = true;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = InventoryAccess(staffPermissions(context));
    final i = _item;
    return RequireAccess(
      module: ModuleKeys.inventory,
      title: 'Inventory Item Details',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: Scaffold(
          appBar: AppBar(
            title: LiveTitle(
              Text.rich(
                TextSpan(
                  text: 'Inventory Item Details',
                  children: [
                    if (i != null)
                      TextSpan(
                        text: '  [${i.sku.isEmpty ? 'N/A' : i.sku}]',
                        style: AppFonts.panel(size: 12, color: context.panel.textMuted),
                      ),
                  ],
                ),
              ),
            ),
flexibleSpace: const AppBarSkyline(),
          ),
          body: i == null
              ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
              : RefreshIndicator(onRefresh: _load, child: _body(i)),
          bottomNavigationBar: i == null || !access.canUpdate
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: () => _edit(i),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Item'),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _body(StockItem i) {
    final c = context.panel;
    final sku = i.sku.isEmpty ? 'N/A' : i.sku;
    final name = i.name.isEmpty ? 'Unnamed Item' : i.name;
    final type = i.inventoryType;
    final status = i.status;
    final unit = i.unit;
    final typeColor = type == 'Inward' ? const Color(0xFF2563EB) : const Color(0xFF7C3AED);
    final statusColor = i.isActive ? c.success : c.textMuted;
    String dash(String v) => v.isEmpty ? '-' : v;
    String qty(num v) => '${jsString(v)} $unit';
    final low = i.minStock > 0 && i.balance <= i.minStock;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        PanelCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary)),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        text: 'SKU: ',
                        style: AppFonts.panel(size: 12, color: c.textMuted),
                        children: [
                          TextSpan(
                            text: sku,
                            style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [Pill(type, color: typeColor), Pill(status, color: statusColor)],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PanelCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Item Code / SKU', sku),
              InfoRow('Item Name', name),
              if (i.companyName.isNotEmpty)
                _TagLine(
                  'Sourced Company',
                  Pill(
                    '🏢 ${i.companyName}${i.companyId.isEmpty ? '' : ' (${i.companyId})'}',
                    color: const Color(0xFF0891B2),
                  ),
                ),
              _TagLine('Inventory Type', Pill(type, color: typeColor, dense: true)),
              InfoRow('Category', dash(i.category)),
              InfoRow('Subcategory', dash(i.subcategory)),
              InfoRow('Description', dash(i.description)),
              InfoRow('Brand', dash(i.brand)),
              InfoRow('Specification', dash(i.specification)),
              InfoRow('Unit of Measurement', unit),
              _TagLine(
                'Stock Point / Warehouse',
                Text(i.stockPoint, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
              ),
              InfoRow('Opening Stock', qty(i.openingDisplay)),
              _TagLine(
                'Current Balance',
                Text(
                  qty(i.balance),
                  style: AppFonts.panel(
                    size: 13.5,
                    weight: FontWeight.w700,
                    color: low ? const Color(0xFFEF4444) : const Color(0xFF16A34A),
                  ),
                ),
              ),
              InfoRow('Minimum Stock Level', qty(i.minStock)),
              InfoRow('Reorder Level', qty(i.reorderLevel)),
              InfoRow('Maximum Stock Level', i.maxStock != 0 ? qty(i.maxStock) : '-'),
              InfoRow('GST / Tax', dash(i.gstLabel)),
              InfoRow('Remarks', dash(i.remarks)),
              _TagLine('Status', Pill(status, color: statusColor, dense: true)),
              InfoRow(
                'Created At',
                i.createdAt == null ? '-' : DateFormat('dd MMM yyyy, hh:mm a').format(i.createdAt!),
              ),
            ],
          ),
        ),
        if (i.image.isNotEmpty)
          FormSection(
            title: 'Item Image',
            icon: Icons.image_outlined,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: AppNetworkImage(i.image, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// A label with a tag / styled value, laid out like [InfoRow].
class _TagLine extends StatelessWidget {
  const _TagLine(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: AppFonts.panel(size: 12.5, color: context.panel.textMuted)),
          ),
          Flexible(child: Align(alignment: Alignment.centerLeft, child: child)),
        ],
      ),
    );
  }
}
