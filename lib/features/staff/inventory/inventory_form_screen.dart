import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../vendors/module_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Create / Edit Inventory Item — the live web's item modal (bundle c2e):
// an optional company sales product to source the item from, then
// 1. Core Item Information, 2. Classification & Specifications,
// 3. Stock Tracking & Warehouse Levels, 4. Taxation, Image & Remarks.
// Masters (category, subcategory, brand, unit, stock point, GST) can be added
// inline by the super admin only, like the web.
// ═══════════════════════════════════════════════════════════════════════════

const _addNew = '\u0000add';

/// Formats a number the way an antd InputNumber shows it.
String _n(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

class InventoryFormScreen extends StatefulWidget {
  const InventoryFormScreen({super.key, this.itemId});
  final String? itemId;

  @override
  State<InventoryFormScreen> createState() => _InventoryFormScreenState();
}

class _InventoryFormScreenState extends State<InventoryFormScreen> {
  bool get _isEdit => (widget.itemId ?? '').isNotEmpty;
  late final InventoryRepository _repo = InventoryRepository.of(context);
  final _formKey = GlobalKey<FormState>();

  bool _loading = true;
  Object? _loadError;
  bool _saving = false;
  String? _error;
  StockItem? _editing;

  List<InventoryCategory> _categories = const [];
  List<String> _brands = const [];
  List<String> _stockPoints = const [];
  List<String> _units = defaultUnits;
  List<(num, String)> _gst = defaultGstRates;

  // Company sales product (optional source).
  List<SourceCompany>? _companies;
  bool _companiesLoading = false;
  String? _companyId;
  List<CompanyProduct> _products = const [];
  bool _productsLoading = false;
  String? _productId;
  final _unitPrice = TextEditingController();

  final _sku = TextEditingController();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _specification = TextEditingController();
  final _opening = TextEditingController(text: '0');
  final _min = TextEditingController(text: '0');
  final _reorder = TextEditingController(text: '0');
  final _max = TextEditingController(text: '0');
  final _remarks = TextEditingController();
  String _type = 'Inward';
  String _category = '';
  String? _categoryId;
  String _subcategory = '';
  String _brand = '';
  String _unit = 'Nos';
  String _stockPoint = 'Main Yard';
  String _status = 'Active';
  num _gstRate = 18;
  String _image = '';
  List<PickedUpload> _newImage = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _sku,
      _name,
      _description,
      _specification,
      _opening,
      _min,
      _reorder,
      _max,
      _remarks,
      _unitPrice,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<T> _safe<T>(Future<T> f, T fallback) async {
    try {
      return await f;
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final itemFuture = _isEdit ? _repo.item(widget.itemId!) : null;
      final results = await Future.wait<Object?>([
        _safe(_repo.categories(), const <InventoryCategory>[]),
        _safe(_repo.brands(), const <String>[]),
        _safe(_repo.stockPoints(), const <String>[]),
        _safe(_repo.units(), const <String>[]),
        _safe(_repo.gstRates(), const <(num, String)>[]),
        ?itemFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<InventoryCategory>;
        _brands = results[1] as List<String>;
        _stockPoints = results[2] as List<String>;
        // The UOM master first, then the built-in units (deduplicated).
        _units = {...results[3] as List<String>, ...defaultUnits}.where((u) => u.isNotEmpty).toList();
        final gst = results[4] as List<(num, String)>;
        if (gst.isNotEmpty) _gst = gst;
        if (_isEdit) _fill(results[5] as StockItem);
        _loading = false;
      });
      if (_companyId != null) {
        _loadCompanies();
        _loadProducts(_companyId!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  void _fill(StockItem i) {
    _editing = i;
    _sku.text = i.sku;
    _name.text = i.name;
    _type = i.inventoryType == 'Outward' ? 'Outward' : 'Inward';
    _category = i.category;
    _categoryId = i.categoryId.isEmpty ? null : i.categoryId;
    _subcategory = i.subcategory;
    _description.text = i.description;
    _brand = i.brand;
    _specification.text = i.specification;
    _unit = i.unit;
    _stockPoint = i.stockPoint;
    _opening.text = _n(i.openingDisplay);
    _min.text = _n(i.minStock);
    _reorder.text = _n(i.reorderLevel);
    _max.text = _n(i.maxStock);
    _gstRate = i.gstRate ?? 18;
    _remarks.text = i.remarks;
    _status = i.status == 'Inactive' ? 'Inactive' : 'Active';
    _image = i.image;
    final company = i.raw['company'] ?? i.raw['companyId'];
    final companyId = company is Map ? '${company['_id'] ?? company['id'] ?? ''}' : '${company ?? ''}';
    _companyId = companyId.isEmpty ? null : companyId;
    final productId = '${i.raw['companyProductId'] ?? ''}';
    _productId = productId.isEmpty ? null : productId;
    if (i.raw['unitPrice'] != null) _unitPrice.text = _n(i.unitPrice);
  }

  num _num(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;

  InventoryCategory? _categoryNamed(String name) {
    for (final c in _categories) {
      if (c.name.toLowerCase() == name.toLowerCase()) return c;
    }
    return null;
  }

  SourceCompany? get _company {
    for (final c in _companies ?? const <SourceCompany>[]) {
      if (c.id == _companyId || c.companyId == _companyId) return c;
    }
    return null;
  }

  CompanyProduct? get _product => _products.where((p) => p.id == _productId).firstOrNull;

  /// The chosen company; before the list loads, an edited item's own company name.
  String get _companyLabel {
    if (_companyId == null) return '';
    final c = _company;
    if (c != null) return c.label;
    final own = _editing?.companyName ?? '';
    return own.isNotEmpty ? own : _companyId!;
  }

  // ─── Company sales product ───────────────────────────────────────────────

  Future<void> _loadCompanies() async {
    if (_companies != null || _companiesLoading) return;
    setState(() => _companiesLoading = true);
    final list = await _safe(_repo.companies(), const <SourceCompany>[]);
    if (!mounted) return;
    setState(() {
      _companies = list;
      _companiesLoading = false;
    });
  }

  Future<void> _loadProducts(String companyId) async {
    setState(() {
      _productsLoading = true;
      _products = const [];
    });
    final list = await _safe(_repo.companyProducts(companyId), const <CompanyProduct>[]);
    if (!mounted || _companyId != companyId) return;
    setState(() {
      _products = list;
      _productsLoading = false;
    });
  }

  Future<void> _pickCompany() async {
    await _loadCompanies();
    if (!mounted) return;
    final res = await pickOne<SourceCompany>(
      context,
      title: 'Select Company',
      options: _companies ?? const [],
      label: (c) => c.label,
      selected: _company,
      clearLabel: 'None',
    );
    if (res == null || !mounted) return;
    // Changing the company clears the product, the received quantity and the rate.
    setState(() {
      _companyId = res.value?.id;
      _productId = null;
      _products = const [];
      _opening.text = '0';
      _unitPrice.clear();
    });
    if (_companyId != null) _loadProducts(_companyId!);
  }

  Future<void> _pickProduct() async {
    final res = await pickOne<CompanyProduct>(
      context,
      title: 'Company Sales Product',
      options: _products,
      label: (p) => p.label,
      selected: _product,
      clearLabel: 'None',
    );
    if (res == null || !mounted) return;
    final p = res.value;
    if (p == null) {
      setState(() {
        _productId = null;
        _unitPrice.clear();
      });
      return;
    }
    // The web fills the item from the catalogue product.
    final brand = p.brand.isEmpty ? 'PRD' : p.brand;
    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    setState(() {
      _productId = p.id;
      if (_sku.text.isEmpty) {
        _sku.text = '${(brand.length > 3 ? brand.substring(0, 3) : brand).toUpperCase()}-${stamp.substring(stamp.length - 4)}';
      }
      _name.text = p.name;
      _category = p.category;
      _subcategory = p.subCategory;
      _brand = p.brand;
      _unit = p.unit.isEmpty ? 'Nos' : p.unit;
      _specification.text = p.specification;
      _description.text = p.description;
      if (!_isEdit) _opening.text = '0';
      _unitPrice.text = _n(p.rate);
      _remarks.text = 'Sourced from Company: ${_company?.name ?? 'Company'} (Catalog Item: ${p.name})';
      if (p.category.isNotEmpty) {
        final cat = _categoryNamed(p.category);
        _categoryId = cat?.id;
      }
    });
    showSnack(context, 'Loaded details from company product "${p.name}"');
  }

  // ─── Pickers with inline "add new" (super admin) ─────────────────────────

  Future<void> _pick({
    required String title,
    required List<String> options,
    required String current,
    required ValueChanged<String> onPicked,
    Future<String> Function(String name)? create,
    String addLabel = '+ Add new',
    String prompt = 'Name',
    bool clearable = true,
  }) async {
    final res = await pickOne<String>(
      context,
      title: title,
      options: [
        ...{...options, if (current.isNotEmpty) current},
        if (create != null) _addNew,
      ],
      label: (s) => s == _addNew ? addLabel : s,
      selected: current.isEmpty ? null : current,
      clearLabel: clearable ? 'None' : null,
    );
    if (res == null || !mounted) return;
    if (res.value != _addNew) {
      setState(() => onPicked(res.value ?? ''));
      return;
    }
    final name = (await promptName(context, title: title, label: prompt))?.trim() ?? '';
    if (name.isEmpty || !mounted || create == null) return;
    try {
      final saved = await create(name);
      if (!mounted) return;
      setState(() => onPicked(saved));
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _pickGst(bool canAdd) async {
    final res = await pickOne<(num, String)>(
      context,
      title: 'GST / Tax Rate',
      options: [..._gst, if (canAdd) (-1, '+ Add GST rate')],
      label: (g) => g.$2,
      selected: _gst.where((g) => g.$1 == _gstRate).firstOrNull,
    );
    if (res == null || res.value == null || !mounted) return;
    if (res.value!.$1 >= 0) {
      setState(() => _gstRate = res.value!.$1);
      return;
    }
    final text = await promptName(context, title: 'New GST %', label: 'New GST % (e.g. 18)');
    final rate = num.tryParse(text?.trim() ?? '');
    if (!mounted || text == null) return;
    if (rate == null || rate < 0 || rate > 100) {
      showErrorSnack(context, ApiException('Please enter a valid GST percentage (0 - 100)'));
      return;
    }
    final ok = await runAction(
      context,
      () => _repo.createGstRate(rate),
      success: 'GST rate "${_n(rate)}% GST" added!',
    );
    if (!ok || !mounted) return;
    setState(() {
      _gst = [..._gst, (rate, '${_n(rate)}% GST')];
      _gstRate = rate;
    });
  }

  // ─── Save ────────────────────────────────────────────────────────────────

  String? _levelsError() {
    final min = _num(_min), reorder = _num(_reorder), max = _num(_max);
    if (min > 0 && reorder > 0 && reorder < min) {
      return 'Reorder level (${_n(reorder)}) cannot be less than Minimum Stock level (${_n(min)}).';
    }
    if (max > 0 && reorder > 0 && max < reorder) {
      return 'Maximum stock level (${_n(max)}) cannot be less than Reorder level (${_n(reorder)}).';
    }
    if (max > 0 && min > 0 && max < min) {
      return 'Maximum stock level (${_n(max)}) cannot be less than Minimum Stock level (${_n(min)}).';
    }
    return null;
  }

  String? _required(String value, String message) => value.trim().isEmpty ? message : null;

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final fieldsOk = _formKey.currentState!.validate();
    final missing =
        _required(_category, 'Please select or add a category') ??
        _required(_unit, 'Please select unit') ??
        _required(_stockPoint, 'Please select or add Stock Point');
    if (!fieldsOk || missing != null) {
      setState(() => _error = 'Please fix the validation errors in the form.');
      return;
    }
    final levels = _levelsError();
    if (levels != null) {
      setState(() => _error = levels);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final gstLabel = _gst.where((g) => g.$1 == _gstRate).firstOrNull?.$2 ?? '${_n(_gstRate)}% GST';
    final company = _company;
    final unitPrice = num.tryParse(_unitPrice.text.trim());
    final fields = <String, dynamic>{
      if (_isEdit) 'id': widget.itemId,
      'sku': _sku.text.trim(),
      'name': _name.text.trim(),
      'inventoryType': _type,
      'category': _category,
      'categoryId': _categoryId,
      'subcategory': _subcategory,
      'description': _description.text,
      'brand': _brand,
      'specification': _specification.text,
      'unit': _unit.isEmpty ? 'Nos' : _unit,
      'stockPoint': _stockPoint.isEmpty ? 'Main Yard' : _stockPoint,
      'openingStock': _num(_opening),
      'minStockLevel': _num(_min),
      'reorderLevel': _num(_reorder),
      'maxStockLevel': _num(_max),
      'gstRate': _gstRate,
      'gstLabel': gstLabel,
      'unitPrice': ?unitPrice,
      'company': company?.id ?? _companyId,
      'companyId': company == null || company.companyId.isEmpty ? null : company.companyId,
      'companyName': company == null || company.name.isEmpty ? null : company.name,
      'companyProductId': _productId,
      'isCompanyProduct': _companyId != null && _productId != null,
      'remarks': _remarks.text,
      'status': _status,
      if (_newImage.isEmpty) 'image': _image,
    };
    final name = _name.text.trim();
    try {
      await _repo.saveItem(fields, id: widget.itemId, image: _newImage.isEmpty ? null : _newImage.first);
      if (!mounted) return;
      showSnack(
        context,
        _isEdit ? 'Inventory item "$name" updated successfully!' : 'Inventory item "$name" created successfully!',
      );
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : 'Failed to save inventory item';
      });
    }
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final access = InventoryAccess(staffPermissions(context));
    final allowed = _isEdit ? access.canUpdate : access.canCreate;
    final e = _editing;
    final title = !_isEdit
        ? 'Create Inventory Item'
        : 'Edit Inventory Item${e == null ? '' : ' (${e.sku.isNotEmpty ? e.sku : e.name})'}';
    return RequireAccess(
      module: ModuleKeys.inventory,
      title: title,
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(title, overflow: TextOverflow.ellipsis)),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: !allowed
            ? MessageView(
                icon: Icons.lock_outline_rounded,
                title: 'Not allowed',
                message: _isEdit
                    ? 'You do not have permission to edit inventory items.'
                    : 'You do not have permission to add inventory items.',
              )
            : _loading
            ? const LoadingView()
            : _loadError != null
            ? MessageView.error(_loadError!, onRetry: _load)
            : _form(access.canAddMasters),
        bottomNavigationBar: !allowed || _loading || _loadError != null
            ? null
            : SubmitBar(
                label: _isEdit ? 'Update Inventory' : 'Create Inventory Item',
                loading: _saving,
                onPressed: _save,
              ),
      ),
    );
  }

  Widget _form(bool canAdd) {
    final c = context.panel;
    final cat = _categoryNamed(_category);
    final subOptions = cat?.subcategories ?? const <String>[];
    final min = _num(_min), reorder = _num(_reorder), max = _num(_max);
    final sourced = _productId != null && !_isEdit;
    final product = _product;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (_error != null) ...[FormErrorBox(_error!), const SizedBox(height: 12)],
          FormSection(
            title: 'Source from Company Sales Product (Optional)',
            icon: Icons.storefront_outlined,
            children: [
              Text(
                'Choose a company to auto-fill material name, category, brand, and specifications',
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
              PickerField(
                label: 'Select Company',
                value: _companyLabel,
                icon: Icons.business_outlined,
                hint: _companiesLoading ? 'Loading companies…' : 'Choose company (e.g. ABC Infra)',
                onTap: _pickCompany,
              ),
              PickerField(
                label: 'Company Sales Product',
                value: product?.label ?? '',
                icon: Icons.inventory_outlined,
                enabled: _companyId != null && _products.isNotEmpty,
                hint: _companyId == null
                    ? 'Select company first'
                    : _productsLoading
                    ? 'Loading products…'
                    : _products.isEmpty
                    ? 'No catalog products registered for this company'
                    : 'Select product to auto-fill',
                onTap: _pickProduct,
              ),
              PanelTextField(
                controller: _unitPrice,
                label: 'Purchase Unit Rate',
                hint: 'Select a company product',
                icon: Icons.currency_rupee_rounded,
                enabled: _productId != null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
            ],
          ),
          FormSection(
            title: '1. Core Item Information',
            icon: Icons.inventory_2_outlined,
            children: [
              PanelTextField(
                controller: _sku,
                label: 'Item Code / SKU (Unique)',
                required: true,
                icon: Icons.qr_code_rounded,
                hint: 'e.g. SKU-STL-001',
                validator: (v) => v.trim().isEmpty ? 'Please enter unique Item Code / SKU' : null,
              ),
              PanelTextField(
                controller: _name,
                label: 'Item Name',
                required: true,
                icon: Icons.label_outline_rounded,
                hint: 'e.g. TMT Steel Rebar Fe 550D',
                validator: (v) => v.trim().isEmpty ? 'Please enter Item Name' : null,
              ),
              PanelDropdown<String>(
                key: ValueKey('type-$_type'),
                label: 'Inventory Type',
                required: true,
                value: _type,
                items: const ['Inward', 'Outward'],
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
            ],
          ),
          FormSection(
            title: '2. Classification & Specifications',
            icon: Icons.category_outlined,
            children: [
              PickerField(
                label: 'Category',
                required: true,
                value: _category,
                icon: Icons.category_outlined,
                hint: 'Select or add category',
                onTap: () => _pick(
                  title: 'Category',
                  options: _categories.map((c) => c.name).where((s) => s.isNotEmpty).toList(),
                  current: _category,
                  clearable: false,
                  addLabel: '+ Add',
                  prompt: 'New category',
                  onPicked: (v) {
                    _category = v;
                    _categoryId = _categoryNamed(v)?.id;
                    _subcategory = '';
                  },
                  create: canAdd
                      ? (name) async {
                          final saved = await _repo.createCategory(name);
                          _categories = await _safe(_repo.categories(), _categories);
                          if (mounted) showSnack(context, 'Category "$saved" created successfully!');
                          return saved;
                        }
                      : null,
                ),
              ),
              PickerField(
                label: 'Subcategory',
                value: _subcategory,
                icon: Icons.account_tree_outlined,
                enabled: _category.isNotEmpty,
                hint: _category.isEmpty ? 'Select a Category first' : 'Select or add subcategory',
                onTap: () => _pick(
                  title: 'Subcategory',
                  options: subOptions,
                  current: _subcategory,
                  addLabel: '+ Add',
                  prompt: 'New subcategory',
                  onPicked: (v) => _subcategory = v,
                  create: canAdd
                      ? (name) async {
                          final parent = _categoryId ?? _categoryNamed(_category)?.id;
                          if (parent == null || parent.isEmpty) {
                            throw ApiException('Please select a valid parent Category first.');
                          }
                          await _repo.addSubcategory(parent, name);
                          _categories = await _safe(_repo.categories(), _categories);
                          if (mounted) showSnack(context, 'Subcategory "$name" added!');
                          return name;
                        }
                      : null,
                ),
              ),
              PickerField(
                label: 'Brand',
                value: _brand,
                icon: Icons.verified_outlined,
                hint: 'Select or add brand',
                onTap: () => _pick(
                  title: 'Brand',
                  options: _brands,
                  current: _brand,
                  addLabel: '+ Add',
                  prompt: 'New brand',
                  onPicked: (v) => _brand = v,
                  create: canAdd
                      ? (name) async {
                          final saved = await _repo.createBrand(name);
                          _brands = {..._brands, saved}.toList();
                          if (mounted) showSnack(context, 'Brand "$saved" added!');
                          return saved;
                        }
                      : null,
                ),
              ),
              PanelTextField(
                controller: _specification,
                label: 'Specification',
                icon: Icons.straighten_rounded,
                hint: 'e.g. 12mm Diameter, Grade Fe 550D, 12 Meter length',
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: PickerField(
                      label: 'Unit of Measurement',
                      required: true,
                      value: _unit,
                      icon: Icons.scale_outlined,
                      hint: 'Select or add unit',
                      onTap: () => _pick(
                        title: 'Unit of Measurement',
                        options: _units,
                        current: _unit,
                        clearable: false,
                        addLabel: '+ Add',
                        prompt: 'New unit (e.g. Kg, Bags)',
                        onPicked: (v) => _unit = v,
                        create: canAdd
                            ? (name) async {
                                final saved = await _repo.createUnit(name);
                                _units = {..._units, saved}.toList();
                                if (mounted) showSnack(context, 'Unit "$saved" added!');
                                return saved;
                              }
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PanelDropdown<String>(
                      key: ValueKey('status-$_status'),
                      label: 'Status (Fixed)',
                      required: true,
                      value: _status,
                      items: const ['Active', 'Inactive'],
                      onChanged: (v) => setState(() => _status = v ?? _status),
                    ),
                  ),
                ],
              ),
              PanelTextField(
                controller: _description,
                label: 'Description',
                maxLines: 2,
                icon: Icons.notes_rounded,
                hint: 'Detailed description of the inventory item...',
              ),
            ],
          ),
          FormSection(
            title: '3. Stock Tracking & Warehouse Levels',
            icon: Icons.warehouse_outlined,
            children: [
              PickerField(
                label: 'Stock Point / Warehouse',
                required: true,
                value: _stockPoint,
                icon: Icons.warehouse_outlined,
                hint: 'Select or add stock point',
                onTap: () => _pick(
                  title: 'Stock Point / Warehouse',
                  options: _stockPoints,
                  current: _stockPoint,
                  clearable: false,
                  addLabel: '+ Add',
                  prompt: 'New stock point / yard',
                  onPicked: (v) => _stockPoint = v,
                  create: canAdd
                      ? (name) async {
                          final saved = await _repo.createStockPoint(name);
                          _stockPoints = {..._stockPoints, saved}.toList();
                          if (mounted) showSnack(context, 'Stock point "$saved" created!');
                          return saved;
                        }
                      : null,
                ),
              ),
              _numField(
                _opening,
                sourced ? 'Received Quantity' : 'Opening Stock',
                Icons.inventory_outlined,
                'Enter opening stock',
                helper: sourced
                    ? 'Recording a positive quantity creates a stock-in movement and a company sales record.'
                    : null,
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _numField(_min, 'Min Stock Level', null, 'Enter min stock')),
                  const SizedBox(width: 8),
                  Expanded(child: _numField(_reorder, 'Reorder Level', null, 'Enter reorder level')),
                  const SizedBox(width: 8),
                  Expanded(child: _numField(_max, 'Max Stock Level', null, 'Enter max stock')),
                ],
              ),
              if (min > 0 && reorder > 0 && reorder < min)
                _warning(
                  'Warning: Reorder Level (${_n(reorder)}) should be greater than or equal to Minimum Stock Level '
                  '(${_n(min)}).',
                ),
              if (max > 0 && reorder > 0 && max < reorder)
                _warning(
                  'Warning: Maximum Stock Level (${_n(max)}) should be greater than or equal to Reorder Level '
                  '(${_n(reorder)}).',
                ),
            ],
          ),
          FormSection(
            title: '4. Taxation, Image & Remarks',
            icon: Icons.receipt_long_outlined,
            children: [
              PickerField(
                label: 'GST / Tax Rate',
                value: _gst.where((g) => g.$1 == _gstRate).firstOrNull?.$2 ?? _n(_gstRate),
                icon: Icons.percent_rounded,
                hint: 'Select or add GST rate',
                onTap: () => _pickGst(canAdd),
              ),
              PanelTextField(
                controller: _remarks,
                label: 'Remarks',
                maxLines: 2,
                icon: Icons.comment_outlined,
                hint: 'Internal handling or storage remarks',
              ),
              Text(
                'Item Image',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
              FilePickField(
                label: 'PNG, JPG, WebP up to 5MB',
                imagesOnly: true,
                multiple: false,
                picked: _newImage,
                onPicked: _pickImage,
                existingUrls: _image.isEmpty || _newImage.isNotEmpty ? const [] : [_image],
                onRemoveExisting: (_) => setState(() => _image = ''),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The web's upload check: PNG / JPG / WebP images under 5 MB.
  Future<void> _pickImage(List<PickedUpload> files) async {
    if (files.isEmpty) {
      setState(() => _newImage = files);
      return;
    }
    final f = files.first;
    if (!const {'png', 'jpg', 'jpeg', 'webp'}.contains(f.extension)) {
      showErrorSnack(context, ApiException('You can only upload image files (JPG, PNG, WebP)!'));
      return;
    }
    final size = await f.file.length();
    if (!mounted) return;
    if (size / 1024 / 1024 >= 5) {
      showErrorSnack(context, ApiException('Image must be smaller than 5MB!'));
      return;
    }
    setState(() => _newImage = [f]);
  }

  Widget _warning(String text) {
    final c = context.panel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.warning_amber_rounded, size: 16, color: c.danger),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: AppFonts.panel(size: 12, color: c.danger))),
      ],
    );
  }

  Widget _numField(TextEditingController ctrl, String label, IconData? icon, String requiredMessage, {String? helper}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelTextField(
          controller: ctrl,
          label: label,
          required: true,
          icon: icon,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            if (v.trim().isEmpty) return requiredMessage;
            final n = num.tryParse(v.trim());
            return n == null || n < 0 ? requiredMessage : null;
          },
          onChanged: (_) => setState(() {}),
        ),
        if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(helper, style: AppFonts.panel(size: 11.5, color: context.panel.textMuted)),
          ),
      ],
    );
  }
}
