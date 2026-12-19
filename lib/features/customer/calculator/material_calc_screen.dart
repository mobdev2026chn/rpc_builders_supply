import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../state/auth_controller.dart';
import '../../../state/quote_cart.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../widgets/web_form.dart';
import 'material_calc_logic.dart';
import 'material_calculator_screen.dart';
import '../../../widgets/web_dropdown.dart';

const _emerald50 = Color(0xFFECFDF5);
const _emerald600 = Color(0xFF059669);
const _emerald700 = Color(0xFF047857);
const _amber50 = Color(0xFFFFFBEB);
const _amber200 = Color(0xFFFDE68A);
const _amber700 = Color(0xFFB45309);
const _errorRed = Color(0xFFDC2626);
const _whatsApp = Color(0xFF25D366);

/// The calculator (`ow` on /material-calculator/calc): pick category →
/// sub-category → product (live catalogue rate), enter dimensions, and get
/// the requirement, billing quantity and cost in the product's own unit.
class MaterialCalcScreen extends StatefulWidget {
  const MaterialCalcScreen({super.key, this.category, this.productId, this.fromList = false});

  final String? category;
  final String? productId;

  /// Opened from the Material Calculators list (so "All Calculators" pops).
  final bool fromList;

  @override
  State<MaterialCalcScreen> createState() => _MaterialCalcScreenState();
}

class _MaterialCalcScreenState extends State<MaterialCalcScreen> {
  final _inputs = CalcInputs();
  List<String> _categories = const [];
  List<CalcProduct> _products = const [];
  bool _loading = true;
  Object? _error;

  String _category = '';
  String _sub = '';
  String _productId = '';
  bool _addedToCart = false;
  Timer? _addedTimer;

