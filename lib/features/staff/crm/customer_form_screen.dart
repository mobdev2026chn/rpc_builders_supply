import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/map_location_picker.dart';
import '../widgets/panel_form.dart';
import 'crm_core_repository.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'crm_web_fields.dart';
import 'customers_list_logic.dart';
import '../../../widgets/web_dropdown.dart';

// Add / Edit Customer — the live web form q$ (AddCustomer.jsx): fields,
// defaults, validation messages, Customer Category / Type, the Live
// Marketing block, Company Name, Product Category Type, Additional Contacts,
// phone duplicate checks, Google Maps link → pincode, images uploaded on
// pick, the request body and the available-credit approval request.

/// Product categories the web offers when GET /product-categories is empty.
const customerFallbackCategories = [
  'Cement',
  'Steel & TMT',
  'Aggregates & Sand',
  'Bricks & Blocks',
  'Electricals & Plumbing',
  'Paints & Finishes',
  'Tiles & Sanitaryware',
  'Ready-Mix Concrete',
];

final _gstRe = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$');

/// The web's `type: 'email'` rule (async-validator): a top-level domain of at
/// least two letters.
final customerEmailRe = RegExp(
  r'^(([^<>()\[\]\\.,;:\s@"]+(\.[^<>()\[\]\\.,;:\s@"]+)*)|(".+"))@((\[[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}])|'
  r'(([a-zA-Z\-0-9 -퟿豈-﷏ﷰ-￯]+\.)+[a-zA-Z -퟿豈-﷏ﷰ-￯]{2,}))$',
);

/// Marks the Source select's group headers ("Standard Channels" /
/// "Registered Agents (N)"), which can't be picked.
const _groupMark = '\u0000';

/// Products offered for the picked Product Category Type / category /
/// subcategories (the web's loose match: equal or contained either way),
/// unique by name. A product without `productType` counts as primary.
List<String> customerProductOptions(
  List<Json> products,
  String? category,
  Iterable<String> subCategories, {
  String? type,
}) {
  var list = products;
  final kind = (type ?? '').toLowerCase().trim();
  if (kind.isNotEmpty) list = list.where((p) => crmProductIsType(p, kind)).toList();
  final cat = (category ?? '').toLowerCase().trim();
  if (cat.isNotEmpty) {
    list = list.where((t) {
      final n = jsStr(t['productCategory'] ?? t['category']).toLowerCase().trim();
      return n == cat || n.contains(cat) || cat.contains(n);
    }).toList();
  }
  final subs = subCategories.map((s) => s.toLowerCase().trim()).toList();
  if (subs.isNotEmpty) {
    list = list.where((t) {
      final raw = [t['subCategory'], t['subCategoryName'], t['brand']].firstWhere(
        (v) => jsStr(v).isNotEmpty,
        orElse: () => '',
      );
      final n = jsStr(raw).toLowerCase().trim();
      return subs.any((e) => e == n || n.contains(e) || e.contains(n));
    }).toList();
  }
  final seen = <String>{};
  final out = <String>[];
  for (final p in list) {
    final name = [p['productName'], p['name'], p['title']].map(jsStr).firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (name.trim().isEmpty || seen.contains(name.trim())) continue;
    seen.add(name.trim());
    out.add(name.trim());
  }
  return out;
}

class CustomerFormScreen extends StatefulWidget {
  const CustomerFormScreen({super.key, this.customerId, this.initial});

  /// Null for a new customer.
  final String? customerId;
  final CustomerRecord? initial;

  @override
  State<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends State<CustomerFormScreen> {
  CustomerRecord? _customer;
  Object? _error;
  bool get _editing => widget.customerId != null;

  @override
  void initState() {
    super.initState();
    _customer = widget.initial;
    if (_editing && _customer == null) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await CrmRecordsRepository.of(context).customer(widget.customerId!);
      if (mounted) setState(() => _customer = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _editing ? 'Edit Customer' : 'Add Customer';
    return CrmGate(
      module: ModuleKeys.crm,
      submodule: 'customers',
      page: 'customers-create-edit',
      action: _editing ? 'update' : 'create',
      title: title,
      child: _editing && _customer == null
          ? Scaffold(
              appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
              body: _error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load),
            )
          : _CustomerForm(customer: _customer, routeId: widget.customerId),
    );
  }
}

class _CustomerForm extends StatefulWidget {
  const _CustomerForm({required this.customer, this.routeId});
  final CustomerRecord? customer;
  final String? routeId;

  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  final _form = GlobalKey<FormState>();
  late final CustomerRecord? _c = widget.customer;
  late final Json _r = _c?.raw ?? const {};
  bool get _editing => _c != null;

  static String _clean(Object? v) {
    final s = jsStr(v);
    return s == '—' ? '' : s;
  }

  static DateTime? _date(Object? v) => jsStr(v).isEmpty ? null : DateTime.tryParse(jsStr(v))?.toLocal();

  late final _name = TextEditingController(text: jsStr(_r['customerName']).isNotEmpty ? jsStr(_r['customerName']) : jsStr(_r['name']));
  late final _mobile = TextEditingController(text: _last10(jsStr(_r['mobile'])));
  late final _companyNameCtrl = TextEditingController(
    text: jsStr(_r['company']).isNotEmpty ? jsStr(_r['company']) : jsStr(_r['companyName']),
  );
  late final _email = TextEditingController(text: jsStr(_r['email']));
  final _password = TextEditingController();
  late final _gst = TextEditingController(text: jsStr(_r['gst']).trim().toUpperCase());
  late final _locationUrl = TextEditingController(text: jsStr(_r['locationUrl']));
  late final _pincode = TextEditingController(text: _clean(_r['pincode']));
  late final _address = TextEditingController(text: jsStr(_r['address']).isNotEmpty ? jsStr(_r['address']) : jsStr(_r['siteAddress']));
  late final _location = TextEditingController(text: _clean(_r['location']));
  late final _quantity = TextEditingController(text: _clean(_r['quantity']));
  late final _requirement = TextEditingController(
    text: customerFormText(_r['requirement'], fallback: _r['notes']),
  );
  late final _remarks = TextEditingController(text: customerFormText(_r['remarks']));
  late final _availableCredit = TextEditingController(text: _editing ? _fmtCredit(_currentCredit) : '');

  num get _currentCredit {
    final v = _r['availableCredit'];
    if (v == null) {
      final d = jsNum(_r['creditLimit']) - jsNum(_r['usedCredit']);
      return d > 0 ? d : 0;
    }
    return jsNum(v);
  }

