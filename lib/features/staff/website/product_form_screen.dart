import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'product_form_logic.dart';
import 'product_form_widgets.dart';
import 'website_common.dart';
import 'website_repository.dart';
import '../../../widgets/web_dropdown.dart';

// Product create / edit — the live panel's form `Y5` (/admin/products/create,
// /admin/products/edit/:id): category & sub category, name, code, up to 3
// category filter fields, media (5 ordered images, PDF test report, brochure
// image, video), pricing with the GST breakdown, stock limits, offer,
// description, category / custom quote specification fields and per-option
// rates. The multipart body is built by product_form_logic.dart exactly like
// the web's submit handler.

/// Page permission the web route checks (`products-create-edit`, action create).
const kProductFormPage = 'products-create-edit';

class _FormInit {
  _FormInit({required this.categories, required this.products, this.product});
  final List<ProductCategory> categories;
  final List<WebsiteProduct> products;
  final WebsiteProduct? product;
}

/// /staff/website/products/new and /staff/website/products/:id/edit.
class ProductFormScreen extends StatelessWidget {
  const ProductFormScreen({super.key, this.productId});
  final String? productId;

  @override
  Widget build(BuildContext context) {
    final editing = productId != null;
    final title = editing ? 'Edit Product' : 'New Product';
    // The panel opens both new and edit through /admin/products/create, whose
    // route guard asks for the create right of the products-create-edit page.
    final allowed = staffPermissions(context).canCreate(kWebsiteModule, WebsiteSub.products, kProductFormPage);
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.products,
      title: title,
      child: !allowed
          ? Scaffold(
              appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
              body: const MessageView(
                icon: Icons.lock_outline_rounded,
                title: 'Access Denied',
                message:
                    'Your account does not have permission to access this section. '
                    'Please contact your Super Administrator.',
              ),
            )
          : AsyncBuilder<_FormInit>(
              load: () async {
                final repo = WebsiteRepository.of(context);
                final results = await Future.wait<Object?>([
                  repo.productCategories().catchError((_) => <ProductCategory>[]),
                  repo.products().catchError((_) => <WebsiteProduct>[]),
                  if (editing) repo.product(productId!),
                ]);
                return _FormInit(
                  categories: results[0] as List<ProductCategory>,
                  products: results[1] as List<WebsiteProduct>,
                  product: editing ? results[2] as WebsiteProduct : null,
                );
              },
              frame: (child) => Scaffold(
                appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
                body: child,
              ),
              builder: (context, init, _) => _ProductForm(init: init),
            ),
    );
  }
}

/// A filter / custom quote row: the name input plus the chosen option(s).
class _Row {
  _Row(SpecRowValue v) : key = TextEditingController(text: v.key), value = v.value, unit = v.unit;
  final TextEditingController key;
  List<String> value;
  final String unit;

  SpecRowValue get data => SpecRowValue(key: key.text, value: value, unit: unit);
}

class _RateFields {
  _RateFields(String price, String mrp)
    : price = TextEditingController(text: price),
      mrp = TextEditingController(text: mrp);
  final TextEditingController price;
  final TextEditingController mrp;

  void dispose() {
    price.dispose();
    mrp.dispose();
  }
}

class _ProductForm extends StatefulWidget {
  const _ProductForm({required this.init});
  final _FormInit init;

  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  final _form = GlobalKey<FormState>();

  /// The product being edited; null once the form switches to creating.
  WebsiteProduct? _editing;

  /// Bumped when the form is reset so pickers drop their old state.
  int _generation = 0;

  /// Product Type (web default `primary`).
  String _productType = 'primary';
  String? _category;
  String? _subCategory;
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _videoDescription = TextEditingController();
  final _price = TextEditingController();
  final _mrp = TextEditingController();
  final _stock = TextEditingController(text: '100');
  final _retail = TextEditingController();
  final _wholesale = TextEditingController();
  final _offer = TextEditingController();
  final _offerPct = TextEditingController();
  final _description = TextEditingController();
  String _unit = 'Per Piece';
  bool _taxInclusive = true;
  num _gst = 18;

  List<_Row> _specs = [];
  Map<String, List<String>> _quoteSelections = {};
  List<_Row> _quotes = [];

  /// Per-option quote rates `{spec: {option: {price, mrp}}}` (web state `ge`).
  Json _quoteRates = {};
  final _rateFields = <String, _RateFields>{};