  /// Bumped when a field must show a value set in code (new product etc.).
  int _formEpoch = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _addedTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repo = context.read<CatalogRepository>();
    try {
      final cats = await repo.categories(force: force);
      final prods = await repo.products(force: force);
      if (!mounted) return;
      setState(() {
        _categories = [
          for (final c in cats)
            if (jsString(c.raw['Title'] ?? c.raw['title'] ?? c.raw['name']).isNotEmpty)
              jsString(c.raw['Title'] ?? c.raw['title'] ?? c.raw['name']),
        ];
        _products = [for (final p in prods) CalcProduct.fromRaw(p.raw)];
        _selectInitial();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _selectInitial() {
    final wantedProduct = widget.productId;
    if (wantedProduct != null) {
      final p = _products.where((p) => p.id == wantedProduct).firstOrNull;
      if (p != null) {
        _productId = p.id;
        if (p.category.isNotEmpty) _category = p.category;
        if (p.subCategory.isNotEmpty) _sub = p.subCategory;
      }
    }
    final wanted = widget.category;
    if (wanted != null) {
      _category = _categories.where((n) => sameName(n, wanted)).firstOrNull ?? wanted;
    } else if (_category.isEmpty && _categories.isNotEmpty) {
      _category = _categories.first;
    }
    _normalize();
  }

  List<String> get _subs => subCategoriesFor(_category, _products);
  List<CalcProduct> get _visible => productsFor(_category, _sub, _products);
  CalcProduct? get _selected {
    final list = _visible;
    return list.where((p) => p.id == _productId).firstOrNull ?? list.firstOrNull;
  }

  /// The web's effects: keep the sub-category and product valid for the
  /// current category, and clear the manual coverage on a new product.
  void _normalize() {
    final subs = _subs;
    if (subs.isNotEmpty) {
      if (!subs.contains(_sub) && _sub != 'All') _sub = subs.first;
    } else {
      _sub = '';
    }
    final list = _visible;
    final before = _productId;
    if (list.isNotEmpty) {
      if (!list.any((p) => p.id == _productId)) _productId = list.first.id;
    } else {
      _productId = '';
    }
    if (_productId != before) {
      _inputs.manualCoverage = '';
      _formEpoch++;
    }
  }

  void _update(VoidCallback change) => setState(() {
    change();
    _normalize();
  });

  @override
  Widget build(BuildContext context) {
    final title = _category.isEmpty ? 'Material Calculator' : _category;
    Widget body;
    if (_loading) {
      body = const LoadingView();
    } else if (_error != null) {
      body = MessageView.error(_error!, onRetry: () => _load(force: true));
    } else {
      final st = _selected;
      final subs = _subs;
      final errors = validateCalc(
        category: _category,
        subCategory: _sub,
        subCategoryCount: subs.length,
        hasProduct: st != null,
        i: _inputs,
      );
      final result = errors.isEmpty && _category.isNotEmpty && st != null
          ? computeEstimate(_category, st, _inputs)
          : null;
      final details = result == null ? '' : estimateDetailsText(_category, _inputs, result, st!);
      body = ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: _allCalculators,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('All Calculators'),
              ),
              OutlinedButton.icon(
                onPressed: () => leaveMaterialCalculator(context, '/shop'),
                icon: const Icon(Icons.inventory_2_outlined, size: 15),
                label: Text('Browse Products Catalogue', style: AppFonts.body(size: 11.5, weight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _inputsCard(st, subs, errors),
          const SizedBox(height: 14),
          _summaryCard(st, result, details),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              'Live civil estimations & catalogue price calculator',
              style: AppFonts.mono(size: 10.5, color: const Color(0xFFCBD5E1)),
            ),
          ],
        ),
      ),
      body: body,
    );
  }

  void _allCalculators() {
    if (widget.fromList) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: materialCalculatorRoute),
        builder: (_) => const MaterialCalculatorScreen(),
      ),
    );
  }

  // ── Inputs ──────────────────────────────────────────────────────────────

  Widget _inputsCard(CalcProduct? st, List<String> subs, Map<String, String> errors) {
    final visible = _visible;
    final categories = [..._categories, if (_category.isNotEmpty && !_categories.contains(_category)) _category];
    final subItems = <String, String>{
      if (subs.length > 1) 'All': 'All Sub-categories',
      if (subs.isEmpty) '': 'Standard',
      for (final s in subs) s: s,
    };
    return _Panel(
      children: [
        _Labeled(
          '1. Category',
          error: errors['category'],
          child: _Select(
            value: _category.isEmpty ? null : _category,
            items: {for (final c in categories) c: c},
            bold: true,
            onChanged: (v) => _update(() => _category = v),
          ),
        ),
        _Labeled(
          '2. Sub-category / Type',
          error: errors['subCategory'],
          child: _Select(
            value: subItems.containsKey(_sub) ? _sub : null,
            items: subItems,
            onChanged: (v) => _update(() => _sub = v),
          ),
        ),
        _Labeled(
          '3. Product & Live Rate',
          error: errors['product'],
          child: _Select(
            value: visible.isEmpty ? '' : st?.id,
            items: visible.isEmpty
                ? const {'': 'No products in this category'}
                : {for (final p in visible) p.id: '${p.name} — ₹${jsNum(p.price)}/${p.unit}'},
            enabled: visible.isNotEmpty,
            onChanged: (v) => _update(() => _productId = v),
          ),
        ),
        if (st != null) _ProductTile(product: st, category: _category),
        const Divider(height: 24, color: WebColors.border),
        ..._categoryInputs(st, errors),
      ],
    );
  }

  Widget _num(
    String label,
    String value,
    ValueChanged<String> onChanged, {
    String? placeholder,
    String? error,
    String? hint,
    String key = '',
  }) => _Labeled(
    label,
    error: error,
    hint: hint,
    child: TextFormField(
      key: ValueKey('$key$label#$_formEpoch'),
      initialValue: value,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: webInputText,
      decoration: webInputDecoration(hint: placeholder ?? ''),
      onChanged: (v) => setState(() => onChanged(v)),
    ),
  );

  Widget _pick(String label, String value, Map<String, String> items, ValueChanged<String> onChanged) => _Labeled(
    label,
    child: _Select(value: value, items: items, onChanged: (v) => setState(() => onChanged(v))),
  );

  List<Widget> _categoryInputs(CalcProduct? st, Map<String, String> errors) {
    final i = _inputs;
    switch (calcKindFor(_category)) {
      case CalcKind.cement:
        return [
          _Labeled(
            'Component type',
            child: _Toggle(
              options: const {'concrete': 'Concrete slab / footing / column', 'plaster': 'Wall / ceiling plastering'},
              value: i.componentType,
              onChanged: (v) => setState(() => i.componentType = v),
            ),
          ),
          if (i.componentType == 'concrete') ...[
            _num(
              'Slab / Area Length (ft)',
              i.concreteLength,
              (v) => i.concreteLength = v,
              placeholder: 'e.g. 10',
              error: errors['concreteLength'],
            ),
            _num(
              'Slab / Area Width (ft)',
              i.concreteWidth,
              (v) => i.concreteWidth = v,
              placeholder: 'e.g. 10',
              error: errors['concreteWidth'],
            ),
            _num(
              'Thickness (inches)',
              i.concreteThickness,
              (v) => i.concreteThickness = v,
              placeholder: 'e.g. 4',
              error: errors['concreteThickness'],
            ),
            _pick('Mix Ratio (Cement:Sand:Aggregate)', i.concreteMix, concreteMixOptions, (v) => i.concreteMix = v),
          ] else ...[
            _num(
              'Wall / Area Length (ft)',
              i.plasterLength,
              (v) => i.plasterLength = v,
              placeholder: 'e.g. 15',
              error: errors['plasterLength'],
            ),
            _num(
              'Wall / Area Height (ft)',
              i.plasterHeight,
              (v) => i.plasterHeight = v,
              placeholder: 'e.g. 10',
              error: errors['plasterHeight'],
            ),
            _pick('Plaster Thickness (mm)', i.plasterThickness, plasterThicknessOptions, (v) => i.plasterThickness = v),
            _pick('Mix Ratio (Cement:Sand)', i.plasterMix, plasterMixOptions, (v) => i.plasterMix = v),
            _num(
              'Number of Walls',
              i.plasterWalls,
              (v) => i.plasterWalls = v,
              placeholder: 'e.g. 1',
              error: errors['plasterWalls'],
            ),
          ],
        ];
      case CalcKind.steel:
        return [
          _pick('Rebar Diameter (mm)', i.steelDia, {
            for (final d in rebarDiameters) d: '$d mm (TMT Rebar)',
          }, (v) => i.steelDia = v),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _num('Length per Bar', i.steelBarLength, (v) => i.steelBarLength = v, placeholder: 'e.g. 40'),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 86,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _Select(
                    value: i.steelLengthUnit,
                    items: const {'ft': 'ft', 'm': 'm'},
                    onChanged: (v) => setState(() => i.steelLengthUnit = v),
                  ),
                ),
              ),
            ],
          ),
          _num(
            'Number of Bars (Pieces)',
            i.steelQuantity,
            (v) => i.steelQuantity = v,
            placeholder: 'e.g. 10',
            error: errors['steelQuantity'],
          ),
        ];
      case CalcKind.bricks:
        return [
          _num(
            'Wall Length (ft)',
            i.brickWallLength,
            (v) => i.brickWallLength = v,
            placeholder: 'e.g. 20',
            error: errors['brickWallLength'],
          ),
          _num(
            'Wall Height (ft)',
            i.brickWallHeight,
            (v) => i.brickWallHeight = v,
            placeholder: 'e.g. 10',
            error: errors['brickWallHeight'],
          ),
          _pick('Wall Thickness', i.brickWallThickness, brickThicknessOptions, (v) => i.brickWallThickness = v),
          _pick('Brick Size Template', i.brickType, brickTypeOptions, (v) => i.brickType = v),
          _num('Mortar Joint thickness (inches)', i.mortarJoint, (v) => i.mortarJoint = v, placeholder: 'e.g. 0.5'),
          if (i.brickType == 'Custom')
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: WebColors.slate50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: WebColors.slate200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _num('Length (in)', i.customBrickL, (v) => i.customBrickL = v)),
                  const SizedBox(width: 8),
                  Expanded(child: _num('Width (in)', i.customBrickW, (v) => i.customBrickW = v)),
                  const SizedBox(width: 8),
                  Expanded(child: _num('Height (in)', i.customBrickH, (v) => i.customBrickH = v)),
                ],
              ),
            ),
          _num('Wastage allowance (%)', i.brickWastage, (v) => i.brickWastage = v, placeholder: 'e.g. 5', key: 'brick'),
        ];
      case CalcKind.blocks:
        return [
          _num(
            'Wall Length (ft)',
            i.blockWallLength,
            (v) => i.blockWallLength = v,
            placeholder: 'e.g. 30',
            error: errors['blockWallLength'],
            key: 'block',
          ),
          _num(
            'Wall Height (ft)',
            i.blockWallHeight,
            (v) => i.blockWallHeight = v,
            placeholder: 'e.g. 10',
            error: errors['blockWallHeight'],
            key: 'block',
          ),
          _pick('Block Type / Size', i.blockType, blockTypeOptions, (v) => i.blockType = v),
          _pick('Block Thickness / Width', i.blockThickness, blockThicknessOptions, (v) => i.blockThickness = v),
          _num('Wastage allowance (%)', i.blockWastage, (v) => i.blockWastage = v, placeholder: 'e.g. 5', key: 'block'),
        ];
      case CalcKind.blueMetal:
        final depth = i.aggDepthInches;
        return [
          _Labeled(
            'Calculation Method',
            child: _Toggle(
              options: const {'volume': 'Calculate from Area Dimensions', 'direct': 'Direct Weight / Brass / Loads'},
              value: i.aggMethod,
              onChanged: (v) => setState(() => i.aggMethod = v),
            ),
          ),
          if (i.aggMethod == 'volume') ...[
            _num(
              'Area Length (ft)',
              i.aggLength,
              (v) => i.aggLength = v,
              placeholder: 'e.g. 10',
              error: errors['aggLength'],
            ),
            _num(
              'Area Width (ft)',
              i.aggWidth,
              (v) => i.aggWidth = v,
              placeholder: 'e.g. 10',
              error: errors['aggWidth'],
            ),
            _Labeled(
              'Depth (feet + inches)',
              error: errors['aggDepth'],
              hint: 'Total: ${toFixed(depth, 1)}″ (${toFixed(depth / 12, 2)} ft)',
              child: Row(
                children: [
                  Expanded(child: _depthField('feet', 'ft', i.aggDepthFt, (v) => i.aggDepthFt = v)),
                  const SizedBox(width: 8),
                  Expanded(child: _depthField('inches', 'in', i.aggDepthIn, (v) => i.aggDepthIn = v)),
                ],
              ),
            ),
          ] else
            _num(
              'Direct Quantity (${st?.unit ?? 'Tons / Loads'})',
              i.aggDirectQty,
              (v) => i.aggDirectQty = v,
              placeholder: 'e.g. 2',
              error: errors['aggDirectQty'],
            ),
        ];
      case CalcKind.generic:
        return [
          _num(
            'Wall / Surface Area (sq ft)',
            i.genericArea,
            (v) => i.genericArea = v,
            placeholder: 'e.g. 500',
            error: errors['genericArea'],
          ),
          _num(
            'Number of coats',
            i.genericCoats,
            (v) => i.genericCoats = v,
            placeholder: 'e.g. 2',
            error: errors['genericCoats'],
          ),
          if (st?.coverage == null)
            _num(
              'Manual Coverage factor (sq ft per unit / coat)',
              i.manualCoverage,
              (v) => i.manualCoverage = v,
              placeholder: 'e.g. 120',
            ),
        ];
    }
  }

  Widget _depthField(String caption, String placeholder, String value, ValueChanged<String> onChanged) => Column(
    children: [
      TextFormField(
        key: ValueKey('depth-$caption#$_formEpoch'),
        initialValue: value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: webInputText,
        decoration: webInputDecoration(hint: placeholder),
        onChanged: (v) => setState(() => onChanged(v)),
      ),
      const SizedBox(height: 2),
      Text(
        caption,
        style: AppFonts.body(size: 10, weight: FontWeight.w500, color: WebColors.slate400),
      ),
    ],
  );

  // ── Summary ─────────────────────────────────────────────────────────────

  Widget _summaryCard(CalcProduct? st, CalcResult? pt, String details) {
    TextStyle caption([Color color = WebColors.slate500]) =>
        AppFonts.mono(size: 10.5, weight: FontWeight.w600, color: color, letterSpacing: 0.8);
    return _Panel(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Estimate Summary',
                style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: _emerald50, borderRadius: BorderRadius.circular(999)),
              child: Text(
                'Live Catalogue Rate',
                style: AppFonts.body(size: 10, weight: FontWeight.w700, color: _emerald700),
              ),
            ),
          ],
        ),
        Text(
          'Calculated in real-time matching product units',
          style: AppFonts.body(size: 12, color: WebColors.textMuted),
        ),
        const SizedBox(height: 14),
        if (pt == null || st == null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _amber50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _amber200),
            ),
            child: Text(
              'Please check the input dimensions above to complete your estimate calculation.',
              style: AppFonts.body(size: 13, color: _amber700, height: 1.5),
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: WebColors.slate50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: WebColors.slate200),
            ),
            child: Column(children: [_kv('Category:', _category), if (_sub.isNotEmpty) _kv('Sub-category:', _sub)]),
          ),
          const SizedBox(height: 12),
          Text('CATALOGUE PRODUCT', style: caption(WebColors.slate400)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: WebColors.slate50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: WebColors.slate200),
            ),
            child: Row(
              children: [
                _thumb(st, 48),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        st.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.slate900),
                      ),
                      Text(
                        '₹${jsNum(st.price)} / ${st.unit}',
                        style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: WebColors.safety600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 24, color: WebColors.border),
          Text('ESTIMATED REQUIREMENT', style: caption()),
          const SizedBox(height: 2),
          Text(
            pt.displayQuantity,
            style: AppFonts.display(size: 20, weight: FontWeight.w700, color: WebColors.slate900),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: WebColors.safety50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: WebColors.safety200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('BILLING ORDER QUANTITY', style: caption(const Color(0xFF9A3412))),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: jsNum(pt.orderQuantity),
                    style: AppFonts.display(size: 26, weight: FontWeight.w800, color: WebColors.safety600),
                    children: [
                      TextSpan(
                        text: ' ${pt.orderUnit}',
                        style: AppFonts.body(size: 14, weight: FontWeight.w600, color: WebColors.slate500),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (pt.coMaterials.isNotEmpty) ...[
            const Divider(height: 24, color: WebColors.border),
            Text('RECOMMENDED CO-MATERIALS', style: caption()),
            const SizedBox(height: 6),
            for (final m in pt.coMaterials)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: WebColors.slate50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: WebColors.slate200),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.name,
                        style: AppFonts.body(size: 12, weight: FontWeight.w500, color: const Color(0xFF475569)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      m.qtyText,
                      style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.slate900),
                    ),
                  ],
                ),
              ),
          ],
          const Divider(height: 24, color: WebColors.border),
          Row(
            children: [
              Expanded(child: Text('ESTIMATED MATERIAL COST', style: caption())),
              Text('Excl. Shipping', style: AppFonts.mono(size: 10, color: WebColors.slate400)),
            ],
          ),
          Text(
            '₹${locale(pt.totalCost)}',
            style: AppFonts.mono(size: 28, weight: FontWeight.w700, color: _emerald600),
          ),
          Text(
            '= ${jsNum(pt.orderQuantity)} ${pt.orderUnit} × ₹${jsNum(st.price)}/${pt.orderUnit}',
            style: AppFonts.mono(size: 10.5, color: WebColors.slate500),
          ),
          const Divider(height: 28, color: WebColors.border),
          ElevatedButton.icon(
            onPressed: () => _addToQuote(st, pt, details),
            icon: const Icon(Icons.request_quote_outlined, size: 18),
            label: const Text('Add to Quote Request (RFQ)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _addToCart(st, pt, details),
            icon: Icon(
              _addedToCart ? Icons.check_circle_rounded : Icons.shopping_cart_outlined,
              size: 18,
              color: _addedToCart ? _emerald600 : null,
            ),
            label: Text(_addedToCart ? 'Added to Cart!' : 'Add to Cart (${jsNum(pt.orderQuantity)} ${pt.orderUnit})'),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _whatsApp, foregroundColor: Colors.white),
            onPressed: () => _shareWhatsApp(st, pt, details),
            icon: const BrandGlyph('whatsapp', size: 18),
            label: const Text('WhatsApp this Estimate'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => showCalculatorBulkQuoteSheet(
              context,
              result: pt,
              product: st,
              category: _category,
              subCategory: _sub,
              detailsText: details,
            ),
            icon: const Icon(Icons.description_outlined, size: 16),
            label: Text(
              'Request Official Bulk Quote from Sales',
              style: AppFonts.body(size: 12.5, weight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(
          k,
          style: AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.slate500),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.slate900),
          ),
        ),
      ],
    ),
  );

  Widget _thumb(CalcProduct p, double size) => Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: WebColors.slate200),
    ),
    child: AppNetworkImage(
      p.image,
      fit: BoxFit.contain,
      background: Colors.white,
      placeholderIcon: Icons.inventory_2_outlined,
    ),
  );

  // ── Actions ─────────────────────────────────────────────────────────────

  /// The mobile quote cart keeps whole quantities, so a fractional billing
  /// quantity (e.g. 1.25 Tons) is rounded up.
  static int _cartQuantity(double q) => q.isFinite && q > 0 ? q.ceil() : 1;

  CartItem _cartItem(CalcProduct st, CalcResult pt, String details, {required bool withCost}) => CartItem(
    id: st.id,
    productId: st.id,
    name: st.name,
    image: st.image,
    price: st.price,
    mrp: st.mrp != 0 ? st.mrp : st.price,
    category: _category,
    unit: pt.orderUnit.isNotEmpty ? pt.orderUnit : st.unit,
    quantity: _cartQuantity(pt.orderQuantity),
    specs: calculatedSpecs(st, pt, details, withCost: withCost),
    specsSummary: withCost
        ? 'Est. Requirement: ${pt.displayQuantity} • ${jsNum(pt.orderQuantity)} ${pt.orderUnit}'
        : 'Calculated: ${pt.displayQuantity}',
  );

  void _addToQuote(CalcProduct st, CalcResult pt, String details) {
    context.read<QuoteCart>().add(_cartItem(st, pt, details, withCost: true));
    final messenger = ScaffoldMessenger.of(context);
    leaveMaterialCalculator(context, '/cart/checkout');
    messenger.showSnackBar(
      SnackBar(content: Text('Added ${jsNum(pt.orderQuantity)} ${pt.orderUnit} of ${st.name} to Quote Request!')),
    );
  }

  void _addToCart(CalcProduct st, CalcResult pt, String details) {
    context.read<QuoteCart>().add(_cartItem(st, pt, details, withCost: false));
    setState(() => _addedToCart = true);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Added to Cart: ${jsNum(pt.orderQuantity)} ${pt.orderUnit} of ${st.name}')),
      );
    _addedTimer?.cancel();
    _addedTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _addedToCart = false);
    });
  }

  Future<void> _shareWhatsApp(CalcProduct st, CalcResult pt, String details) async {
    final text = whatsappEstimateText(
      category: _category,
      subCategory: _sub,
      product: st,
      result: pt,
      detailsText: details,
    );
    final ok = await launchUrl(
      Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'),
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open WhatsApp.')));
    }
  }
}