  static String _fmtCredit(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);
  static String _last10(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  // Customer Category / Type: no default; the saved type only when it is one
  // of the saved category's types.
  late String? _custCategory = crmMatchCustomerCategory(_r['customerCategory']);
  late String? _type = crmMatchCustomerType(_custCategory, _r['customerType']);
  late String? _source = customerInitialSource(_r, const []);
  late String? _periodicPurchaseTime = _clean(_r['periodicPurchaseTime']).isEmpty
      ? null
      : _clean(_r['periodicPurchaseTime']).toLowerCase();
  late String? _purchaseType = _clean(_r['customerPurchaseType']).isEmpty
      ? null
      : _clean(_r['customerPurchaseType']).toLowerCase();
  late String? _projectStatus = _clean(_r['projectStatus']).isNotEmpty
      ? _clean(_r['projectStatus']).toLowerCase()
      : (_clean(_r['constructionStage']).isNotEmpty ? 'ongoing' : null);
  late DateTime? _projectUpcomingDate = _date(_r['projectUpcomingDate']);
  late String? _stage = jsStr(_r['constructionStage']).isEmpty ? null : jsStr(_r['constructionStage']);
  late int _customerRating = jsNum(_r['customerRating']).toInt().clamp(0, 5);
  late int _buildingRating = jsNum(_r['buildingRating']).toInt().clamp(0, 5);
  late String _sitePhoto = jsStr(_r['sitePhoto']);
  bool _sitePhotoUploading = false;
  late List<String> _referralPersons = _initialReferralPersons();
  late List<CrmProductEntry> _usageRows = crmMapUsageRows(_r['currentUsageProducts']);
  late List<CrmProductEntry> _sampleRows = crmMapSampleRows(_r['sampleProducts']);
  late String? _companyRef = _initialCompanyRef();
  late String? _productType = jsStr(_r['productCategoryType']).isEmpty
      ? null
      : jsStr(_r['productCategoryType']).toLowerCase();
  late List<CrmContactRow> _contacts = crmContactRowsFrom(_r['additionalContacts']);
  late String? _district = _initialDistrict();
  late bool _hasGst = jsStr(_r['gst']).trim().isNotEmpty;
  late bool _active = !_editing || _r['isActive'] != false;
  late final DateTime? _dob = _date(_r['dob']);
  late DateTime? _customerDate = _editing ? (_date(_r['customerDate']) ?? _date(_r['createdAt']) ?? DateTime.now()) : DateTime.now();
  late DateTime? _followUp = _editing ? _date(_r['followUpDate']) : DateTime.now().add(const Duration(days: 2));
  late String? _category = _initialCategory();
  late List<String> _subCategories = _initialSubs();
  late List<String> _products = _initialProducts();
  late String? _vendor = jsStr(_r['assignedVendor']).isEmpty ? null : jsStr(_r['assignedVendor']);
  String? _assignedTo;

  String _nextId = '';
  bool _nextIdLoading = false;
  List<Json> _users = const [];
  bool _usersLoading = true;
  List<Json> _agentsRaw = const [];
  List<String>? _sources;
  List<String> _stageOptions = const [];
  List<String> _referralOptions = const [];
  List<Json> _categories = const [];
  List<Json> _productsRaw = const [];
  List<String> _vendorNames = const [];
  List<CustomerRecord> _allCustomers = const [];
  List<Json> _companies = const [];
  bool _companiesLoading = true;
  bool _allowDuplicates = false;
  late List<Json> _existingImages = [
    for (final (i, j) in asJsonList(_r['images']).indexed)
      if (jsStr(j['url']).isNotEmpty)
        {'url': jsStr(j['url']), 'name': jsStr(j['name']).isEmpty ? 'customer-image-${i + 1}.jpg' : jsStr(j['name'])},
  ];

  /// Images still uploading (each is uploaded as soon as it is picked).
  List<PickedUpload> _pendingImages = const [];
  bool _saving = false;
  String? _phoneError;
  Timer? _phoneTimer;

  // Google Maps link → pincode (C4).
  Timer? _urlTimer;
  String _lastResolvedUrl = '';
  String _lookupStatus = 'idle';
  String _lookupMessage = '';

  // What the last link / map pin filled: a new one may replace these, never
  // what was typed or picked by hand.
  String _autoAddress = '';
  String _autoArea = '';
  String? _autoDistrict;

  String? _initialDistrict() {
    final d = jsStr(_r['district']);
    if (d.isNotEmpty && d != '—') return d;
    final l = jsStr(_r['location']);
    return l.isNotEmpty && tamilNaduDistricts.contains(l) ? l : null;
  }

  /// `linkedCompany._id || companyRef._id || companyRef`.
  String? _initialCompanyRef() {
    final linked = _r['linkedCompany'];
    final ref = _r['companyRef'];
    final id = [
      if (linked is Map) linked['_id'],
      if (ref is Map) ref['_id'],
      if (ref is! Map) ref,
    ].map(jsStr).firstWhere((s) => s.isNotEmpty, orElse: () => '');
    return id.isEmpty ? null : id;
  }

  String? _initialCategory() {
    final v = jsStr(_r['productCategory']).isNotEmpty ? jsStr(_r['productCategory']) : jsStr(_r['product']);
    return v.isEmpty ? null : v;
  }

  List<String> _initialSubs() {
    final list = _r['productSubCategories'];
    if (list is List && list.isNotEmpty) return list.map((e) => '$e').toList();
    final one = jsStr(_r['productSubCategory']);
    return one.isEmpty ? [] : [one];
  }

  List<String> _initialProducts() {
    final list = _r['products'];
    if (list is List && list.isNotEmpty) return list.map((e) => e is Map ? jsStr(e['name']) : '$e').toList();
    final one = jsStr(_r['product']);
    return one.isEmpty ? [] : one.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }

  List<String> _initialReferralPersons() {
    final list = _r['referralPersons'];
    if (list is List && list.isNotEmpty) {
      return [for (final p in list) if (jsStr(p).trim().isNotEmpty) jsStr(p).trim()];
    }
    final raw = jsStr(_r['referralPersonName']);
    return raw.isEmpty ? [] : [for (final p in raw.split(',')) if (p.trim().isNotEmpty) p.trim()];
  }

  Json? get _me => context.read<AuthController>().user?.raw;
  bool get _forcedSelf => customerForcedSelf(_me);
  String get _myId => jsStr(_me?['_id'] ?? _me?['id']);

  List<CustomerAgentOption> get _agents => customerAgentOptions(_agentsRaw, sort: false);

  @override
  void initState() {
    super.initState();
    final saved = jsStr(_r['locationUrl']).trim();
    if (saved.isNotEmpty && RegExp(r'^\d{6}$').hasMatch(_pincode.text)) _lastResolvedUrl = saved;
    _assignedTo = _forcedSelf ? _myId : _initialAssignee();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOptions());
  }

  @override
  void dispose() {
    _phoneTimer?.cancel();
    _urlTimer?.cancel();
    for (final c in [
      _name,
      _mobile,
      _companyNameCtrl,
      _email,
      _password,
      _gst,
      _locationUrl,
      _pincode,
      _address,
      _location,
      _quantity,
      _requirement,
      _remarks,
      _availableCredit,
    ]) {
      c.dispose();
    }
    for (final r in _contacts) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final repo = CrmRecordsRepository.of(context);
    final api = CustomerPageApi.of(context);
    if (!_editing) {
      setState(() => _nextIdLoading = true);
      repo
          .nextCustomerId()
          .then((id) => mounted ? setState(() => _nextId = id) : null)
          .catchError((_) => null)
          .whenComplete(() => mounted ? setState(() => _nextIdLoading = false) : null);
    }
    api
        .users()
        .then((u) => mounted ? setState(() => _users = u) : null)
        .catchError((_) => null)
        .whenComplete(() => mounted ? setState(() => _usersLoading = false) : null);
    repo
        .agents()
        .then((a) {
          if (!mounted) return;
          setState(() {
            _agentsRaw = [for (final x in a) x.raw];
            if (_editing) _source = customerInitialSource(_r, _agents);
          });
        })
        .catchError((_) => null);
    api.leadSources().then((s) => mounted ? setState(() => _sources = s) : null).catchError((_) => null);
    api.stages().then((s) => mounted ? setState(() => _stageOptions = s) : null).catchError((_) => null);
    api.referralPersons().then((r) => mounted ? setState(() => _referralOptions = r) : null).catchError((_) => null);
    repo.productCategories().then((c) => mounted ? setState(() => _categories = c) : null).catchError((_) => null);
    repo
        .products()
        .then((p) => mounted ? setState(() => _productsRaw = [for (final x in p) x.raw]) : null)
        .catchError((_) => null);
    api
        .vendors()
        .then((v) {
          if (!mounted) return;
          setState(
            () => _vendorNames = [
              for (final x in v)
                if (x['status'] != 'blocked' && x['status'] != 'inactive')
                  [x['companyName'], x['name']].map(jsStr).firstWhere((s) => s.isNotEmpty, orElse: () => 'Vendor'),
            ],
          );
        })
        .catchError((_) => null);
    repo.customers().then((c) => mounted ? setState(() => _allCustomers = c) : null).catchError((_) => null);
    CrmCoreRepository.of(context)
        .companyOptions()
        .then((c) => mounted ? setState(() => _companies = c) : null)
        .catchError((_) => null)
        .whenComplete(() => mounted ? setState(() => _companiesLoading = false) : null);
    repo
        .crmSettingsResponse()
        .then((s) => mounted ? setState(() => _allowDuplicates = customerDuplicatesAllowed(s)) : null)
        .catchError((_) => null);
  }