  /// optionRates / deleted / saved brand-grade combinations of the loaded product.
  Json _loadedRates = {};
  List<String> _deleted = [];
  List<BrandGradeCombo> _combos = [];

  List<ProductImageSlot> _images = [];
  SingleMediaValue _testReport = SingleMediaValue(null);
  SingleMediaValue _brochure = SingleMediaValue(null);
  SingleMediaValue _video = SingleMediaValue(null);

  bool _saving = false;

  List<Json> get _products => [for (final p in widget.init.products) p.raw];
  List<Json> get _masterCategories => [for (final c in widget.init.categories) c.raw];
  List<Json> get _sameCategory => sameCategoryProducts(_products, _category);

  @override
  void initState() {
    super.initState();
    final p = widget.init.product;
    if (p == null) {
      _resetToBlank();
    } else {
      _load(p);
    }
  }

  /// Fills the form from a product (web `Je`).
  void _load(WebsiteProduct product) {
    final l = ProductFormLoad.of(product.raw);
    _editing = product;
    _productType = l.productType;
    _category = l.category.isEmpty ? null : l.category;
    _subCategory = l.subCategory.isEmpty ? null : l.subCategory;
    _name.text = l.productName;
    _code.text = l.productCode;
    _offer.text = l.offer;
    _offerPct.text = l.offerPercentage == null ? '' : jsNum(l.offerPercentage!);
    _price.text = l.price == null ? '' : jsNum(l.price!);
    _mrp.text = l.mrp == null ? '' : jsNum(l.mrp!);
    _taxInclusive = l.isTaxInclusive;
    _gst = l.gstPercentage;
    _stock.text = jsNum(l.stock);
    _retail.text = jsNum(l.retailStockLimit);
    _wholesale.text = jsNum(l.wholesaleStockLimit);
    _unit = l.unit;
    _description.text = l.description;
    _videoDescription.text = l.videoDescription;
    _specs = [for (final r in l.customSpecs) _Row(r)];
    _quoteSelections = {};
    _quotes = [for (final r in l.customQuotes) _Row(r)];
    _setQuoteRates(l.quoteRates);
    _loadedRates = l.optionRates;
    _deleted = l.deletedCombinations;
    _combos = l.combos;
    _images = [for (final m in l.images) ProductImageSlot.existing(m)];
    _testReport = SingleMediaValue(l.testReport);
    _brochure = SingleMediaValue(l.brochure);
    _video = SingleMediaValue(l.video);
  }

  /// The form's initial values (web `initialValues`, also "Switch to Create New").
  void _resetToBlank() {
    _editing = null;
    _productType = 'primary';
    _category = null;
    _subCategory = null;
    for (final c in [_name, _code, _price, _mrp, _retail, _wholesale, _offer, _offerPct, _description, _videoDescription]) {
      c.clear();
    }
    _stock.text = '100';
    _unit = 'Per Piece';
    _taxInclusive = true;
    _gst = 18;
    _disposeRows();
    _specs = [_Row(SpecRowValue())];
    _quoteSelections = {};
    _quotes = [];
    _setQuoteRates({});
    _loadedRates = {};
    _deleted = [];
    _combos = [];
    _images = [];
    _testReport = SingleMediaValue(null);
    _brochure = SingleMediaValue(null);
    _video = SingleMediaValue(null);
    _generation++;
  }

  /// Choosing a category starts a new product of that category (web `Ye`):
  /// every field is reset and up to three of the category's filter names are
  /// pre-filled.
  Future<void> _onCategory(String? value) async {
    if (value == null || value == _category) return;
    if (!mounted) return;
    setState(() {
      _editing = null;
      _category = value;
      _subCategory = null;
      for (final c in [_name, _code, _offer, _offerPct, _price, _mrp, _description, _videoDescription]) {
        c.clear();
      }
      _taxInclusive = true;
      _gst = 18;
      _stock.text = '100';
      _retail.text = '0';
      _wholesale.text = '0';
      _unit = 'Per Piece';
      _disposeRows();
      final names = defaultFilterNames(_products, value);
      _specs = names.isNotEmpty ? [for (final n in names) _Row(SpecRowValue(key: n))] : [_Row(SpecRowValue())];
      _quoteSelections = {};
      _quotes = [_Row(SpecRowValue())];
      _setQuoteRates({});
      _loadedRates = {};
      _deleted = [];
      _combos = [];
      _images = [];
      _testReport = SingleMediaValue(null);
      _brochure = SingleMediaValue(null);
      _video = SingleMediaValue(null);
      _generation++;
    });
  }