// ── Bulk quote ("Request Verified Bulk Quote") ──────────────────────────────

Future<void> showCalculatorBulkQuoteSheet(
  BuildContext context, {
  required CalcResult? result,
  required CalcProduct? product,
  required String category,
  required String subCategory,
  required String detailsText,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
  builder: (_) => _BulkQuoteSheet(
    result: result,
    product: product,
    category: category,
    subCategory: subCategory,
    detailsText: detailsText,
  ),
);

class _BulkQuoteSheet extends StatefulWidget {
  const _BulkQuoteSheet({
    required this.result,
    required this.product,
    required this.category,
    required this.subCategory,
    required this.detailsText,
  });

  final CalcResult? result;
  final CalcProduct? product;
  final String category;
  final String subCategory;
  final String detailsText;

  @override
  State<_BulkQuoteSheet> createState() => _BulkQuoteSheetState();
}

class _BulkQuoteSheetState extends State<_BulkQuoteSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _location;
  final _notes = TextEditingController();
  String _projectType = '';
  bool _submitting = false;
  bool _sent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final u = context.read<AuthController>().user;
    _name = TextEditingController(text: u?.fullName ?? '');
    _phone = TextEditingController(text: u?.phone ?? '');
    _location = TextEditingController(text: u == null ? '' : jsString(u.raw['location']));
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _location, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final api = context.read<ApiClient>();
    final user = context.read<AuthController>().user;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await api.post(
        '/rfqs',
        body: calculatorBulkQuoteBody(
          name: _name.text,
          phone: _phone.text,
          email: user?.email ?? '',
          location: _location.text,
          projectType: _projectType,
          notes: _notes.text,
          category: widget.category,
          subCategory: widget.subCategory,
          product: widget.product,
          result: widget.result,
          detailsText: widget.detailsText,
        ),
      );
      if (!mounted) return;
      setState(() => _sent = true);
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to submit quote request. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String? _required(String? v) => (v ?? '').trim().isEmpty ? 'Please fill out this field.' : null;

  @override
  Widget build(BuildContext context) {
    final n = widget.result;
    final r = widget.product;
    TextStyle label = AppFonts.body(size: 12.5, color: WebColors.slate500);
    TextStyle value = AppFonts.body(size: 12.5, weight: FontWeight.w700, color: WebColors.slate900);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined, size: 16, color: WebColors.safety600),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'OFFICIAL ESTIMATION',
                    style: AppFonts.body(
                      size: 11,
                      weight: FontWeight.w700,
                      color: WebColors.safety600,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: WebColors.slate500),
                  tooltip: 'Close',
                ),
              ],
            ),
            Text(
              'Request Verified Bulk Quote',
              style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              'Our estimation engineers will review your measurements and send an official discounted quote within one business hour.',
              style: AppFonts.body(size: 13, color: WebColors.textMuted, height: 1.45),
            ),
            if (n != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: WebColors.safety50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: WebColors.safety200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.check_circle_outline_rounded, size: 14, color: WebColors.safety600),
                        const SizedBox(width: 6),
                        Text(
                          'YOUR PROJECT CALCULATION SUMMARY',
                          style: AppFonts.body(size: 11, weight: FontWeight.w700, color: const Color(0xFF9A3412)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      TextSpan(
                        text: 'Category: ',
                        style: label,
                        children: [TextSpan(text: widget.category, style: value)],
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: 'Subcategory: ',
                        style: label,
                        children: [
                          TextSpan(text: widget.subCategory.isEmpty ? 'General' : widget.subCategory, style: value),
                        ],
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: 'Selected Product: ',
                        style: label,
                        children: [TextSpan(text: r?.name ?? '', style: value)],
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: 'Estimated Requirement: ',
                        style: label,
                        children: [
                          TextSpan(
                            text: n.displayQuantity.isNotEmpty
                                ? n.displayQuantity
                                : '${jsNum(n.quantityRounded)} ${r?.unit ?? ''}',
                            style: value.copyWith(color: WebColors.brand700),
                          ),
                        ],
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: 'Live Material Cost: ',
                        style: label,
                        children: [
                          TextSpan(
                            text: '₹${locale(n.totalCost)}',
                            style: value.copyWith(color: WebColors.safety600, fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text:
                                ' (@ ₹${jsNum(r?.price ?? 0)}/${n.orderUnit.isNotEmpty ? n.orderUnit : r?.unit ?? ''})',
                            style: AppFonts.body(size: 11, color: WebColors.slate400),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: const Color(0xB3FFFFFF), borderRadius: BorderRadius.circular(8)),
                      child: Text(widget.detailsText, style: AppFonts.mono(size: 11, color: const Color(0xFF475569))),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_error != null) ...[WebAlert.error(_error!), const SizedBox(height: 12)],
            const WebFieldLabel('Contact Name*'),
            TextFormField(
              controller: _name,
              style: webInputText,
              decoration: webInputDecoration(hint: 'Your full name'),
              validator: _required,
            ),
            const SizedBox(height: 12),
            const WebFieldLabel('Mobile Number*'),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              style: webInputText,
              decoration: webInputDecoration(hint: '10-digit mobile number'),
              validator: _required,
            ),
            const SizedBox(height: 12),
            const WebFieldLabel('Project / Site Delivery Location*'),
            TextFormField(
              controller: _location,
              style: webInputText,
              decoration: webInputDecoration(hint: 'e.g. Perungudi, Chennai or Erode Site'),
              validator: _required,
            ),
            const SizedBox(height: 12),
            const WebFieldLabel('Project Type'),
            _Select(
              value: _projectType,
              items: const {'': 'Select project type', ...projectTypeOptions},
              onChanged: (v) => setState(() => _projectType = v),
            ),
            const SizedBox(height: 12),
            const WebFieldLabel('Notes / Additional Requirements'),
            TextFormField(
              controller: _notes,
              minLines: 2,
              maxLines: 4,
              style: webInputText,
              decoration: webInputDecoration(
                hint: 'Add special notes, delivery timeframe, or bulk discount queries...',
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.description_outlined, size: 18),
              label: Text(_submitting ? 'Submitting Quote Request...' : 'Submit Official Quote Request'),
            ),
            if (_sent) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _emerald50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 18, color: _emerald600),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Quote request sent successfully! An RPC quotation engineer will contact you shortly.',
                        style: AppFonts.body(size: 13, weight: FontWeight.w600, color: const Color(0xFF065F46)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Small building blocks ───────────────────────────────────────────────────

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: WebColors.border),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );
}