  String? _initialAssignee() {
    final v = _r['assignedTo'];
    final s = v is Map ? jsStr(v['_id'] ?? v['id']) : jsStr(v);
    return s.isEmpty ? null : s;
  }

  // ─── Mobile: format, list duplicate, then GET /customers/check-phone ─────

  String get _selfId => jsStr(_r['_id'] ?? _r['id']).isNotEmpty ? jsStr(_r['_id'] ?? _r['id']) : (widget.routeId ?? '');

  String? _mobileError(String v) {
    if (v.isEmpty) return 'Please enter mobile number';
    final r = v.replaceAll(RegExp(r'\D'), '');
    if (r.length < 10) return 'Mobile number must be 10 digits';
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(r)) return 'Please enter a valid 10-digit mobile number';
    // The list check runs only while CRM settings refuse duplicate customers.
    if (_allowDuplicates) return _phoneError;
    final i = _selfId;
    final dup = _allCustomers.where((e) {
      if (_editing && (jsStr(e.raw['_id']) == i || jsStr(e.raw['id']) == i || jsStr(e.raw['customerId']) == i)) {
        return false;
      }
      return _last10(jsStr(e.raw['mobile'])) == r;
    }).firstOrNull;
    if (dup != null) {
      final who = [dup.raw['customerId'], dup.raw['name'], dup.raw['customerName']].map(jsStr).firstWhere(
        (s) => s.isNotEmpty,
        orElse: () => 'Customer',
      );
      return 'Phone number already exists ($who)';
    }
    return _phoneError;
  }

  Future<String?> _serverPhoneCheck(String digits) async {
    try {
      final res = await CrmRecordsRepository.of(context).checkCustomerPhone(digits, excludeId: _selfId);
      return customerPhoneBlocked(res);
    } catch (_) {}
    return null;
  }