  void _switchToCreate() {
    setState(_resetToBlank);
    showSnack(context, 'Form cleared for creating a new product.');
  }

  /// Disposes controllers after the frame that stops showing them.
  void _disposeLater(Iterable<TextEditingController> controllers) {
    final list = controllers.toList();
    if (list.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in list) {
        c.dispose();
      }
    });
  }

  void _setQuoteRates(Json rates) {
    _disposeLater([for (final r in _rateFields.values) ...[r.price, r.mrp]]);
    _rateFields.clear();
    _quoteRates = rates;
  }

  void _disposeRows() => _disposeLater([for (final r in [..._specs, ..._quotes]) r.key]);

  @override
  void dispose() {
    for (final c in [
      _name,
      _code,
      _videoDescription,
      _price,
      _mrp,
      _stock,
      _retail,
      _wholesale,
      _offer,
      _offerPct,
      _description, //
    ]) {
      c.dispose();
    }
    for (final r in [..._specs, ..._quotes]) {
      r.key.dispose();
    }
    for (final r in _rateFields.values) {
      r.dispose();
    }
    super.dispose();
  }

  // ── Quote rates (web `Pe`) ──

  Json _rate(String spec, String option) => asJson(asJson(_quoteRates[spec])[option]);

  void _setRate(String spec, String option, String field, num? value) {
    final specRates = Map<String, dynamic>.from(asJson(_quoteRates[spec]));
    final opt = Map<String, dynamic>.from(asJson(specRates[option]));
    if (value == null) {
      opt.remove(field);
    } else {
      opt[field] = value;
    }
    specRates[option] = opt;
    _quoteRates = {..._quoteRates, spec: specRates};
  }

  _RateFields _fieldsFor(String spec, String option) => _rateFields.putIfAbsent('$spec\u0000$option', () {
    final r = _rate(spec, option);
    String text(dynamic v) => v is num ? jsNum(v) : '';
    return _RateFields(text(r['price']), text(r['mrp']));
  });

  // ── Submit (web `it`) ──

  ProductFormValues _values() => ProductFormValues(
    productType: _productType,
    category: _category ?? '',
    subCategory: _subCategory ?? '',
    name: _name.text,
    productCode: _code.text,
    price: _price.text,
    mrp: _mrp.text,
    stockQuantity: _stock.text,
    retailStockLimit: _retail.text,
    wholesaleStockLimit: _wholesale.text,
    unit: _unit,
    isTaxInclusive: _taxInclusive,
    gstPercentage: _gst,
    videoDescription: _videoDescription.text,
    description: _description.text,
    offer: _offer.text,
    offerPercentage: _offerPct.text,
    customSpecs: [for (final r in _specs) r.data],
    quoteSelections: {
      for (final g in categoryQuoteGroups(_sameCategory)) g.name: _quoteSelections[g.name] ?? const <String>[],
    },
    customQuotes: [for (final r in _quotes) r.data],
    quoteRates: _quoteRates,
    loadedOptionRates: _loadedRates,
    deletedCombinations: _deleted,
    savedCombos: _combos,
    images: _images,
    testReport: _testReport,
    brochure: _brochure,
    video: _video,
  );

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      showSnack(context, 'Please fix the highlighted fields');
      return;
    }
    setState(() => _saving = true);
    final values = _values();
    final name = values.name.trim();
    final category = values.category.trim().isEmpty ? 'General' : values.category.trim();
    final editing = _editing;
    final repo = WebsiteRepository.of(context);
    final ok = await runAction(
      context,
      () async {
        final form = await buildFormData(buildProductFormFields(values), files: buildProductFormFiles(values));
        if (editing != null) {
          await repo.updateProduct(editing.id, form);
        } else {
          await repo.createProduct(form);
        }
      },
      success: editing != null
          ? 'Product "$name" updated successfully!'
          : 'Product "$name" created under category "$category" successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  // ── File pickers ──

  Future<void> _pickPdf() async {
    try {
      final files = await pickDocuments(extensions: const ['pdf']);
      if (files.isEmpty || !mounted) return;
      if (files.first.extension != 'pdf') {
        showSnack(context, 'You can only upload PDF files!');
        return;
      }
      setState(() => _testReport.picked = files.first);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  Future<void> _pickBrochure() async {
    try {
      final files = await pickImages();
      if (files.isEmpty || !mounted) return;
      if (!files.first.isImage) {
        showSnack(context, 'You can only upload image files for brochure!');
        return;
      }
      setState(() => _brochure.picked = files.first);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  Future<void> _pickVideo() async {
    const videoTypes = ['mp4', 'mov', 'webm', 'mkv', 'ogg'];
    try {
      final files = await pickDocuments(extensions: videoTypes);
      if (files.isEmpty || !mounted) return;
      final f = files.first;
      if (!videoTypes.contains(f.extension)) {
        showSnack(context, 'You can only upload video files!');
        return;
      }
      if (await f.length() > 100 * 1024 * 1024) {
        if (mounted) showSnack(context, 'Video file size must be less than 100MB!');
        return;
      }
      if (mounted) setState(() => _video.picked = f);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    final editing = _editing;
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(editing != null ? 'Edit Product' : 'New Product')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: editing != null ? 'Update Product' : 'Save Product',
        icon: editing != null ? Icons.save_outlined : Icons.add_rounded,
        loading: _saving,
        // The web keeps the save button disabled until a category is chosen.
        onPressed: _category == null ? null : _submit,
        secondary: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Cancel'),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            _header(),
            _basicSection(),
            _specSection(),
            _mediaSection(),
            _pricingSection(),
            _quoteSection(),
            ?_quoteRatesSection(),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final c = context.panel;
    final editing = _editing;
    final name = editing == null ? '' : str(editing.raw, const ['productName', 'name']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (editing != null) ...[
            Pill('Editing: $name', color: c.info, dense: true),
            const SizedBox(height: 6),
          ],
          // Text(
          //   editing != null
          //       ? 'Updating product "$name".'
          //       : 'Select or add product category and enter product details with GST & specifications.',
          //   style: AppFonts.panel(size: 13, color: c.textMuted, height: 1.4),
          // ),
          if (editing != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _switchToCreate,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Switch to Create New'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _text(
    TextEditingController controller, {
    required String label,
    String? hint,
    String? requiredMessage,
    String? Function(String value)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
    int? maxLength,
    String? helper,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      maxLines: maxLines,
      maxLength: maxLength,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: requiredMessage != null ? '$label *' : label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        alignLabelWithHint: maxLines > 1,
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty) return requiredMessage;
        return validator?.call(value);
      },
    );
  }

  static String? _nonNegative(String v) {
    final n = num.tryParse(v.replaceAll(',', ''));
    return n == null || n < 0 ? 'Enter a valid number' : null;
  }

  Widget _basicSection() {
    final cats = productFormCategoryOptions(_masterCategories, _products);
    final current = _category;
    final categories = [...cats, if (current != null && !cats.contains(current)) current];
    final subs = productFormSubcategoryOptions(
      category: _category,
      masterCategories: _masterCategories,
      sameCategory: _sameCategory,
      editing: _editing?.raw,
    );
    final subValue = _subCategory != null && subs.contains(_subCategory) ? _subCategory : null;
    // The web's first form card has no heading.
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
            WebDropdownField<String>(
              key: ValueKey('type-$_productType-$_generation'),
              initialValue: _productType == 'primary' || _productType == 'secondary' ? _productType : null,
              isExpanded: true,
              hint: const Text('Select product type'),
              decoration: const InputDecoration(labelText: 'Product Type *'),
              items: const [
                DropdownMenuItem(value: 'primary', child: Text('Primary')),
                DropdownMenuItem(value: 'secondary', child: Text('Secondary')),
              ],
              onChanged: (v) => setState(() => _productType = v ?? _productType),
              validator: (v) => v == null ? 'Please select product type' : null,
            ),
            WebDropdownField<String>(
              key: ValueKey('cat-$_category-$_generation'),
              initialValue: current,
              isExpanded: true,
              hint: const Text('Select category'),
              decoration: const InputDecoration(labelText: 'Product Category *'),
              items: [
                for (final c in categories)
                  DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _onCategory,
              validator: (v) => v == null ? 'Please select a category' : null,
            ),
            WebDropdownField<String>(
              key: ValueKey('sub-$_category-$_subCategory-$_generation'),
              initialValue: subValue,
              isExpanded: true,
              hint: Text(
                _category == null
                    ? 'Select category first'
                    : subs.isEmpty
                    ? 'No sub categories'
                    : 'Select sub category',
              ),
              decoration: const InputDecoration(labelText: 'Sub Category'),
              items: [
                if (subValue != null) const DropdownMenuItem(value: '', child: Text('None')),
                for (final s in subs) DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _category == null || subs.isEmpty
                  ? null
                  : (v) => setState(() => _subCategory = (v ?? '').isEmpty ? null : v),
            ),
            _text(
              _name,
              label: 'Product Name',
              hint: 'e.g. Ambuja Cement Super Delux',
              requiredMessage: 'Please enter a product name',
            ),
            _text(_code, label: 'Product Code / SKU', hint: 'e.g. RPC-CEM-01'),
        ],
      ),
    );
  }

  Widget _specSection() {
    final c = context.panel;
    final same = _sameCategory;
    return FormSection(
      title: 'Category Filters & Specifications',
      icon: Icons.tune_rounded,
      trailing: Pill('Max 3', color: c.action, dense: true),
      children: [
        HintText('Filter names & single value selection for ${_category ?? 'this category'}'),
        for (var i = 0; i < _specs.length; i++) _specRow(i, same),
        if (_specs.length < 3)
          OutlinedButton.icon(
            onPressed: () => setState(() => _specs.add(_Row(SpecRowValue()))),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add Category Filter Field'),
          ),
      ],
    );
  }

  Widget _specRow(int i, List<Json> same) {
    final c = context.panel;
    final row = _specs[i];
    final key = row.key.text;
    return Container(
      key: ObjectKey(row),
      padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: row.key,
                  decoration: const InputDecoration(labelText: 'Filter Name *', hintText: 'Filter Name'),
                  onChanged: (_) => setState(() {}),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Filter name' : null,
                ),
                const SizedBox(height: 8),
                ProductOptionField(
                  key: ValueKey('spec-$i-$_generation'),
                  label: 'Value',
                  required: true,
                  values: row.value.take(1).toList(),
                  options: filterValueOptions(key, same),
                  placeholder: key.isNotEmpty ? 'Select $key...' : 'Select option...',
                  requiredMessage: 'Select option',
                  onChanged: (v) => setState(() => row.value = v),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete filter',
            onPressed: () => setState(() => _disposeLater([_specs.removeAt(i).key])),
            icon: Icon(Icons.delete_outline_rounded, color: c.danger),
          ),
        ],
      ),
    );
  }

  Widget _mediaSection() {
    return FormSection(
      title: 'Product Media',
      icon: Icons.perm_media_outlined,
      children: [
        ProductImagesField(images: _images, onChanged: (v) => setState(() => _images = v)),
        ProductSingleFileField(
          label: 'Test Report (PDF)',
          buttonLabel: 'Upload PDF Test Report',
          icon: Icons.picture_as_pdf_outlined,
          media: _testReport,
          onPick: _pickPdf,
        ),
        ProductSingleFileField(
          label: 'Brochure (Image)',
          buttonLabel: 'Upload Brochure Image',
          icon: Icons.image_outlined,
          media: _brochure,
          onPick: _pickBrochure,
        ),
        ProductSingleFileField(
          label: 'Product Video',
          buttonLabel: 'Upload Video (Max 100MB)',
          icon: Icons.movie_outlined,
          media: _video,
          onPick: _pickVideo,
        ),
        _text(
          _videoDescription,
          label: 'Video Description & Key Highlights',
          hint: 'Enter description, summary or key testing highlights shown in this product video...',
          maxLines: 2,
          maxLength: 400,
        ),
      ],
    );
  }

  Widget _pricingSection() {
    final c = context.panel;
    final price = jsNumber(_price.text.trim().isEmpty ? null : _price.text.replaceAll(',', ''));
    final tax = ProductFormTax.compute(price: price.isNaN ? 0 : price, gst: _gst, inclusive: _taxInclusive);
    const numKeyboard = TextInputType.numberWithOptions(decimal: true);
    return FormSection(
      title: 'Pricing & Tax (GST) Configuration',
      icon: Icons.currency_rupee_rounded,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _text(
                _price,
                label: 'Price / Rate (₹)',
                hint: 'e.g. 450',
                requiredMessage: 'Enter price or rate',
                keyboardType: numKeyboard,
                validator: _nonNegative,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _text(
                _mrp,
                label: 'MRP (₹) (Optional)',
                hint: 'e.g. 500',
                keyboardType: numKeyboard,
                validator: _nonNegative,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _text(
                _stock,
                label: 'Stock Quantity',
                hint: 'e.g. 100',
                requiredMessage: 'Enter stock quantity',
                keyboardType: numKeyboard,
                validator: _nonNegative,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ProductOptionField(
                key: ValueKey('unit-$_generation'),
                label: 'Unit',
                required: true,
                values: _unit.isEmpty ? const [] : [_unit],
                options: productFormUnits,
                placeholder: 'Select or add unit',
                requiredMessage: 'Please select unit',
                onChanged: (v) => setState(() => _unit = v.isEmpty ? '' : v.first),
              ),
            ),
          ],
        ),
        _text(
          _retail,
          label: 'Stock Limit for Retail',
          hint: 'e.g. 100',
          keyboardType: numKeyboard,
          validator: _nonNegative,
          helper: 'Vendors supplying retail must offer a stock quantity strictly greater than this limit',
        ),
        _text(
          _wholesale,
          label: 'Stock Limit for Wholesale',
          hint: 'e.g. 500',
          keyboardType: numKeyboard,
          validator: _nonNegative,
          helper: 'Vendors supplying wholesale must offer a stock quantity strictly greater than this limit',
        ),
        PanelSwitchTile(
          label: 'Tax Type',
          subtitle: _taxInclusive ? 'Tax Inclusive (Price includes GST)' : 'Tax Exclusive (GST extra)',
          value: _taxInclusive,
          onChanged: (v) => setState(() => _taxInclusive = v),
        ),
        WebDropdownField<num>(
          key: ValueKey('gst-$_gst-$_generation'),
          initialValue: _gst,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'GST Rate (%)'),
          items: [
            for (final g in [...productFormGstOptions.keys, if (!productFormGstOptions.containsKey(_gst)) _gst])
              DropdownMenuItem(
                value: g,
                child: Text(productFormGstOptions[g] ?? '${jsNum(g)}%', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => _gst = v ?? 18),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            children: [
              _taxLine('Base Rate (Excl. Tax):', tax.baseRate),
              _taxLine('CGST (${jsNum(tax.cgstPercent)}%):', tax.cgstAmount),
              _taxLine('SGST (${jsNum(tax.sgstPercent)}%):', tax.sgstAmount),
              const Divider(height: 14),
              _taxLine('Total GST Amount:', tax.totalTax, total: true),
            ],
          ),
        ),
        _text(_offer, label: 'Offer / Discount Tag', hint: 'e.g. Festive Offer (Optional)'),
        _text(
          _offerPct,
          label: 'Offer Discount (%)',
          hint: 'e.g. 10',
          keyboardType: numKeyboard,
          validator: (v) {
            final n = num.tryParse(v);
            return n == null || n < 0 || n > 100 ? 'Enter 0–100' : null;
          },
        ),
        _text(
          _description,
          label: 'Description',
          hint: 'Enter product description, features, or notes…',
          maxLines: 3,
          maxLength: 500,
        ),
      ],
    );
  }

  Widget _taxLine(String label, num value, {bool total = false}) {
    final c = context.panel;
    final style = total
        ? AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.success)
        : AppFonts.panel(size: 12.5, color: c.textMuted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(
            '₹${jsNum(value)}',
            style: total ? style : AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _quoteSection() {
    final c = context.panel;
    final groups = categoryQuoteGroups(_sameCategory);
    return FormSection(
      title: 'Quote Specification Fields',
      icon: Icons.request_quote_outlined,
      trailing: _category == null ? null : Pill('$_category Quote', color: c.info, dense: true),
      children: [
        if (groups.isNotEmpty)
          for (final g in groups)
            ProductOptionField(
              key: ValueKey('quote-${g.name}-$_generation'),
              label: g.name,
              multiple: true,
              values: _quoteSelections[g.name] ?? const [],
              options: g.options,
              placeholder: 'Select ${g.name}',
              onChanged: (v) => setState(() => _quoteSelections = {..._quoteSelections, g.name: v}),
            )
        else
          HintText(
            _category != null
                ? 'No predefined quote specifications for "$_category". You can add custom quote specifications below.'
                : 'Select a category above to load its specific quote specification fields.',
          ),
        Text(
          'Additional Custom Quote Specifications',
          style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textSecondary),
        ),
        for (var i = 0; i < _quotes.length; i++)
          Container(
            key: ObjectKey(_quotes[i]),
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            decoration: BoxDecoration(
              color: c.bgMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _quotes[i].key,
                        decoration: const InputDecoration(
                          labelText: 'Quote Field Name',
                          hintText: 'Quote Field Name (e.g. Delivery Window)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      ProductOptionField(
                        key: ValueKey('cquote-$i-$_generation'),
                        label: 'Options',
                        multiple: true,
                        values: _quotes[i].value,
                        options: const [],
                        placeholder: 'Select or type & add options...',
                        onChanged: (v) => setState(() => _quotes[i].value = v),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: () => setState(() => _disposeLater([_quotes.removeAt(i).key])),
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _quotes.add(_Row(SpecRowValue()))),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Custom Quote Specification Field'),
        ),
      ],
    );
  }

  Widget? _quoteRatesSection() {
    final groups = quoteRateGroups(
      {
        for (final g in categoryQuoteGroups(_sameCategory))
          if ((_quoteSelections[g.name] ?? const []).isNotEmpty) g.name: _quoteSelections[g.name]!,
      },
      [for (final r in _quotes) r.data],
    );
    if (groups.isEmpty) return null;
    final c = context.panel;
    final priceDefault = _numberOrZero(_price.text);
    final mrpText = _mrp.text.trim();
    final mrpDefault = mrpText.isNotEmpty ? mrpText : jsNum(priceDefault);
    return FormSection(
      title: 'Quote Specification Rates (Base Rate & MRP)',
      icon: Icons.price_change_outlined,
      trailing: Pill('Per Option Pricing', color: c.success, dense: true),
      children: [
        const HintText(
          'Assign custom Base Rate and MRP Rate for specific quote options (e.g. XL, L, M). On the website product '
          'detail page, these appear as clickable filter buttons that dynamically update rates.',
        ),
        for (final g in groups)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            g.name,
                            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          Pill(
                            '${g.options.length} ${g.options.length == 1 ? 'Option' : 'Options'}',
                            color: c.info,
                            dense: true,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _fillDefaultRates(g),
                      child: const Text('Fill Default Rates'),
                    ),
                  ],
                ),
                for (final o in g.options) _rateRow(g.name, o, jsNum(priceDefault), mrpDefault),
              ],
            ),
          ),
      ],
    );
  }

  static num _numberOrZero(String text) {
    final n = jsNumber(text.trim().isEmpty ? null : text.replaceAll(',', ''));
    return n.isNaN ? 0 : n;
  }

  void _fillDefaultRates(OptionGroup g) {
    final t = _numberOrZero(_price.text);
    final m = _numberOrZero(_mrp.text);
    final n = m != 0 ? m : t;
    setState(() {
      for (final o in g.options) {
        _setRate(g.name, o, 'price', t);
        _setRate(g.name, o, 'mrp', n);
        final f = _fieldsFor(g.name, o);
        f.price.text = jsNum(t);
        f.mrp.text = jsNum(n);
      }
    });
    showSnack(context, 'Applied default rates to all ${g.name} options');
  }

  Widget _rateRow(String spec, String option, String priceDefault, String mrpDefault) {
    final c = context.panel;
    final r = _rate(spec, option);
    final configured = jsNumber(r['price']) > 0 || jsNumber(r['mrp']) > 0;
    final f = _fieldsFor(spec, option);
    num? parse(String v) => v.trim().isEmpty ? null : jsNumber(v.replaceAll(',', ''));
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(child: Pill(option, color: const Color(0xFF7C3AED), dense: true)),
              if (configured) ...[const SizedBox(width: 6), Pill('Configured', color: c.success, dense: true)],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: f.price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Base Rate (₹):', hintText: '₹ Base (Def: $priceDefault)'),
                  onChanged: (v) => setState(() => _setRate(spec, option, 'price', parse(v))),
                  validator: (v) => (v ?? '').trim().isEmpty ? null : _nonNegative(v!.trim()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: f.mrp,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'MRP Rate (₹):', hintText: '₹ MRP (Def: $mrpDefault)'),
                  onChanged: (v) => setState(() => _setRate(spec, option, 'mrp', parse(v))),
                  validator: (v) => (v ?? '').trim().isEmpty ? null : _nonNegative(v!.trim()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