/// `rw`: small upper-case caption above a field, with an optional hint and
/// the validation message under it.
class _Labeled extends StatelessWidget {
  const _Labeled(this.label, {required this.child, this.error, this.hint});
  final String label;
  final Widget child;
  final String? error;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label.toUpperCase(),
          style: AppFonts.body(size: 11, weight: FontWeight.w500, color: WebColors.slate500, letterSpacing: 0.5),
        ),
        const SizedBox(height: 6),
        child,
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint!, style: AppFonts.mono(size: 10.5, color: WebColors.slate500)),
        ],
        if (error != null) ...[
          const SizedBox(height: 4),
          Text(error!, style: AppFonts.body(size: 11.5, color: _errorRed)),
        ],
      ],
    ),
  );
}

/// A web-style `<select>` (value → label).
class _Select extends StatelessWidget {
  const _Select({
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.bold = false,
  });

  final String? value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final current = items.containsKey(value) ? value : null;
    return WebDropdownField<String>(
      initialValue: current,
      isExpanded: true,
      menuMaxHeight: 380,
      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: WebColors.slate400),
      style: AppFonts.body(size: 14, weight: bold ? FontWeight.w700 : FontWeight.w400, color: WebColors.slate900),
      decoration: webInputDecoration(hint: ''),
      items: [
        for (final e in items.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: enabled ? (v) => v == null ? null : onChanged(v) : null,
    );
  }
}