  void _onMobileChanged(String v) {
    _phoneTimer?.cancel();
    if (_phoneError != null) setState(() => _phoneError = null);
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(v)) return;
    _phoneTimer = Timer(const Duration(milliseconds: 400), () async {
      final err = await _serverPhoneCheck(v);
      if (mounted && _mobile.text == v) {
        setState(() => _phoneError = err);
        _form.currentState?.validate();
      }
    });
  }

  // ─── Location URL → pincode / district ───────────────────────────────────

  void _onLocationUrlChanged(String value) {
    _urlTimer?.cancel();
    final url = value.trim();
    if (url.isEmpty) {
      _lastResolvedUrl = '';
      setState(() {
        _lookupStatus = 'idle';
        _lookupMessage = '';
      });
      return;
    }
    if (url == _lastResolvedUrl) return;
    _urlTimer = Timer(const Duration(milliseconds: 600), () => _resolveUrl(url));
  }

  Future<void> _resolveUrl(String url) async {
    _lastResolvedUrl = url;
    setState(() {
      _lookupStatus = 'loading';
      _lookupMessage = 'Fetching pincode from the location…';
    });
    try {
      final res = await CustomerPageApi.of(context).resolveLocationUrl(url);
      if (!mounted || _locationUrl.text.trim() != url) return;
      final fill = await linkFillFrom(res);
      if (!mounted || _locationUrl.text.trim() != url) return;
      setState(() {
        if (fill.pincode.isNotEmpty) _pincode.text = fill.pincode;
        final d = fill.district;
        if (d != null && ((_district ?? '').isEmpty || _district == _autoDistrict)) _district = _autoDistrict = d;
        if (fill.address.isNotEmpty && (_address.text.trim().isEmpty || _address.text == _autoAddress)) {
          _address.text = _autoAddress = fill.address;
        }
        if (fill.area.isNotEmpty && (_location.text.trim().isEmpty || _location.text == _autoArea)) {
          _location.text = _autoArea = fill.area;
        }
        _lookupStatus = fill.pincode.isNotEmpty ? 'found' : 'error';
        _lookupMessage = fill.message;
      });
    } catch (e) {
      if (!mounted) return;
      _lastResolvedUrl = '';
      final data = e is ApiException ? e.data : null;
      final msg = data is Map ? jsStr(data['message']) : '';
      setState(() {
        _lookupStatus = 'error';
        _lookupMessage = msg.isNotEmpty ? msg : 'Could not get the pincode from this link. Enter it manually.';
      });
    }
  }

  /// Map pin → its Google Maps link in Location URL, the pin's address, area,
  /// pincode and district; then the same pincode lookup as a pasted link.
  Future<void> _pickOnMap() async {
    final picked = await pickLocationOnMap(
      context,
      initialUrl: _locationUrl.text,
      resolve: CustomerPageApi.of(context).resolveLocationUrl,
    );
    if (picked == null || !mounted) return;
    final url = picked.mapsUrl;
    _urlTimer?.cancel();
    setState(() {
      _locationUrl.text = url;
      if (picked.address.isNotEmpty) _address.text = _autoAddress = picked.address;
      if (picked.area.isNotEmpty) _location.text = _autoArea = picked.area;
      if (picked.pincode.isNotEmpty) _pincode.text = picked.pincode;
      if (picked.district != null) _district = _autoDistrict = picked.district;
    });
    _resolveUrl(url);
  }

  // ─── Options ──────────────────────────────────────────────────────────────

  List<String> get _categoryNames {
    final names = _categories.map((c) => jsStr(c['name'])).where((s) => s.isNotEmpty).toList();
    return names.isNotEmpty ? names : customerFallbackCategories;
  }

  List<String> get _subOptions {
    final cat = (_category ?? '').toLowerCase();
    if (cat.isEmpty) return const [];
    final hit = _categories.where((c) => jsStr(c['name']).toLowerCase() == cat).firstOrNull;
    final subs = hit?['subcategories'];
    if (subs is! List) return const [];
    return [
      for (final s in subs)
        s is Map ? [s['name'], s['title'], s['subCategory']].map(jsStr).firstWhere((x) => x.isNotEmpty, orElse: () => '$s') : '$s',
    ];
  }

  String _sourceLabel(String v) {
    if (v.startsWith(_groupMark)) return v.substring(1);
    if (!v.startsWith('agent:')) return crmSourceLabel(v);
    final a = _agents.where((a) => a.value == v).firstOrNull;
    if (a == null) return 'Agent';
    return a.label.isEmpty ? a.agentName : a.label;
  }

  /// The picked company's "Name (companyId)", or the attached company's.
  String _companyText(List<Json> options) {
    final ref = _companyRef ?? '';
    if (ref.isEmpty) return '';
    final hit = options.where((c) => str(c, const ['_id', 'id']) == ref).firstOrNull;
    if (hit != null) return crmCompanyLabel(hit);
    return _companiesLoading ? '' : ref;
  }

  /// The Company Name options: companies with a name, the attached company
  /// first when the list lacks it.
  List<Json> get _companyOptions {
    final list = crmNamedCompanies(_companies);
    final linked = _r['linkedCompany'];
    final id = linked is Map ? jsStr(linked['_id']) : '';
    if (id.isNotEmpty && !list.any((c) => str(c, const ['_id', 'id']) == id)) {
      return [asJson(linked), ...list];
    }
    return list;
  }

  Future<void> _pickCompany() async {
    final options = _companyOptions;
    final picked = await showSearchPicker<Json>(
      context,
      title: 'Select company',
      load: () async => options,
      titleOf: crmCompanyLabel,
      emptyText: _companiesLoading ? 'Loading companies...' : 'No companies found',
    );
    if (picked == null) return;
    setState(() {
      _companyRef = str(picked, const ['_id', 'id']);
      if (_email.text.trim().isEmpty && jsStr(picked['email']).isNotEmpty) {
        _email.text = jsStr(picked['email']);
      }
      if (_locationUrl.text.trim().isEmpty && jsStr(picked['locationUrl']).isNotEmpty) {
        _locationUrl.text = jsStr(picked['locationUrl']);
      }
      if (_pincode.text.trim().isEmpty && jsStr(picked['pincode']).isNotEmpty) {
        _pincode.text = jsStr(picked['pincode']);
      }
      final city = jsStr(picked['city']).trim();
      if ((_district ?? '').isEmpty && city.isNotEmpty) {
        _district = tamilNaduDistricts
                .where((d) => d.toLowerCase() == city.toLowerCase() || city.toLowerCase().contains(d.toLowerCase()))
                .firstOrNull ??
            city;
      }
      if (_address.text.trim().isEmpty && jsStr(picked['address']).isNotEmpty) {
        _address.text = jsStr(picked['address']);
      }
      final gstin = jsStr(picked['gstin']).trim().toUpperCase();
      if (_gst.text.trim().isEmpty && gstin.isNotEmpty) {
        _hasGst = true;
        _gst.text = gstin;
      }
    });
  }

  // ─── Uploads: each image goes up as soon as it is picked ──────────────────

  String? _apiMessage(Object e) {
    final data = e is ApiException ? e.data : null;
    final m = data is Map ? jsStr(data['message']) : '';
    return m.isEmpty ? null : m;
  }

  void _onImagesPicked(List<PickedUpload> files) {
    final kept = _pendingImages.where(files.contains).toList();
    final added = files.where((f) => !_pendingImages.contains(f)).toList();
    final room = 20 - _existingImages.length - kept.length;
    final queued = added.take(room < 0 ? 0 : room).toList();
    setState(() => _pendingImages = [...kept, ...queued]);
    for (final f in queued) {
      _uploadImage(f);
    }
  }

  Future<void> _uploadImage(PickedUpload f) async {
    try {
      final url = await CrmRecordsRepository.of(context).uploadCustomerImage(f);
      if (!mounted) return;
      final kept = _pendingImages.contains(f);
      setState(() {
        _pendingImages = _pendingImages.where((x) => x != f).toList();
        if (kept && url.isNotEmpty) {
          _existingImages = [
            ..._existingImages,
            {'url': url, 'name': f.name.isEmpty ? 'customer-image.jpg' : f.name},
          ];
        }
      });
      showSnack(context, '${f.name} uploaded successfully!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pendingImages = _pendingImages.where((x) => x != f).toList());
      showSnack(context, _apiMessage(e) ?? 'Failed to upload ${f.name}');
    }
  }

  Future<void> _uploadSitePhoto(PickedUpload f) async {
    setState(() => _sitePhotoUploading = true);
    try {
      final url = await CrmRecordsRepository.of(context).uploadCustomerImage(f);
      if (!mounted) return;
      setState(() => _sitePhoto = url);
      showSnack(context, '${f.name} uploaded successfully!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _sitePhoto = '');
      showSnack(context, _apiMessage(e) ?? 'Failed to upload ${f.name}');
    } finally {
      if (mounted) setState(() => _sitePhotoUploading = false);
    }
  }

  // ─── Save ─────────────────────────────────────────────────────────────────

  String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Future<void> _save() async {
    final digits = _mobile.text.replaceAll(RegExp(r'\D'), '');
    if (RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
      final err = await _serverPhoneCheck(digits);
      if (!mounted) return;
      setState(() => _phoneError = err);
    }
    if (!_form.currentState!.validate()) {
      showSnack(context, 'Please fix the highlighted fields before saving.');
      return;
    }
    if (_pendingImages.isNotEmpty || _sitePhotoUploading) {
      showSnack(context, 'Please wait until the image upload finishes.');
      return;
    }
    final repo = CrmRecordsRepository.of(context);
    final me = _me;
    setState(() => _saving = true);
    final name = _name.text.trim();
    try {
      var source = _source ?? 'website';
      final initialAgent = _r['agent'];
      String? agent = _editing
          ? (initialAgent is Map ? jsStr(initialAgent['_id']) : jsStr(initialAgent))
          : null;
      if (agent != null && agent.isEmpty) agent = null;
      var agentName = jsStr(_r['agentName']).isNotEmpty
          ? jsStr(_r['agentName'])
          : (initialAgent is Map ? jsStr(initialAgent['agentName']) : '');
      final picked = source.startsWith('agent:');
      if (picked) {
        final id = source.replaceFirst('agent:', '').trim();
        if (id != agent) {
          agentName = _agents.where((a) => a.agentId == id).firstOrNull?.agentName ?? '';
        }
        agent = id;
        source = 'agent';
      }
      if (agent != null && agentName.isEmpty) {
        agentName = _agents.where((a) => a.agentId == agent).firstOrNull?.agentName ?? '';
      }
      if (source != 'agent' && !picked) {
        agent = null;
        agentName = '';
      }
      final assignee = _forcedSelf ? _myId : (_assignedTo ?? '');
      final district = _district ?? '';
      final location = _location.text;
      final body = <String, dynamic>{
        'name': name,
        'customerName': name,
        'dob': _dob == null ? '' : _ymd(_dob),
        'mobile': digits,
        'email': _email.text,
        'location': location.isNotEmpty ? location : district,
        'district': district.isNotEmpty ? district : location,
        'state': 'Tamil Nadu',
        'country': 'India',
        'pincode': _pincode.text,
        'locationUrl': _locationUrl.text.trim(),
        'customerDate': _ymd(_customerDate ?? DateTime.now()),
        'address': _address.text,
        'images': _existingImages,
        'hasGst': _hasGst,
        'gst': _hasGst ? _gst.text.trim().toUpperCase() : '',
        'source': source,
        'agent': agent,
        'agentName': agentName,
        // company, companyRef, sitePhoto, constructionStage, liveMarketingRating,
        // customerCategory, customerType, additionalContacts, productCategoryType,
        // periodicPurchaseTime, customerPurchaseType, projectStatus, ratings, usage/sample products.
        ...customerFormWebFields(
          category: _custCategory,
          type: _type,
          source: source,
          stage: _stage,
          sitePhoto: _sitePhoto,
          companyRef: _companyRef,
          companyText: _companyNameCtrl.text,
          companies: _companies,
          linkedCompany: _r['linkedCompany'],
          productType: _productType,
          additionalContacts: crmAdditionalContactsPayload(_contacts),
          periodicPurchaseTime: _periodicPurchaseTime,
          customerPurchaseType: _purchaseType,
          projectStatus: _projectStatus,
          projectUpcomingDate: _projectUpcomingDate,
          customerRating: _customerRating,
          buildingRating: _buildingRating,
          referralPersons: _referralPersons,
          currentUsageProducts: crmCurrentUsagePayload(_usageRows),
          sampleProducts: crmSampleProductsPayload(_sampleRows),
        ),
        'isActive': _active,
        'assignedTo': assignee,
        'assignedBy': assignee.isNotEmpty
            ? [_r['assignedBy'], me?['fullName'], me?['name']].map(jsStr).firstWhere(
                (s) => s.isNotEmpty,
                orElse: () => 'Admin',
              )
            : '',
        'assignedVendor': (_vendor ?? '').trim(),
        'followUpDate': _followUp == null ? '' : _ymd(_followUp!),
        'product': crmIsLiveMarketing(source) ? '' : _products.join(', '),
        'products': crmIsLiveMarketing(source) ? const [] : _products,
        'productCategory': crmIsLiveMarketing(source) ? '' : (_category ?? ''),
        'productSubCategory': crmIsLiveMarketing(source) || _subCategories.isEmpty ? '' : _subCategories.first,
        'productSubCategories': crmIsLiveMarketing(source) ? const [] : _subCategories,
        'quantity': _quantity.text,
        'requirement': _requirement.text.trim(),
        'remarks': _remarks.text.trim(),
        if (_password.text.trim().isNotEmpty) 'password': _password.text.trim(),
        'skipSuccessToast': true,
      };
      if (_editing) {
        await _update(repo, body, name);
      } else {
        await _create(repo, body, name);
      }
    } catch (e) {
      debugPrint('Unexpected error saving customer: $e');
      if (mounted) showSnack(context, 'Failed to ${_editing ? 'update' : 'create'} customer. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _failure(Object e, String fallback) {
    if (e is ApiException) {
      final data = e.data;
      if (data is Map) {
        final m = jsStr(data['message']).isNotEmpty ? jsStr(data['message']) : jsStr(data['error']);
        if (m.isNotEmpty) return m;
      }
    }
    return fallback;
  }

  void _showFailure(String message) {
    final m = message.toLowerCase();
    if (m.contains('phone') || m.contains('mobile') || m.contains('already exists')) {
      setState(() => _phoneError = message);
      _form.currentState?.validate();
    }
    showSnack(context, message);
  }

  Future<void> _update(CrmRecordsRepository repo, Json body, String name) async {
    final id = _selfId;
    if (id.isEmpty) {
      showSnack(context, 'Unable to update: customer ID is missing.');
      return;
    }
    try {
      await repo.updateCustomer(id, body);
    } catch (e) {
      if (mounted) _showFailure(_failure(e, 'Failed to update customer. Please check the fields and try again.'));
      return;
    }
    final requested = num.tryParse(_availableCredit.text.trim());
    final changed = requested != null && requested != _currentCredit;
    if (changed) {
      try {
        await repo.requestCreditChange(id, requested);
      } catch (e) {
        if (!mounted) return;
        final data = e is ApiException ? e.data : null;
        final m = data is Map ? jsStr(data['message']) : '';
        showSnack(
          context,
          m.isNotEmpty ? m : 'Customer details were updated, but the available credit request could not be submitted.',
        );
        context.pop(true);
        return;
      }
    }
    if (!mounted) return;
    showSnack(
      context,
      changed
          ? 'Customer "$name" updated. Available credit is pending admin approval.'
          : 'Customer "$name" updated successfully!',
    );
    context.pop(true);
  }

  Future<void> _create(CrmRecordsRepository repo, Json body, String name) async {
    try {
      await repo.createCustomer(body);
    } catch (e) {
      if (mounted) _showFailure(_failure(e, 'Failed to create customer. Please check the fields and try again.'));
      return;
    }
    if (!mounted) return;
    showSnack(context, 'Customer "$name" created successfully!');
    context.pop(true);
  }

  // ─── UI ───────────────────────────────────────────────────────────────────

  Future<void> _pickProduct() async {
    final options = customerProductOptions(_productsRaw, _category, _subCategories, type: _productType)
        .where((p) => !_products.contains(p))
        .toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _ProductPicker(options: options),
    );
    if (picked != null && picked.trim().isNotEmpty && !_products.contains(picked.trim())) {
      setState(() => _products = [..._products, picked.trim()]);
    }
  }

  Future<void> _pickVendor() async {
    final names = {..._vendorNames}.toList();
    final picked = await showSearchPicker<String>(
      context,
      title: 'Assign Vendor',
      load: () async => names,
      titleOf: (s) => s,
      emptyText: 'No vendors found',
    );
    if (picked != null) setState(() => _vendor = picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final me = context.watch<AuthController>().user?.raw;
    final typeOptions = crmCustomerTypesFor(_custCategory);
    // "Standard Channels": the enums' sources (or the defaults) with Live
    // Marketing and the customer's own unknown source; then "Registered
    // Agents (N)". The headers are disabled rows.
    final standard = customerFormSources(crmStandardSources(_sources), jsStr(_r['source']));
    final agents = _agents;
    final unknown = _source != null && !standard.contains(_source) && !agents.any((a) => a.value == _source);
    final sourceItems = [
      '${_groupMark}Standard Channels',
      ...standard,
      if (unknown && !_source!.startsWith('agent:')) _source!,
      if (agents.isNotEmpty) '${_groupMark}Registered Agents (${agents.length})',
      for (final a in agents) a.value,
      if (unknown && _source!.startsWith('agent:')) _source!,
    ];
    final live = crmIsLiveMarketing(_source);
    final companyOptions = _companyOptions;
    final uploading = _pendingImages.length;
    final staff = customerStaffOptions(_users, _initialAssignee() ?? '', me);
    final staffValues = [for (final s in staff) s.value];
    if (_assignedTo != null && !staffValues.contains(_assignedTo)) {
      final byLabel = staff
          .where((s) => s.label.toLowerCase() == _assignedTo!.toLowerCase() || s.userId == _assignedTo)
          .firstOrNull;
      if (byLabel != null) _assignedTo = byLabel.value;
    }
    final districts = [...tamilNaduDistricts, if (_district != null && !tamilNaduDistricts.contains(_district)) _district!];
    final catalogProducts = crmNormalizeCatalogProducts(_productsRaw);
    final catByType = _productType == null || _productType!.isEmpty
        ? _categoryNames
        : crmProductCategoriesOfType(_productsRaw, _productType);
    final categories = [...catByType, if (_category != null && !catByType.contains(_category)) _category!];
    final subOptions = {..._subOptions, ..._subCategories}.toList();
    final isReferral = (_source ?? '').toLowerCase() == 'referel' || (_source ?? '').toLowerCase() == 'referral';
    final lookupColor = switch (_lookupStatus) {
      'found' => c.success,
      'error' => c.danger,
      _ => c.textMuted,
    };
    final code = jsStr(_r['customerId']);
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Customer${code.isEmpty ? '' : ' ($code)'}' : 'Add Customer')),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Update Customer' : 'Save Customer',
        icon: Icons.save_outlined,
        loading: _saving,
        // Save stays disabled while images upload, as on the web.
        onPressed: uploading > 0 ? null : _save,
        secondary: OutlinedButton(
          onPressed: _saving ? null : () => context.pop(),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text('Cancel'),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            // Mirrors the web AddCustomer.jsx field set, defaults, order and visibility rules.
            CrmFormGroup(
              children: [
                _Field(
                  key: ValueKey('id-$_nextId'),
                  initialValue: _editing ? code : _nextId,
                  label: 'Customer ID',
                  readOnly: true,
                  icon: Icons.badge_outlined,
                  hint: _nextIdLoading ? 'Generating Customer ID...' : 'Auto-generated upon save',
                  helper: _editing
                      ? 'Customer ID cannot be changed'
                      : 'Generated automatically — the final ID is assigned when you save', 
                ),
                PanelDateField(
                  label: 'Customer Date',
                  value: _customerDate,
                  onChanged: (v) => setState(() => _customerDate = v),
                ),
                _Select<String>(
                  label: 'Customer Category',
                  required: true,
                  value: _custCategory,
                  items: crmCustomerCategories,
                  icon: Icons.groups_2_outlined,
                  hint: 'Select customer category',
                  requiredMessage: 'Please select customer category',
                  onChanged: (v) => setState(() {
                    _custCategory = v;
                    if (_type != null && !crmCustomerTypesFor(v).contains(_type)) _type = null;
                    _companyRef = null;
                    _companyNameCtrl.clear();
                  }),
                ),
                _Field(
                  controller: _name,
                  label: 'Customer Name',
                  required: true,
                  hint: 'Enter customer name',
                  icon: Icons.person_outline_rounded,
                  validator: (v) => v.isEmpty ? 'Please enter customer name' : null,
                ),
                _Select<String>(
                  label: 'Customer Type',
                  required: true,
                  value: _type,
                  items: typeOptions,
                  icon: Icons.category_outlined,
                  hint: _custCategory == null ? 'Select category first' : 'Select customer type',
                  requiredMessage: 'Please select customer type',
                  onChanged: _custCategory == null ? null : (v) => setState(() => _type = v),
                ),
                if (_custCategory != null)
                  if (_custCategory == 'Company')
                    _Field(
                      key: ValueKey('company-$_companyRef-${companyOptions.length}-$_companiesLoading'),
                      initialValue: _companyText(companyOptions),
                      label: 'Company Name',
                      required: true,
                      readOnly: true,
                      hint: 'Select company',
                      icon: Icons.apartment_rounded,
                      onTap: _pickCompany,
                      suffix: (_companyRef ?? '').isEmpty
                          ? const Icon(Icons.arrow_drop_down_rounded)
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() => _companyRef = null),
                            ),
                      validator: (_) => (_companyRef ?? '').isEmpty ? 'Please select a company name' : null,
                    )
                  else
                    _Field(
                      controller: _companyNameCtrl,
                      label: 'Company Name',
                      hint: 'Enter company name',
                      icon: Icons.apartment_rounded,
                    ),
                Text(
                  'GST Registered?',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Yes')),
                    ButtonSegment(value: false, label: Text('No')),
                  ],
                  selected: {_hasGst},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    _hasGst = s.first;
                    if (!_hasGst) _gst.clear();
                  }),
                ),
                if (_hasGst)
                  _Field(
                    controller: _gst,
                    label: 'GST Number',
                    required: true,
                    hint: 'e.g. 33ABCDE1234F1Z5',
                    icon: Icons.receipt_outlined,
                    formatters: [_UpperAlnum(), LengthLimitingTextInputFormatter(15)],
                    validator: (v) {
                      if (v.isEmpty) return 'GST number is required when GST is Yes';
                      if (!_gstRe.hasMatch(v)) return 'Enter a valid 15-character GST number (e.g. 33ABCDE1234F1Z5)';
                      return null;
                    },
                  ),
                _Select<String>(
                  label: 'Customer Source',
                  required: true,
                  value: _source,
                  items: sourceItems,
                  icon: Icons.campaign_outlined,
                  hint: 'Select source or agent',
                  requiredMessage: 'Please select source',
                  itemLabel: _sourceLabel,
                  isHeader: (v) => v.startsWith(_groupMark),
                  onChanged: (v) => setState(() => _source = v),
                ),
                if (isReferral)
                  _ReferralPersonsField(
                    selected: _referralPersons,
                    options: _referralOptions,
                    enabled: !_saving,
                    onAddNew: (name) async {
                      try {
                        await CustomerPageApi.of(context).addReferralPerson(name);
                      } catch (_) {}
                      if (mounted && !_referralOptions.contains(name)) {
                        setState(() => _referralOptions = [..._referralOptions, name]);
                      }
                    },
                    onChanged: (list) => setState(() => _referralPersons = list),
                  ),
                _Select<String>(
                  label: 'Periodic Purchase Time',
                  required: true,
                  value: _periodicPurchaseTime,
                  items: crmPeriodicPurchaseTimes,
                  icon: Icons.event_repeat_outlined,
                  hint: 'Select periodic purchase time',
                  requiredMessage: 'Please select periodic purchase time',
                  itemLabel: crmOptionLabel,
                  onChanged: (v) => setState(() => _periodicPurchaseTime = v),
                ),
                _Select<String>(
                  label: 'Customer Purchase Type',
                  required: true,
                  value: _purchaseType,
                  items: crmCustomerPurchaseTypes,
                  icon: Icons.shopping_cart_outlined,
                  hint: 'Select purchase type',
                  requiredMessage: 'Please select customer purchase type',
                  itemLabel: crmOptionLabel,
                  onChanged: (v) => setState(() => _purchaseType = v),
                ),
                if (live)
                  CrmCustomerLiveMarketingFields(
                    projectStatus: _projectStatus,
                    onProjectStatus: (v) => setState(() {
                      _projectStatus = v;
                      if (v == 'upcoming') {
                        _stage = null;
                      } else if (v == 'ongoing') {
                        _projectUpcomingDate = null;
                      } else {
                        _stage = null;
                        _projectUpcomingDate = null;
                      }
                    }),
                    upcomingDate: _projectUpcomingDate,
                    onUpcomingDate: (d) => setState(() => _projectUpcomingDate = d),
                    stage: _stage,
                    stages: _stageOptions,
                    onStage: (v) => setState(() => _stage = v),
                    customerRating: _customerRating,
                    onCustomerRating: (r) => setState(() => _customerRating = r),
                    buildingRating: _buildingRating,
                    onBuildingRating: (r) => setState(() => _buildingRating = r),
                    photoUrl: _sitePhoto,
                    onPhoto: _uploadSitePhoto,
                    onRemovePhoto: () => setState(() => _sitePhoto = ''),
                    uploading: _sitePhotoUploading,
                    enabled: !_saving,
                  ),
                _Select<bool>(
                  label: 'Customer Status',
                  required: true,
                  value: _active,
                  items: const [true, false],
                  icon: Icons.toggle_on_outlined,
                  hint: 'Select status',
                  requiredMessage: 'Please select status',
                  itemLabel: (v) => v ? 'Active' : 'Inactive',
                  onChanged: (v) => setState(() => _active = v ?? _active),
                ),
                _Field(
                  controller: _mobile,
                  label: 'Mobile Number',
                  required: true,
                  hint: 'Enter 10-digit mobile number',
                  icon: RpcIcons.call,
                  keyboardType: TextInputType.phone,
                  formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  onChanged: _onMobileChanged,
                  validator: _mobileError,
                ),
                _Field(
                  controller: _locationUrl,
                  label: 'Location URL',
                  hint: 'https://maps.google.com/?q=... or https://maps.app.goo.gl/...',
                  icon: Icons.map_outlined,
                  keyboardType: TextInputType.url,
                  helper: '(Paste Google Maps link to auto-fill pincode & district, or tap Map to pin the spot)',
                  onChanged: _onLocationUrlChanged,
                  suffix: MapPickButton(onPressed: _saving ? null : _pickOnMap),
                ),
                _Field(
                  initialValue: 'India',
                  label: 'Country',
                  required: true,
                  readOnly: true,
                  icon: Icons.public_rounded,
                ),
                _Field(
                  initialValue: 'Tamil Nadu',
                  label: 'State',
                  required: true,
                  readOnly: true,
                  icon: Icons.flag_outlined,
                ),
                _Select<String>(
                  label: 'District',
                  required: true,
                  value: _district,
                  items: districts,
                  icon: Icons.location_on_outlined,
                  hint: 'Select district',
                  requiredMessage: 'District is required',
                  onChanged: (v) => setState(() => _district = v),
                ),
                _Field(
                  controller: _pincode,
                  label: 'Pincode',
                  required: true,
                  hint: 'Enter 6-digit pincode',
                  icon: Icons.pin_drop_outlined,
                  keyboardType: TextInputType.number,
                  formatters: [LengthLimitingTextInputFormatter(6)],
                  suffix: _lookupStatus == 'loading'
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : Tooltip(
                          message:
                              'Paste the Google Maps location and the pincode is fetched automatically. '
                              'You can also type it.',
                          triggerMode: TooltipTriggerMode.tap,
                          child: Icon(Icons.info_outline_rounded, size: 18, color: c.textSubtle),
                        ),
                  validator: (v) {
                    if (v.isEmpty) return 'Pincode is required';
                    if (!RegExp(r'^[0-9]{6}$').hasMatch(v)) return 'Please enter a valid 6-digit pincode';
                    return null;
                  },
                ),
                if (_lookupMessage.isNotEmpty)
                  Text(_lookupMessage, style: AppFonts.panel(size: 11.5, color: lookupColor)),
                if (_editing)
                  _Field(
                    controller: _availableCredit,
                    label: 'Available Credit',
                    required: true,
                    hint: 'Enter available credit',
                    icon: Icons.currency_rupee_rounded,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
                    helper: 'Changes take effect only after an administrator approves the request.',
                    validator: (v) {
                      if (v.isEmpty) return 'Please enter the requested available credit';
                      final n = num.tryParse(v);
                      if (n == null || n < 0) return 'Available credit cannot be negative';
                      return null;
                    },
                  ),
                if (live) ...[
                  CrmProductRowsSection(
                    title: 'Current Usage Products',
                    badge: 'Customer Currently Using',
                    badgeColor: c.info,
                    emptyText:
                        'No current usage products added yet. Click "Add Current Usage Product" below to add one.',
                    addButtonLabel: 'Add Current Usage Product',
                    rows: _usageRows,
                    catalog: catalogProducts,
                    onAdd: () => setState(() => _usageRows = [..._usageRows, CrmProductEntry()]),
                    onRemove: (r) => setState(() => _usageRows = _usageRows.where((x) => x != r).toList()),
                    onChanged: () => setState(() {}),
                    enabled: !_saving,
                  ),
                  CrmProductRowsSection(
                    title: 'Sample Products',
                    badge: 'Live Marketing',
                    badgeColor: c.action,
                    emptyText: 'No sample products added yet. Click "Add Sample Product" below to add one.',
                    addButtonLabel: 'Add Sample Product',
                    rows: _sampleRows,
                    catalog: catalogProducts,
                    isSample: true,
                    onAdd: () => setState(() => _sampleRows = [..._sampleRows, CrmProductEntry()]),
                    onRemove: (r) => setState(() => _sampleRows = _sampleRows.where((x) => x != r).toList()),
                    onChanged: () => setState(() {}),
                    enabled: !_saving,
                  ),
                ] else ...[
                  _Select<String>(
                    label: 'Product Category Type',
                    value: _productType,
                    items: crmProductCategoryTypes,
                    icon: Icons.layers_outlined,
                    hint: 'Select primary / secondary',
                    itemLabel: crmProductCategoryTypeLabel,
                    clearable: true,
                    onChanged: (v) => setState(() {
                      _productType = v;
                      _category = null;
                      _subCategories = [];
                      _products = [];
                    }),
                  ),
                  _Select<String>(
                    label: 'Product Category',
                    value: _category,
                    items: categories,
                    icon: Icons.category_outlined,
                    hint: _productType == null ? 'Select product category type first' : 'Select product category',
                    clearable: true,
                    onChanged: _productType == null
                        ? null
                        : (v) => setState(() {
                              _category = v;
                              _subCategories = [];
                              _products = [];
                            }),
                  ),
                  _Select<String>(
                    label: 'Product Subcategory',
                    value: _subCategories.isEmpty ? null : _subCategories.first,
                    items: subOptions,
                    icon: Icons.subdirectory_arrow_right_rounded,
                    hint: _category == null
                        ? 'Select product category first'
                        : (subOptions.isEmpty ? 'No subcategories' : 'Select product subcategory'),
                    clearable: true,
                    onChanged: _category == null || subOptions.isEmpty
                        ? null
                        : (v) => setState(() {
                              _subCategories = v == null ? [] : [v];
                              _products = [];
                            }),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Product Name',
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _category == null ? null : _pickProduct,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  if (_products.isEmpty)
                    Text(
                      _category == null ? 'Select product category first' : 'Select or enter product names',
                      style: AppFonts.panel(size: 12, color: c.textSubtle),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final p in _products)
                          InputChip(
                            label: Text(p),
                            onDeleted: () => setState(() => _products = _products.where((x) => x != p).toList()),
                          ),
                      ],
                    ),
                ],
                _Select<String>(
                  label: 'Assign Staff',
                  required: !_forcedSelf && staff.isNotEmpty,
                  requiredMessage: 'Please assign a staff member',
                  value: _assignedTo,
                  items: staffValues,
                  icon: Icons.person_pin_outlined,
                  hint: _usersLoading ? 'Loading...' : (staff.isEmpty ? 'No staff found' : 'Select staff'),
                  itemLabel: (v) => staff.where((s) => s.value == v).firstOrNull?.label ?? v,
                  onChanged: _forcedSelf ? null : (v) => setState(() => _assignedTo = v),
                  clearable: !_forcedSelf && staff.isEmpty,
                ),
                _Field(
                  key: ValueKey('vendor-$_vendor'),
                  initialValue: _vendor ?? '',
                  label: 'Assigned Vendor',
                  readOnly: true,
                  hint: 'Select vendor',
                  icon: Icons.storefront_outlined,
                  onTap: _pickVendor,
                  suffix: _vendor == null
                      ? const Icon(Icons.arrow_drop_down_rounded)
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() => _vendor = null),
                        ),
                ),
                PanelDateField(
                  label: 'Follow-up Date',
                  value: _followUp,
                  icon: Icons.event_repeat_outlined,
                  onChanged: (v) => setState(() => _followUp = v),
                ),
                _Field(
                  controller: _requirement,
                  label: 'Detailed Requirements / Notes',
                  hint: 'Enter site address, delivery preferences, or customer notes...',
                  maxLines: 3,
                ),
                CrmAdditionalContacts(
                  rows: _contacts,
                  enabled: !_saving,
                  onAdd: () => setState(() => _contacts = [..._contacts, CrmContactRow()]),
                  onRemove: (r) {
                    setState(() => _contacts = _contacts.where((x) => x != r).toList());
                    WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
                  },
                ),
              ],
            ),
            FormSection(
              title: 'Image Upload',
              icon: Icons.photo_library_outlined,
              children: [
                Text(
                  '(Upload site photos, documents, ID proof or business cards)',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                FilePickField(
                  label: 'Upload Image',
                  imagesOnly: true,
                  picked: _pendingImages,
                  existingUrls: [for (final j in _existingImages) jsStr(j['url'])],
                  onRemoveExisting: (u) =>
                      setState(() => _existingImages = _existingImages.where((j) => j['url'] != u).toList()),
                  onPicked: _saving ? (_) {} : _onImagesPicked,
                ),
                if (uploading > 0)
                  Row(
                    children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Uploading $uploading image${uploading > 1 ? 's' : ''}... '
                          'Save is disabled until upload completes.',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Upper-cases and drops everything but A-Z / 0-9 (the web GST normaliser).
class _UpperAlnum extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = newValue.text.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// Text field whose [validator] sees every value (also empty ones), so the
/// web's own required / format messages show.
class _Field extends StatelessWidget {
  const _Field({
    super.key,
    this.controller,
    this.initialValue,
    required this.label,
    this.required = false,
    this.hint,
    this.helper,
    this.icon,
    this.keyboardType,
    this.formatters,
    this.validator,
    this.onChanged,
    this.onTap,
    this.readOnly = false,
    this.maxLines = 1,
    this.suffix,
  });

  final TextEditingController? controller;
  final String? initialValue;
  final String label;
  final bool required;
  final String? hint;
  final String? helper;
  final IconData? icon;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? formatters;
  final String? Function(String value)? validator;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool readOnly;
  final int maxLines;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    initialValue: controller == null ? initialValue : null,
    readOnly: readOnly,
    maxLines: maxLines,
    keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
    inputFormatters: formatters,
    onChanged: onChanged,
    onTap: onTap,
    decoration: InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      alignLabelWithHint: maxLines > 1,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      suffixIcon: suffix,
    ),
    validator: validator == null ? null : (v) => validator!(v ?? ''),
  );
}

/// Dropdown with the web's own required message and an optional clear.
class _Select<T> extends StatelessWidget {
  const _Select({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.itemLabel,
    this.icon,
    this.hint,
    this.required = false,
    this.requiredMessage,
    this.clearable = false,
    this.isHeader,
  });

  final String label;
  final T? value;
  final List<T> items;
  final ValueChanged<T?>? onChanged;
  final String Function(T item)? itemLabel;
  final IconData? icon;
  final String? hint;
  final bool required;
  final String? requiredMessage;
  final bool clearable;

  /// Option-group headers (the web's `<OptGroup>` titles): shown in the
  /// list, never picked.
  final bool Function(T item)? isHeader;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final current = items.contains(value) && !(isHeader?.call(value as T) ?? false) ? value : null;
    return WebDropdownField<T>(
      key: ValueKey('$label-$current-${items.length}'),
      initialValue: current,
      isExpanded: true,
      hint: hint == null ? null : Text(hint!),
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: clearable && current != null && onChanged != null
            ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged!(null))
            : null,
      ),
      items: [
        for (final item in items)
          if (isHeader?.call(item) ?? false)
            DropdownMenuItem<T>(
              value: item,
              enabled: false,
              child: Text(
                itemLabel?.call(item) ?? '$item',
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
              ),
            )
          else
            DropdownMenuItem<T>(
              value: item,
              child: Text(itemLabel?.call(item) ?? '$item', overflow: TextOverflow.ellipsis),
            ),
      ],
      onChanged: onChanged,
      validator: (v) => required && v == null ? (requiredMessage ?? 'Please choose $label') : null,
    );
  }
}

