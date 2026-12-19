import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/table_kit.dart' show jsString;
import '../staff_nav.dart';
import '../vendors/module_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Record Stock / Asset Movement — the live web's movement modal (bundle g2e):
// an optional inventory item that fills material / unit / location, then
// material, type, quantity, unit, date, reference, allocated to, destination
// and notes. A linked item's balance is updated by the server.
// ═══════════════════════════════════════════════════════════════════════════

class MovementFormScreen extends StatefulWidget {
  const MovementFormScreen({super.key, this.itemId, this.type});

  /// An item to link up front (`?item=`).
  final String? itemId;

  /// A movement type to start with (`?type=`); the web starts with "Site Issue / Dispatch".
  final String? type;

  @override
  State<MovementFormScreen> createState() => _MovementFormScreenState();
}

class _MovementFormScreenState extends State<MovementFormScreen> {
  late final InventoryRepository _repo = InventoryRepository.of(context);
  final _formKey = GlobalKey<FormState>();

  List<StockItem>? _items;
  bool _saving = false;
  String? _error;

  StockItem? _item;
  late String _type = movementTypes.contains(widget.type) ? widget.type! : 'Site Issue / Dispatch';
  String _unit = 'Nos';
  DateTime? _date = DateTime.now();
  final _material = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _reference = TextEditingController();
  final _allocatedTo = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_material, _quantity, _reference, _allocatedTo, _location, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final items = await _repo.items();
      if (!mounted) return;
      setState(() {
        _items = items;
        final preset = items.where((i) => i.id == widget.itemId).firstOrNull;
        if (preset != null) _select(preset);
      });
    } catch (e) {
      if (!mounted) return;
      // Like the web's select, a failed list just offers no items; the
      // movement can still be logged by material name.
      setState(() => _items = const []);
    }
  }

  /// The web's onChange: item id, asset tag, material, unit and the item's
  /// location (kept when the item has none).
  void _select(StockItem? i) {
    _item = i;
    if (i == null) return;
    _material.text = i.name;
    final unit = jsString(i.raw['unit']);
    _unit = unit.isEmpty ? 'Nos' : unit;
    if (i.location.isNotEmpty) _location.text = i.location;
  }

  num? get _qty => num.tryParse(_quantity.text.trim());

  String _date10(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_material.text.trim().isEmpty) {
      setState(() => _error = 'Material / Asset name is required.');
      return;
    }
    final qty = _qty;
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Valid quantity is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final i = _item;
    final material = _material.text;
    try {
      await _repo.recordMovement({
        // Left out (rather than '') when no item is linked.
        if (i != null) 'inventoryId': i.id,
        if (i != null && i.itemId.isNotEmpty) 'itemId': i.itemId,
        'material': material,
        'quantity': qty,
        'unit': _unit,
        'movementType': _type,
        // A cleared date is left out so the server stamps today.
        if (_date != null) 'date': _date10(_date!),
        'reference': _reference.text,
        'allocatedTo': _allocatedTo.text,
        'location': _location.text,
        'notes': _notes.text,
      });
      if (!mounted) return;
      showSnack(context, 'Movement recorded successfully for "$material"!');
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : 'Failed to record movement';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.inventory,
      title: 'Record Stock / Asset Movement',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Record Stock / Asset Movement')),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: _items == null ? const LoadingView() : _form(),
        bottomNavigationBar: _items == null
            ? null
            : SubmitBar(label: 'Record Movement', loading: _saving, onPressed: _save, icon: Icons.swap_vert_rounded),
      ),
    );
  }

  /// "OPC Cement (CEM-01) — Current Qty: 40 Bags", the web's option text.
  static String _itemLabel(StockItem s) =>
      '${s.name} (${s.itemId.isEmpty ? 'INV' : s.itemId}) — Current Qty: ${jsString(s.raw['quantity'])} '
      '${jsString(s.raw['unit'])}';

  Widget _form() {
    final i = _item;
    final units = {...movementUnits, _unit}.toList();
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (_error != null) ...[FormErrorBox(_error!), const SizedBox(height: 12)],
          // One untitled card: the web's modal has no section headings.
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                PickerField(
                  label: 'Select Existing Inventory Asset / Item (Optional)',
                  value: i == null ? '' : _itemLabel(i),
                  icon: Icons.link_rounded,
                  hint: 'Select from inventory to auto-populate details',
                  onTap: () async {
                    final res = await pickOne<StockItem>(
                      context,
                      title: 'Inventory Asset / Item',
                      options: _items!,
                      label: _itemLabel,
                      selected: _item,
                      clearLabel: 'None',
                    );
                    if (res != null) setState(() => _select(res.value));
                  },
                ),
                PanelTextField(
                  controller: _material,
                  label: 'Material / Asset Name',
                  required: true,
                  hint: 'Enter material or asset name',
                  icon: Icons.label_outline_rounded,
                ),
                PanelDropdown<String>(
                  key: ValueKey('type-$_type'),
                  label: 'Movement Type',
                  required: true,
                  value: _type,
                  items: movementTypes,
                  icon: movementIcon(_type),
                  onChanged: (v) => setState(() => _type = v ?? _type),
                ),
                Row(
                  children: [
                    Expanded(
                      child: PanelTextField(
                        controller: _quantity,
                        label: 'Quantity Moved',
                        required: true,
                        hint: '1',
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PanelDropdown<String>(
                        key: ValueKey('unit-$_unit'),
                        label: 'Unit of Measurement',
                        value: _unit,
                        items: units,
                        onChanged: (v) => setState(() => _unit = v ?? _unit),
                      ),
                    ),
                  ],
                ),
                PanelDateField(
                  label: 'Movement Date',
                  value: _date,
                  onChanged: (d) => setState(() => _date = d),
                ),
                PanelTextField(
                  controller: _reference,
                  label: 'Reference Doc / PO / Challan',
                  hint: 'Enter reference number',
                  icon: Icons.tag_rounded,
                ),
                PanelTextField(
                  controller: _allocatedTo,
                  label: 'Allocated To',
                  hint: 'Enter person / supervisor / team',
                  icon: Icons.person_outline_rounded,
                ),
                PanelTextField(
                  controller: _location,
                  label: 'Destination Site / Location',
                  hint: 'Enter destination location',
                  icon: Icons.location_on_outlined,
                ),
                PanelTextField(
                  controller: _notes,
                  label: 'Movement Purpose / Notes',
                  hint: 'Enter purpose or additional notes',
                  maxLines: 2,
                  icon: Icons.notes_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