/// Two orange / white option buttons (component type, aggregate method).
class _Toggle extends StatelessWidget {
  const _Toggle({required this.options, required this.value, required this.onChanged});
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final e in options.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: e.key == value ? const Color(0xFFEA580C) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: e.key == value ? const Color(0xFFEA580C) : WebColors.slate200),
                ),
                child: Text(
                  e.value,
                  textAlign: TextAlign.center,
                  style: AppFonts.body(
                    size: 12.5,
                    weight: FontWeight.w700,
                    color: e.key == value ? Colors.white : WebColors.slate700,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Selected product: image, brand badge, unit and live rate.
class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product, required this.category});
  final CalcProduct product;
  final String category;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: WebColors.slate50,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: WebColors.slate200),
    ),
    child: Row(
      children: [
        Container(
          width: 60,
          height: 60,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: WebColors.slate200),
          ),
          child: AppNetworkImage(
            product.image,
            fit: BoxFit.contain,
            background: Colors.white,
            placeholderIcon: Icons.inventory_2_outlined,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: WebColors.safety100,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: WebColors.safety200),
                    ),
                    child: Text(
                      product.brand.toUpperCase(),
                      style: AppFonts.body(size: 10, weight: FontWeight.w700, color: WebColors.safety700),
                    ),
                  ),
                  Text('Unit: ${product.unit}', style: AppFonts.mono(size: 10.5, color: WebColors.slate500)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.slate900),
              ),
              Text(
                'Live Rate: ₹${jsNum(product.price)} / ${product.unit}',
                style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: _emerald600),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
