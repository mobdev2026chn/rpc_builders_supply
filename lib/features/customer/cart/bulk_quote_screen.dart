import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/catalog.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/web_form.dart';
import '../widgets/web_format.dart';
import 'quote_logic.dart';
import '../../../widgets/web_dropdown.dart';

/// "Bulk Quotation Request" — the website's bulk quotation modal (`qS`) as a
/// page: category → sub-category → product → type/grade/variant, bulk quantity
/// and unit, customer & delivery details → POST /rfqs with `quotationType: "bulk"`.
class BulkQuoteScreen extends StatefulWidget {
  const BulkQuoteScreen({super.key});

  @override
  State<BulkQuoteScreen> createState() => _BulkQuoteScreenState();
}

class _BulkQuoteScreenState extends State<BulkQuoteScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  final _email = TextEditingController();
  late final TextEditingController _doorNo;
  final _notes = TextEditingController();
  final _custom = TextEditingController();
  final _quantity = TextEditingController(text: '50');
  String _category = '';
  String _subCategory = '';
  String _productId = '';
  String _type = '';
  String _unit = 'Units';
  String _location = '';
  List<BulkCategory> _categories = const [];
  List<BulkProduct> _products = const [];
  Map<String, String> _errors = const {};
  bool _submitting = false;
  Json? _submitted;

  @override
  void initState() {
    super.initState();
    final raw = context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
    _name = TextEditingController(text: str(raw, const ['fullName', 'name']));
    _phone = TextEditingController(text: str(raw, const ['phone']));
    _doorNo = TextEditingController(text: str(raw, const ['address']));
    _location = initialBulkLocation(raw);
    final catalog = context.read<CatalogRepository>();
    Future.wait([catalog.categories(), catalog.products()]).then((res) {
      if (!mounted) return;
      final cats = [for (final c in res[0] as List<ProductCategory>) c.raw];
      final prods = [for (final p in res[1] as List<Product>) p.raw];
      final categories = bulkCategories(cats, prods);
      setState(() {
        _categories = categories;
        _products = bulkProducts(prods, categories);
      });
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _doorNo, _notes, _custom, _quantity]) {
      c.dispose();
    }
    super.dispose();
  }

  BulkProduct? get _product => _products.where((p) => p.id == _productId).firstOrNull;

  List<String> get _subcategories =>
      _categories.where((c) => c.name.toLowerCase() == _category.toLowerCase()).firstOrNull?.subcategories ?? const [];

  num get _rate => bulkUnitRate(_product, _type);

  void _onCategory(String v) => setState(() {
        _category = v;
        _subCategory = '';
        _productId = '';
        _type = '';
        _custom.clear();
      });

  void _onSubCategory(String v) => setState(() {
        _subCategory = v;
        _productId = '';
        _type = '';
        _custom.clear();
      });

  void _onProduct(String id) => setState(() {
        _productId = id;
        final p = _product;
        if (p != null) {
          if (p.unit.isNotEmpty) _unit = p.unit;
          _type = p.availableTypes.isNotEmpty ? p.availableTypes.first : (p.grade.isNotEmpty ? p.grade : p.brand);
        } else {
          _type = '';
        }
        _custom.clear();
      });

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final errors = validateBulkForm(
      category: _category,
      productId: _productId,
      quantity: _quantity.text,
      name: _name.text,
      phone: _phone.text,
      location: _location,
      doorNo: _doorNo.text,
    );
    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      showSnack(context, 'Please fix the highlighted fields before submitting.');
      return;
    }
    final body = bulkRfqBody(
      product: _product,
      category: _category,
      subCategory: _subCategory,
      type: _type,
      custom: _custom.text,
      quantity: num.parse(_quantity.text.trim()),
      unit: _unit,
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
      location: _location,
      doorNo: _doorNo.text,
      notes: _notes.text,
    );
    setState(() => _submitting = true);
    try {
      final rfq = await submitRfq(context.read<ApiClient>(), body);
      if (!mounted) return;
      final shown = rfq.isEmpty ? {...body, 'rfqNumber': 'PENDING'} : rfq;
      final number = str(shown, const ['rfqNumber']);
      showSnack(context, 'Bulk quotation request${number.isNotEmpty ? ' ($number)' : ''} submitted successfully!');
      setState(() => _submitted = shown);
    } on ApiException catch (e) {
      if (mounted) {
        showSnack(context, e.message.isEmpty ? 'Failed to submit bulk quotation request. Please try again.' : e.message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bulk Quotation Request')),
      body: _submitted != null ? _SubmittedView(rfq: _submitted!) : _form(),
    );
  }

  Widget _form() {
    final product = _product;
    final productsInCategory = bulkProductsFor(_products, _category, _subCategory);
    final types = product?.availableTypes ?? const <String>[];
    final units = [...bulkUnits, if (!bulkUnits.contains(_unit)) _unit];
    final locations = [
      ...tamilNaduDistricts,
      if (_location.isNotEmpty && !tamilNaduDistricts.contains(_location)) _location,
    ];
    final productHint = _category.isEmpty
        ? '-- Select Category First --'
        : (productsInCategory.isEmpty ? '-- No Products Found in Category --' : '-- Choose Product --');
    return AbsorbPointer(
      absorbing: _submitting,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: const Color(0xFFFCD34D)),
                ),
                child: Text('WHOLESALE / PROJECT RATES',
                    style: AppFonts.body(
                        size: 10, weight: FontWeight.w800, letterSpacing: 0.6, color: const Color(0xFFB45309))),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Text('Select products directly and get custom volume pricing with site delivery',
          //     style: AppFonts.body(size: 13, color: WebColors.textSecondary)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF5FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE9D5FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle('1. SELECT PRODUCT & SPECIFICATIONS', const Color(0xFF581C87)),
                _field('Product Category', 'selectedCategory',
                    required: true,
                    child: _select(
                      key: 'cat',
                      value: _category,
                      empty: '-- Choose Category --',
                      options: [for (final c in _categories) (c.name, c.name)],
                      onChanged: _onCategory,
                    )),
                if (_subcategories.isNotEmpty)
                  _field('Sub-Category', '',
                      child: _select(
                        key: 'sub$_category',
                        value: _subCategory,
                        empty: '-- All Sub-Categories --',
                        options: [for (final s in _subcategories) (s, s)],
                        onChanged: _onSubCategory,
                      )),
                _field('Product Name', 'selectedProductId',
                    required: true,
                    child: _select(
                      key: 'prod$_category$_subCategory',
                      value: _productId,
                      empty: productHint,
                      options: [for (final p in productsInCategory) (p.id, p.optionLabel)],
                      onChanged: _category.isEmpty || productsInCategory.isEmpty ? null : _onProduct,
                    )),
                _field('Product Type / Grade / Variant', '',
                    child: _select(
                      key: 'type$_productId$_type',
                      value: _type.isEmpty && types.isEmpty ? 'Standard Specification' : _type,
                      options: [
                        if (types.isEmpty) ('Standard Specification', 'Standard Specification'),
                        for (final t in types)
                          (t, '$t ${product!.variantRateMap[t] != null && product.variantRateMap[t] != 0 ? '(₹${_jsNum(product.variantRateMap[t]!)})' : ''}'),
                        (bulkCustomType, '+ Other / Custom Specification'),
                      ],
                      onChanged: (v) => setState(() => _type = v),
                    )),
                if (_type == bulkCustomType)
                  _field('Specify Type / Grade Details', '',
                      required: true, child: _input(_custom, '', hint: 'e.g. Fe 550D / 53 Grade / 12mm etc.')),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _field('Bulk Quantity', 'quantity',
                          required: true,
                          child: _input(_quantity, 'quantity',
                              hint: 'e.g. 50', keyboard: const TextInputType.numberWithOptions(decimal: true))),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field('Unit of Measurement', '',
                          child: _select(
                            key: 'unit$_unit',
                            value: _unit,
                            options: [for (final u in units) (u, u)],
                            onChanged: (v) => setState(() => _unit = v),
                          )),
                    ),
                  ],
                ),
                if (product != null) _estimate(product),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _sectionTitle('2. CUSTOMER & DELIVERY SITE DETAILS', WebColors.textPrimary),
          _field('Full Name', 'customerName', required: true, child: _input(_name, 'customerName', hint: 'e.g. Rajesh Kumar')),
          _field('Mobile Number', 'phone',
              required: true,
              child: _input(_phone, 'phone', hint: '10-digit phone number', keyboard: TextInputType.phone, maxLength: 10)),
          _field('Email Address (Optional)', '',
              child: _input(_email, '', hint: 'e.g. rajesh@company.com', keyboard: TextInputType.emailAddress)),
          _field('Delivery Location / City', 'locationMapping',
              required: true,
              child: _select(
                key: 'loc',
                value: _location,
                empty: '-- Select Tamil Nadu District / City --',
                options: [for (final d in locations) (d, d)],
                onChanged: (v) => setState(() {
                  _location = v;
                  _errors = {..._errors}..remove('locationMapping');
                }),
              )),
          _field('Delivery Address / Site Location / Door No.', 'doorNo',
              required: true,
              child: _input(_doorNo, 'doorNo', hint: 'Site name, street, door no., landmark, and pincode...', lines: 2)),
          _field('Special Site Requirements / Delivery Notes', '',
              child: _input(_notes, '',
                  hint: 'e.g. Crane unloading needed, specific delivery timing, GST bill details...', lines: 2)),
          const Divider(height: 20),
          for (final (icon, color, text) in const [
            (Icons.verified_user_outlined, Color(0xFF059669), 'Verified Quality & ISI Grades'),
            (Icons.local_shipping_outlined, Color(0xFF2563EB), 'Direct Site Delivery Across TN'),
            (Icons.sell_outlined, Color(0xFFD97706), 'Special Tiered Bulk Pricing'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Text(text, style: AppFonts.body(size: 11.5, color: WebColors.textSecondary)),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              OutlinedButton(onPressed: _submitting ? null : () => context.pop(), child: const Text('Cancel')),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(_submitting ? 'Submitting Request...' : 'Submit Bulk Quotation Request'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _jsNum(num v) => v == v.truncate() ? v.truncate().toString() : v.toString();

  Widget _estimate(BulkProduct p) {
    final rate = _rate;
    final total = rate * (num.tryParse(_quantity.text.trim()) ?? 0);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9D5FF)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Estimated Unit Rate: '),
              TextSpan(text: WebFmt.rupees(rate), style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ' / $_unit'),
              if (rate != p.price && p.price > 0)
                TextSpan(
                  text: '  ${WebFmt.rupees(p.price)}',
                  style: const TextStyle(
                      fontSize: 11, color: WebColors.textSubtle, decoration: TextDecoration.lineThrough),
                ),
            ]),
            style: AppFonts.body(size: 12, weight: FontWeight.w500, color: const Color(0xFF3B0764)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Text('Wholesale Slab Applicable',
                style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: const Color(0xFF047857))),
          ),
          Text('Est. Total: ${WebFmt.rupees(total)}',
              style: AppFonts.body(size: 14, weight: FontWeight.w700, color: const Color(0xFF6B21A8))),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: AppFonts.body(size: 12, weight: FontWeight.w700, letterSpacing: 0.8, color: color)),
      );

  Widget _field(String label, String errorKey, {required Widget child, bool required = false}) {
    final error = errorKey.isEmpty ? null : _errors[errorKey];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebFieldLabel(label, required: required),
          child,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(error, style: AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.danger)),
            ),
        ],
      ),
    );
  }

  Widget _input(TextEditingController c, String errorKey,
      {required String hint, TextInputType? keyboard, int lines = 1, int? maxLength}) {
    return TextField(
      controller: c,
      keyboardType: keyboard,
      minLines: lines,
      maxLines: lines,
      maxLength: maxLength,
      style: webInputText,
      onChanged: (_) => setState(() {
        if (errorKey.isNotEmpty) _errors = {..._errors}..remove(errorKey);
      }),
      decoration: webInputDecoration(hint: hint).copyWith(counterText: ''),
    );
  }

  /// A web `<select>`: [empty] is the "" option shown before a choice.
  Widget _select({
    required String key,
    required String value,
    String? empty,
    required List<(String, String)> options,
    required ValueChanged<String>? onChanged,
  }) {
    final values = options.map((o) => o.$1).toSet();
    final current = values.contains(value) ? value : (empty != null ? '' : null);
    return WebDropdownField<String>(
      key: ValueKey(key),
      initialValue: current,
      isExpanded: true,
      menuMaxHeight: 380,
      style: webInputText,
      decoration: webInputDecoration(hint: empty ?? ''),
      items: [
        if (empty != null) DropdownMenuItem(value: '', child: Text(empty, overflow: TextOverflow.ellipsis)),
        for (final (v, label) in options) DropdownMenuItem(value: v, child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged == null ? null : (v) => onChanged(v ?? ''),
    );
  }
}

/// The modal's success state.
class _SubmittedView extends StatelessWidget {
  const _SubmittedView({required this.rfq});
  final Json rfq;

  @override
  Widget build(BuildContext context) {
    final number = str(rfq, const ['rfqNumber']);
    final strong = const TextStyle(fontWeight: FontWeight.w700, color: WebColors.textPrimary);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 28),
      children: [
        Center(
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF34D399), width: 2),
            ),
            child: const Icon(Icons.check_circle_outline_rounded, size: 42, color: Color(0xFF059669)),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF3E8FF),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFE9D5FF)),
            ),
            child: Text('Bulk RFQ Reference: ${number.isEmpty ? 'Pending' : number}',
                style: AppFonts.body(size: 12, weight: FontWeight.w700, color: const Color(0xFF581C87))),
          ),
        ),
        const SizedBox(height: 14),
        Text('Bulk Quote Request Received!',
            textAlign: TextAlign.center,
            style: AppFonts.display(size: 24, weight: FontWeight.w700, color: WebColors.textPrimary)),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Thank you, '),
            TextSpan(text: str(rfq, const ['customerName']), style: strong),
            const TextSpan(text: '. Your bulk material inquiry has been registered. Our wholesale desk will reach you at '),
            TextSpan(text: str(rfq, const ['phone']), style: strong),
            const TextSpan(text: ' with discounted project rates.'),
          ]),
          textAlign: TextAlign.center,
          style: AppFonts.body(size: 14, color: WebColors.textSecondary, height: 1.55),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: WebColors.bgSurfaceMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: WebColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Requested Material Summary',
                        style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textPrimary)),
                  ),
                  Text('BULK QUOTE',
                      style: AppFonts.body(size: 12, weight: FontWeight.w800, color: const Color(0xFF9333EA))),
                ],
              ),
              const SizedBox(height: 6),
              for (final item in asJsonList(rfq['items']))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text('${str(item, const ['name'])} (${str(item, const ['specs'])})',
                            style: AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.textPrimary)),
                      ),
                      Text('${str(item, const ['quantity'])} ${str(item, const ['unit'])}',
                          style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textSecondary)),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.location_on_outlined, size: 12, color: WebColors.textSubtle),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text('Delivery: ${str(rfq, const ['location'])} — ${str(rfq, const ['deliveryAddress'])}',
                        style: AppFonts.body(size: 11, color: WebColors.textSubtle)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        OutlinedButton(onPressed: () => context.pop(), child: const Text('Done & Close')),
      ],
    );
  }
}