/// "Product Names" picker: the catalogue names for the picked category,
/// searchable, plus adding a typed name (the web's tags select).
class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.options});
  final List<String> options;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.text.trim();
    final hits = widget.options.where((o) => o.toLowerCase().contains(q.toLowerCase())).toList();
    final exact = widget.options.any((o) => o.toLowerCase() == q.toLowerCase());
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(
                'Product Names',
                style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _q,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Select or enter product names',
                  prefixIcon: Icon(Icons.search_rounded, size: 20),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (v) => v.trim().isEmpty ? null : Navigator.pop(context, v.trim()),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 24),
                children: [
                  if (q.isNotEmpty && !exact)
                    ListTile(
                      leading: Icon(Icons.add_rounded, color: c.action),
                      title: Text('Add "$q"'),
                      onTap: () => Navigator.pop(context, q),
                    ),
                  for (final o in hits) ListTile(title: Text(o), onTap: () => Navigator.pop(context, o)),
                  if (hits.isEmpty && q.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No products found',
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 13, color: c.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReferralPersonsField extends StatelessWidget {
  const _ReferralPersonsField({
    required this.selected,
    required this.options,
    required this.onChanged,
    required this.onAddNew,
    this.enabled = true,
  });

  final List<String> selected;
  final List<String> options;
  final ValueChanged<List<String>> onChanged;
  final Future<void> Function(String name) onAddNew;
  final bool enabled;

  Future<void> _pick(BuildContext context) async {
    final all = <String>{...options, ...selected}.toList();
    final ctrl = TextEditingController();
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = ctrl.text.trim();
          final exact = all.any((e) => e.toLowerCase() == q.toLowerCase());
          return AlertDialog(
            title: const Text('Referral Person Name *'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ctrl,
                          decoration: const InputDecoration(
                            hintText: 'Search or enter new name...',
                            isDense: true,
                          ),
                          onChanged: (_) => setDlg(() {}),
                        ),
                      ),
                      if (q.isNotEmpty && !exact)
                        IconButton(
                          tooltip: 'Add referral person',
                          onPressed: () async {
                            await onAddNew(q);
                            setDlg(() {
                              all.add(q);
                              if (!selected.contains(q)) selected.add(q);
                              ctrl.clear();
                            });
                          },
                          icon: Icon(Icons.add_circle_outline_rounded, color: context.panel.action),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final o in all)
                          if (q.isEmpty || o.toLowerCase().contains(q.toLowerCase()))
                            CheckboxListTile(
                              dense: true,
                              value: selected.contains(o),
                              title: Text(o),
                              onChanged: (v) => setDlg(() {
                                if (v == true) {
                                  if (!selected.contains(o)) selected.add(o);
                                } else {
                                  selected.remove(o);
                                }
                              }),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.of(ctx).pop([...selected]), child: const Text('Apply')),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormField<List<String>>(
      key: ValueKey('ref-${selected.length}-${selected.join(',')}'),
      initialValue: selected,
      validator: (v) => (v == null || v.isEmpty) ? 'Please select or add referral person' : null,
      builder: (state) => InkWell(
        onTap: enabled ? () => _pick(context) : null,
        borderRadius: BorderRadius.circular(10),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Referral Person Name *',
            prefixIcon: const Icon(Icons.person_add_alt_1_outlined, size: 20),
            errorText: state.errorText,
          ),
          child: selected.isEmpty
              ? Text('Select or add referral person', style: AppFonts.panel(size: 13.5, color: c.textMuted))
              : Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in selected)
                      InputChip(
                        label: Text(s),
                        onDeleted: enabled ? () => onChanged([for (final x in selected) if (x != s) x]) : null,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
