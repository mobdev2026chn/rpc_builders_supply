import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/rpc_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/json.dart';
import '../../core/utils/uploads.dart';
import '../../data/tamil_nadu_districts.dart';
import '../../data/tamil_nadu_taluks.dart';
import '../../widgets/brand.dart';
import '../customer/widgets/web_form.dart';
import 'vendor_application_repository.dart';

// "Become a Vendor": the website's vendor application (/become-vendor) as a
// four-step flow from the sign-in screen. Same eight sections, checks and
// payload as the web form; the application reaches the team as a pending
// vendor (POST /vendors/register).

/// Vendor types offered when the server has none (the website's defaults).
const _defaultVendorTypes = ['Manufacturer', 'Distributor', 'Dealer', 'Retailor', 'Transport'];

/// The web's vehicle type options: the value sent, then the label shown.
const vendorVehicleTypes = [
  ('Tipper 10 Wheeler', 'Tipper 10 Wheeler'),
  ('Tipper 12 Wheeler', 'Tipper 12 Wheeler'),
  ('Tipper 6 Wheeler', 'Tipper 6 Wheeler'),
  ('Lorry', 'Lorry / Taurus'),
  ('Trailer 40ft', 'Trailer 40ft'),
  ('Mini Truck / Pickup', 'Mini Truck / Pickup'),
  ('Tractor', 'Tractor'),
];

/// A referral's line in the web's datalist: "category - designation".
String referralLabel(Json referral) {
  final category = str(referral, const ['category']);
  return '${category.isNotEmpty ? '$category - ' : ''}${str(referral, const ['designation'])}';
}

const _defaultDistrict = 'Erode';
const _defaultTaluk = 'Perundurai';
const _defaultState = 'Tamil Nadu';
const _defaultCountry = 'India';
const _maxLogoBytes = 5 * 1024 * 1024;

final _gstRe = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$', caseSensitive: false);
final _pinRe = RegExp(r'^\d{6}$');
final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// The four steps, and the fields each one checks.
const _steps = [
  ('Company', Icons.apartment_rounded, {'companyName', 'contactPerson', 'phone', 'alternatePhone', 'email', 'gstin'}),
  ('Address', Icons.location_on_outlined, {'address', 'pincode'}),
  ('Supply', Icons.local_shipping_outlined, <String>{}),
  ('Yards & docs', Icons.warehouse_outlined, <String>{}),
];

/// One stock point / yard of the application.
class _StockPoint {
  _StockPoint({this.district = _defaultDistrict, this.taluk = '', this.isPrimary = false});

  final location = TextEditingController();
  final address = TextEditingController();
  final pincode = TextEditingController();
  final state = TextEditingController(text: _defaultState);
  final addressUrl = TextEditingController();
  final contactPerson = TextEditingController();
  final contactPhone = TextEditingController();
  final key = UniqueKey();
  String district;
  String taluk;

  /// Set when the registered address is copied in (the web keeps it too).
  String city = '';
  String country = _defaultCountry;
  bool isPrimary;

  void dispose() {
    for (final c in [location, address, pincode, state, addressUrl, contactPerson, contactPhone]) {
      c.dispose();
    }
  }
}

class BecomeVendorScreen extends StatefulWidget {
  const BecomeVendorScreen({super.key});

  @override
  State<BecomeVendorScreen> createState() => _BecomeVendorScreenState();
}

class _BecomeVendorScreenState extends State<BecomeVendorScreen> {
  late final VendorApplicationRepository _repo = VendorApplicationRepository.of(context);

  int _step = 0;
  bool _submitting = false;
  bool _submitted = false;
  Map<String, String> _errors = {};

  // Choices loaded from the server.
  List<String> _vendorCategories = const [];
  List<String> _vendorTypes = _defaultVendorTypes;
  List<Json> _referrals = const [];
  List<Json> _serverTaluks = const [];
  List<Json> _productCategories = const [];

  // 1. Logo
  String _logo = '';
  bool _uploadingLogo = false;

  // 2. Basic company information
  final _companyName = TextEditingController();
  final _contactPerson = TextEditingController();
  String? _vendorCategory;
  String? _vendorType;
  final _phone = TextEditingController();
  final _altPhone = TextEditingController();
  final _email = TextEditingController();
  final _gstin = TextEditingController();
  final _reference = TextEditingController();
  // These start at 0, as in the web form.
  final _years = TextEditingController(text: '0');
  final _creditDays = TextEditingController(text: '0');
  final _creditLimit = TextEditingController(text: '0');

  // 3. Registered address
  final _address = TextEditingController();
  final _pincode = TextEditingController();
  String _district = _defaultDistrict;
  String _taluk = _defaultTaluk;
  final _city = TextEditingController();
  final _state = TextEditingController(text: _defaultState);
  final _country = TextEditingController(text: _defaultCountry);
  final _addressUrl = TextEditingController();

  // 4. Supply
  String? _productCategory;
  final List<String> _subcategories = [];

  // 5. Vehicle
  final _vehicleNumber = TextEditingController();
  String? _vehicleType;
  final _vehicleBrand = TextEditingController();
  final _vehicleModel = TextEditingController();
  final _vehicleCapacity = TextEditingController();
  final _vehicleLength = TextEditingController();
  final _vehicleWidth = TextEditingController();
  final _vehicleDepth = TextEditingController();
  final List<String> _vehicleImages = [];
  bool _uploadingVehicle = false;

  // 6. Documents
  final List<Json> _documents = [];
  bool _uploadingDocs = false;

  // 7. Stock points
  final List<_StockPoint> _stockPoints = [_StockPoint(taluk: _defaultTaluk, isPrimary: true)];

  // 8. Notes
  final _description = TextEditingController();

  List<TextEditingController> get _controllers => [
    _companyName,
    _contactPerson,
    _phone,
    _altPhone,
    _email,
    _gstin,
    _reference,
    _years,
    _creditDays,
    _creditLimit,
    _address,
    _pincode,
    _city,
    _state,
    _country,
    _addressUrl,
    _vehicleNumber,
    _vehicleBrand,
    _vehicleModel,
    _vehicleCapacity,
    _vehicleLength,
    _vehicleWidth,
    _vehicleDepth,
    _description,
  ];

  bool get _uploading => _uploadingLogo || _uploadingVehicle || _uploadingDocs;

  /// Something was entered: leaving asks first.
  bool get _dirty =>
      !_submitted && [_companyName, _contactPerson, _phone, _email, _address].any((c) => c.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    _loadChoices();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final s in _stockPoints) {
      s.dispose();
    }
    super.dispose();
  }

  /// Each list loads on its own; one failing leaves the website's defaults.
  void _loadChoices() {
    Future<void> load<T>(Future<T> Function() call, void Function(T value) apply) async {
      try {
        final value = await call();
        if (mounted) setState(() => apply(value));
      } catch (_) {}
    }

    load(_repo.vendorCategories, (v) => _vendorCategories = v);
    load(_repo.vendorTypes, (v) => _vendorTypes = v.isEmpty ? _defaultVendorTypes : v);
    load(_repo.referrals, (v) => _referrals = v);
    load(_repo.taluks, (v) => _serverTaluks = v);
    load(_repo.productCategories, (v) => _productCategories = v);
  }

  // ─── Choices ────────────────────────────────────────────────────────────────

  /// The district's taluks: the built-in list plus the server's, sorted.
  List<String> _taluksOf(String district) {
    final d = district.toLowerCase();
    return {
      ...?tamilNaduTaluks[district],
      for (final t in _serverTaluks)
        if (str(t, const ['district']).isEmpty || str(t, const ['district']).toLowerCase() == d) str(t, const ['name']),
    }.where((t) => t.isNotEmpty).toList()..sort();
  }

  List<String> get _productCategoryNames => [
    for (final c in _productCategories)
      if (str(c, const ['name']).isNotEmpty) str(c, const ['name']),
  ];

  /// Subcategories of the chosen product category.
  List<String> get _subcategoryOptions {
    final chosen = _productCategory?.toLowerCase();
    if (chosen == null) return const [];
    final category = _productCategories.where((c) => str(c, const ['name']).toLowerCase() == chosen).firstOrNull;
    final subs = category?['subcategories'];
    if (subs is! List) return const [];
    return [
      for (final s in subs)
        if (s is Map) str(asJson(s), const ['name', 'title']) else '$s',
    ].where((s) => s.isNotEmpty).toList();
  }

  // ─── Checks and steps ──────────────────────────────────────────────────────

  /// The web form's checks, keyed by field.
  Map<String, String> _validate() {
    final e = <String, String>{};
    if (_companyName.text.trim().isEmpty) e['companyName'] = 'Company / Firm Name is required';
    if (_contactPerson.text.trim().isEmpty) e['contactPerson'] = 'Contact person / vendor name is required';
    final phone = _digits(_phone.text);
    if (phone.isEmpty) {
      e['phone'] = 'Mobile number 1 is required';
    } else if (phone.length < 10) {
      e['phone'] = 'Enter a valid 10-digit mobile number';
    }
    if (_altPhone.text.isNotEmpty && _digits(_altPhone.text).length < 10) {
      e['alternatePhone'] = 'Alternate phone must be at least 10 digits';
    }
    final email = _email.text.trim();
    if (email.isEmpty) {
      e['email'] = 'Email ID is required';
    } else if (!_emailRe.hasMatch(email)) {
      e['email'] = 'Enter a valid email address';
    }
    final gst = _gstin.text.trim();
    if (gst.isNotEmpty && !_gstRe.hasMatch(gst) && gst.length < 10) {
      e['gstin'] = 'Please enter a valid 15-character GST number (e.g. 33AAAAA0000A1Z5)';
    }
    if (_address.text.trim().isEmpty) e['address'] = 'Address Line 1 is required';
    final pin = _pincode.text.trim();
    if (pin.isNotEmpty && !_pinRe.hasMatch(pin)) e['pincode'] = 'PIN code must be a 6-digit number';
    return e;
  }

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
  }

  /// Checks this step's fields, then moves on (or sends the application).
  void _next() {
    FocusScope.of(context).unfocus();
    final fields = _steps[_step].$3;
    final errors = {
      for (final e in _validate().entries)
        if (fields.contains(e.key)) e.key: e.value,
    };
    setState(() => _errors = {..._errors..removeWhere((k, _) => fields.contains(k)), ...errors});
    if (errors.isNotEmpty) {
      _snack('Please fill in all required fields accurately.', error: true);
      return;
    }
    if (_step < _steps.length - 1) {
      _goTo(_step + 1);
    } else {
      _submit();
    }
  }

  Future<void> _submit() async {
    final errors = _validate();
    if (errors.isNotEmpty) {
      setState(() {
        _errors = errors;
        _step = _steps.indexWhere((s) => s.$3.any(errors.containsKey));
      });
      _snack('Please fill in all required fields accurately.', error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      await _repo.register(_application());
      if (!mounted) return;
      setState(() => _submitted = true);
      _snack('Vendor registration application submitted successfully!');
    } catch (e) {
      if (!mounted) return;
      final message = e is ApiException && e.message.trim().isNotEmpty
          ? e.message
          : 'Failed to submit application. Please try again.';
      // A taken email is shown on the email field, as on the web.
      if (message.toLowerCase().contains('email')) {
        setState(() {
          _errors = {..._errors, 'email': message};
          _step = 0;
        });
      }
      _snack(message, error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// The application exactly as the website sends it.
  Json _application() {
    final phone = _digits(_phone.text);
    final contact = _contactPerson.text.trim();
    final company = _companyName.text.trim();
    final points = [
      for (final (i, s) in _stockPoints.indexed)
        <String, dynamic>{
          'location': (s.location.text.trim().isEmpty ? 'Stock Point ${i + 1}' : s.location.text).trim(),
          'address': (s.address.text.trim().isEmpty ? _address.text : s.address.text).trim(),
          'pincode': (s.pincode.text.trim().isEmpty ? _pincode.text : s.pincode.text).trim(),
          'taluk': (s.taluk.isEmpty ? _taluk : s.taluk).trim(),
          'district': (s.district.isEmpty ? _district : s.district).trim(),
          'city': [s.city, s.district, _district].firstWhere((x) => x.trim().isNotEmpty, orElse: () => '').trim(),
          'state':
              (s.state.text.trim().isEmpty ? (_state.text.trim().isEmpty ? _defaultState : _state.text) : s.state.text)
                  .trim(),
          'country':
              (s.country.trim().isEmpty ? (_country.text.trim().isEmpty ? _defaultCountry : _country.text) : s.country)
                  .trim(),
          'addressUrl': s.addressUrl.text.trim(),
          'contactPerson': (s.contactPerson.text.trim().isEmpty ? contact : s.contactPerson.text).trim(),
          'contactPhone': (s.contactPhone.text.trim().isEmpty ? phone : s.contactPhone.text).trim(),
          'isPrimary': s.isPrimary,
        },
    ];
    if (points.isNotEmpty && !points.any((p) => p['isPrimary'] == true)) points.first['isPrimary'] = true;
    final primary = points.firstWhere((p) => p['isPrimary'] == true, orElse: () => points.isEmpty ? {} : points.first);
    final vehicle = <String, dynamic>{
      'vehicleNumber': _vehicleNumber.text.trim(),
      'vehicleType': (_vehicleType ?? '').trim(),
      'vehicleBrand': _vehicleBrand.text.trim(),
      'vehicleModel': _vehicleModel.text.trim(),
      'vehicleLength': _vehicleLength.text.trim(),
      'vehicleDepth': _vehicleDepth.text.trim(),
      'vehicleWidth': _vehicleWidth.text.trim(),
      'vehicleCapacity': _vehicleCapacity.text.trim(),
      'vehicleImages': [..._vehicleImages],
    };
    final hasVehicle =
        _vehicleNumber.text.isNotEmpty ||
        (_vehicleType ?? '').isNotEmpty ||
        _vehicleBrand.text.isNotEmpty ||
        _vehicleImages.isNotEmpty;
    final district = _district.trim();
    final category = (_productCategory ?? '').trim();
    num number(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;
    return {
      'companyName': company,
      'vendorName': (contact.isEmpty ? company : contact).trim(),
      'contactPerson': contact,
      'vendorCategory': (_vendorCategory ?? '').trim(),
      'vendorType': (_vendorType ?? '').trim(),
      'gstin': _gstin.text.trim().toUpperCase(),
      'phone': phone,
      'alternatePhone': _digits(_altPhone.text),
      'email': _email.text.trim().toLowerCase(),
      'reference': _reference.text.trim(),
      'creditDays': number(_creditDays),
      'creditLimit': number(_creditLimit),
      'commission': 0,
      'status': 'pending',
      'image': _logo,
      'vendorImage': _logo,
      'logo': _logo,
      'address': _address.text.trim(),
      'pincode': _pincode.text.trim(),
      'taluk': _taluk.trim(),
      'district': district,
      'city': (_city.text.trim().isEmpty ? district : _city.text).trim(),
      'state': _state.text.trim().isEmpty ? _defaultState : _state.text.trim(),
      'country': _country.text.trim().isEmpty ? _defaultCountry : _country.text.trim(),
      'addressUrl': _addressUrl.text.trim(),
      'productCategory': category,
      'productSubCategories': [..._subcategories],
      'productSubCategory': _subcategories.join(', '),
      'primaryCategory': category.isEmpty ? 'General' : category,
      ...vehicle,
      'vehicles': hasVehicle ? [vehicle] : [],
      'documents': [..._documents],
      'stockPoints': points,
      'stockPointLocation': primary['location'] ?? '',
      'stockPointAddress': primary['address'] ?? '',
      'stockPointPincode': primary['pincode'] ?? '',
      'stockPointTaluk': primary['taluk'] ?? '',
      'stockPointDistrict': primary['district'] ?? '',
      'stockPointCity': primary['city'] ?? '',
      'stockPointState': primary['state'] ?? _defaultState,
      'stockPointCountry': primary['country'] ?? _defaultCountry,
      'stockPointAddressUrl': primary['addressUrl'] ?? '',
      'yearsInBusiness': number(_years),
      'businessDescription': _description.text.trim(),
    };
  }

  // ─── Uploads ────────────────────────────────────────────────────────────────

  String _messageOf(Object e, String fallback) =>
      e is ApiException && e.message.trim().isNotEmpty ? e.message : fallback;

  /// Asks camera or gallery, then picks photos (null when cancelled).
  Future<List<PickedUpload>?> _pickPhotos({bool multiple = false}) async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: WebColors.safety600),
              title: Text('Take a photo', style: webInputText),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: WebColors.safety600),
              title: Text(multiple ? 'Choose from gallery' : 'Choose a photo', style: webInputText),
              onTap: () => Navigator.pop(ctx, false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (camera == null) return null;
    try {
      return await pickImages(multiple: multiple && !camera, camera: camera);
    } catch (_) {
      if (mounted) _snack('Could not open the ${camera ? 'camera' : 'gallery'}.', error: true);
      return null;
    }
  }

  Future<void> _pickLogo() async {
    final picked = await _pickPhotos();
    if (picked == null || picked.isEmpty || !mounted) return;
    final file = picked.first;
    if (!file.isImage) return _snack('Please select a valid image file (JPG, PNG, or WEBP).', error: true);
    if (await file.length() > _maxLogoBytes) return _snack('Image size must be 5MB or less.', error: true);
    setState(() => _uploadingLogo = true);
    try {
      final res = await _repo.upload(file);
      if (!mounted) return;
      setState(() => _logo = str(res, const ['url']));
      _snack('Profile photo uploaded to S3 successfully!');
    } catch (e) {
      if (mounted) _snack(_messageOf(e, 'Failed to upload image file.'), error: true);
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  Future<void> _pickVehiclePhotos() async {
    final picked = await _pickPhotos(multiple: true);
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() => _uploadingVehicle = true);
    try {
      final urls = <String>[];
      for (final f in picked) {
        urls.add(str(await _repo.upload(f), const ['url']));
      }
      if (!mounted) return;
      final uploaded = urls.where((u) => u.isNotEmpty).toList();
      if (uploaded.isEmpty) return;
      setState(() => _vehicleImages.addAll(uploaded));
      _snack('${uploaded.length} vehicle photo(s) uploaded to S3!');
    } catch (e) {
      if (mounted) _snack(_messageOf(e, 'Failed to upload vehicle photo(s)'), error: true);
    } finally {
      if (mounted) setState(() => _uploadingVehicle = false);
    }
  }

  Future<void> _pickDocuments() async {
    final List<PickedUpload> picked;
    try {
      picked = await pickDocuments(multiple: true, extensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp']);
    } catch (_) {
      if (mounted) _snack('Could not open your files.', error: true);
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() => _uploadingDocs = true);
    try {
      final docs = <Json>[];
      for (final f in picked) {
        docs.add(await _repo.upload(f));
      }
      if (!mounted) return;
      setState(() => _documents.addAll(docs));
      _snack('${docs.length} document(s) uploaded to S3 successfully!');
    } catch (e) {
      if (mounted) _snack(_messageOf(e, 'Failed to upload document(s)'), error: true);
    } finally {
      if (mounted) setState(() => _uploadingDocs = false);
    }
  }

  // ─── Stock points ──────────────────────────────────────────────────────────

  void _addStockPoint() =>
      setState(() => _stockPoints.add(_StockPoint(district: _district, isPrimary: _stockPoints.isEmpty)));

  void _removeStockPoint(int i) {
    if (_stockPoints.length <= 1) return _snack('At least one stock point address is required.', error: true);
    setState(() {
      final removed = _stockPoints.removeAt(i);
      if (removed.isPrimary && _stockPoints.isNotEmpty) _stockPoints.first.isPrimary = true;
      removed.dispose();
    });
  }

  void _makePrimary(int i) => setState(() {
    for (final (j, s) in _stockPoints.indexed) {
      s.isPrimary = j == i;
    }
  });

  void _copyRegisteredAddress(_StockPoint s) {
    setState(() {
      final company = _companyName.text.trim();
      s.location.text = company.isEmpty ? 'Main Stock Point' : '$company Main Yard';
      s.address.text = _address.text;
      s.pincode.text = _pincode.text;
      s.taluk = _taluk;
      s.district = _district;
      s.city = _city.text.trim().isEmpty ? _district : _city.text;
      s.state.text = _state.text;
      s.country = _country.text;
      s.addressUrl.text = _addressUrl.text;
      s.contactPerson.text = _contactPerson.text;
      s.contactPhone.text = _phone.text;
    });
    _snack('Copied registered address to stock point.');
  }

  // ─── Leaving ───────────────────────────────────────────────────────────────

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave the application?'),
        content: const Text('The details you entered will not be saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave ?? false;
  }

  Future<void> _close() async {
    if (!await _confirmLeave() || !mounted) return;
    _exit();
  }

  void _exit() => context.canPop() ? context.pop() : context.go('/login');

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), backgroundColor: error ? const Color(0xFFB91C1C) : WebColors.slate900),
      );
  }

  // ─── Layout ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.customer(),
      child: PopScope(
        canPop: _submitted || (_step == 0 && !_dirty),
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_step > 0 && !_submitted) return _goTo(_step - 1);
          if (await _confirmLeave() && mounted) _exit();
        },
        child: Scaffold(
          backgroundColor: WebColors.slate50,
          body: _submitted ? _success() : _form(),
          // Below the form, so messages appear above the buttons.
          bottomNavigationBar: _submitted ? null : _bottomBar(),
        ),
      ),
    );
  }

  Widget _form() {
    return Column(
      children: [
        _header(),
        _stepper(),
        Expanded(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            child: ListView(
              key: ValueKey(_step),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: switch (_step) {
                0 => _companyStep(),
                1 => _addressStep(),
                2 => _supplyStep(),
                _ => _yardsStep(),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Container(
      padding: EdgeInsets.fromLTRB(18, MediaQuery.paddingOf(context).top + 10, 8, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [WebColors.slate900, WebColors.slate800, WebColors.orange950]),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: WebColors.safety600,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Color(0x4DEA580C), blurRadius: 10, offset: Offset(0, 4))],
            ),
            child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0x33F97316), borderRadius: BorderRadius.circular(99)),
                  child: Text(
                    'SUPPLIER NETWORK',
                    style: AppFonts.body(
                      size: 9.5,
                      weight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: WebColors.safety300,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Become a Vendor',
                  style: AppFonts.display(size: 21, weight: FontWeight.w700, color: Colors.white, height: 1.1),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: _close,
            icon: const Icon(Icons.close_rounded, color: Color(0xFFCBD5E1)),
          ),
        ],
      ),
    );
  }

  /// Step dots: done steps can be tapped to go back.
  Widget _stepper() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Row(
        children: [
          for (final (i, (label, icon, _)) in _steps.indexed) ...[
            if (i > 0)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    height: 2,
                    color: i <= _step ? WebColors.safety500 : WebColors.slate200,
                  ),
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: i < _step ? () => _goTo(i) : null,
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _step
                          ? const Color(0xFF059669)
                          : (i == _step ? WebColors.safety600 : WebColors.slate100),
                    ),
                    child: Icon(
                      i < _step ? Icons.check_rounded : icon,
                      size: 16,
                      color: i <= _step ? Colors.white : WebColors.slate400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: AppFonts.body(
                      size: 10.5,
                      weight: i == _step ? FontWeight.w700 : FontWeight.w500,
                      color: i == _step ? WebColors.slate900 : WebColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final last = _step == _steps.length - 1;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: WebColors.slate200)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (_step > 0) ...[
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _submitting ? null : () => _goTo(_step - 1),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Back'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: WebColors.slate700,
                    side: const BorderSide(color: WebColors.slate200),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: GradientButton(
                height: 48,
                label: last ? (_submitting ? 'Submitting…' : 'Submit Vendor Application') : 'Continue',
                icon: last ? Icons.send_rounded : Icons.arrow_forward_rounded,
                loading: _submitting,
                textStyle: AppFonts.body(size: 14, weight: FontWeight.w700, color: Colors.white),
                // Wait for uploads to finish before sending.
                onPressed: last && _uploading ? null : _next,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Step 1: company ───────────────────────────────────────────────────────

  List<Widget> _companyStep() => [
    Text(
      'Partner With RPC Builder Supply',
      style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.slate900, height: 1.2),
    ),
    const SizedBox(height: 6),
    Text(
      'Register your company to supply certified construction materials, aggregates, steel, and transport '
      'fleets directly to verified contractor projects across Tamil Nadu.',
      style: AppFonts.body(size: 13, color: WebColors.slate500, height: 1.45),
    ),
    const SizedBox(height: 14),
    const _WhyPartner(),
    const SizedBox(height: 14),
    _Section(
      number: 1,
      title: 'Vendor Profile / Company Logo',
      icon: Icons.add_photo_alternate_outlined,
      children: [_logoPicker()],
    ),
    _Section(
      number: 2,
      title: 'Basic Company Information',
      icon: Icons.apartment_rounded,
      children: [
        _field(
          'companyName',
          'Company / Firm Name',
          _companyName,
          required: true,
          hint: 'e.g. Kongu Stone Crushers & Transports',
          caps: TextCapitalization.words,
        ),
        _field(
          'contactPerson',
          'Vendor / Contact Person Name',
          _contactPerson,
          required: true,
          hint: 'e.g. Mr. Ramesh Kumar',
          caps: TextCapitalization.words,
        ),
        _PickerField(
          label: 'Vendor Category',
          hint: 'Select Vendor Category',
          value: _vendorCategory,
          options: _vendorCategories,
          onChanged: (v) => setState(() => _vendorCategory = v),
        ),
        _PickerField(
          label: 'Vendor Type',
          hint: 'Select Vendor Type',
          value: _vendorType,
          options: _vendorTypes,
          onChanged: (v) => setState(() => _vendorType = v),
        ),
        _field(
          'phone',
          'Mobile Number 1',
          _phone,
          required: true,
          hint: '10-digit primary mobile',
          keyboard: TextInputType.phone,
          maxLength: 10,
          icon: RpcIcons.call,
        ),
        _field(
          'alternatePhone',
          'Mobile Number 2 / Landline',
          _altPhone,
          hint: 'Optional secondary phone',
          keyboard: TextInputType.phone,
          maxLength: 10,
          icon: RpcIcons.call,
        ),
        _field(
          'email',
          'Email ID',
          _email,
          required: true,
          hint: 'e.g. contact@kongucrushers.com',
          keyboard: TextInputType.emailAddress,
          icon: RpcIcons.mail,
        ),
        _field(
          'gstin',
          'GST Number',
          _gstin,
          hint: 'e.g. 33AAAAA0000A1Z5',
          maxLength: 15,
          caps: TextCapitalization.characters,
        ),
        _field(
          'reference',
          'Reference / Staff Referral',
          _reference,
          hint: 'Select referral or type staff name',
          suffix: _referrals.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Choose a referral',
                  onPressed: _pickReferral,
                  icon: const Icon(Icons.people_alt_outlined, size: 19, color: WebColors.safety600),
                ),
        ),
        _field('', 'Years in Business', _years, hint: 'e.g. 8', keyboard: TextInputType.number, digitsOnly: true),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _field(
                '',
                'Credit Days',
                _creditDays,
                hint: 'e.g. 15, 30',
                keyboard: TextInputType.number,
                digitsOnly: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _field(
                '',
                'Credit Limit (₹)',
                _creditLimit,
                hint: 'e.g. 500000',
                keyboard: TextInputType.number,
                digitsOnly: true,
              ),
            ),
          ],
        ),
      ],
    ),
  ];

  Future<void> _pickReferral() async {
    final names = [
      for (final r in _referrals)
        if (str(r, const ['name']).isNotEmpty) str(r, const ['name']),
    ];
    final subtitles = {
      for (final r in _referrals)
        str(r, const ['name']): referralLabel(r),
    };
    final picked = await _pickOption(
      context,
      title: 'Reference / Staff Referral',
      options: names,
      current: _reference.text.trim(),
      subtitles: subtitles,
    );
    if (picked != null && picked.isNotEmpty) setState(() => _reference.text = picked);
  }

  Widget _logoPicker() {
    final busy = _uploadingLogo;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: WebColors.slate50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: WebColors.slate200),
          ),
          clipBehavior: Clip.antiAlias,
          child: busy
              ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)))
              : _logo.isEmpty
              ? const Icon(Icons.storefront_outlined, size: 30, color: WebColors.slate400)
              : Image.network(
                  _logo,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: WebColors.slate400),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Upload Business Logo or Shopfront Photo',
                style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.slate900),
              ),
              const SizedBox(height: 3),
              Text(
                'JPG, PNG or WEBP up to 5MB. Stored directly to high-speed AWS S3 cloud storage for official '
                'verification.',
                style: AppFonts.body(size: 11.5, color: WebColors.slate500, height: 1.35),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _SmallButton(
                    label: busy ? 'Uploading...' : (_logo.isEmpty ? 'Upload Image' : 'Change Image'),
                    icon: Icons.upload_rounded,
                    onTap: busy ? null : _pickLogo,
                  ),
                  if (_logo.isNotEmpty && !busy)
                    _SmallButton(
                      label: 'Remove',
                      icon: Icons.delete_outline_rounded,
                      danger: true,
                      onTap: () => setState(() => _logo = ''),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── Step 2: address ───────────────────────────────────────────────────────

  List<Widget> _addressStep() => [
    _Section(
      number: 3,
      title: 'Registered Address Details',
      icon: Icons.location_on_outlined,
      children: [
        _field(
          'address',
          'Address Line 1',
          _address,
          required: true,
          hint: 'Door No, Street Name, Industrial Estate, Main Road',
          maxLines: 2,
        ),
        _field(
          'pincode',
          'Postal Code / PIN Code',
          _pincode,
          hint: 'e.g. 638052',
          keyboard: TextInputType.number,
          maxLength: 6,
          digitsOnly: true,
        ),
        _PickerField(
          label: 'District',
          hint: 'Select District',
          value: _district,
          options: tamilNaduDistricts,
          clearable: false,
          onChanged: (v) => setState(() {
            _district = v ?? _defaultDistrict;
            final taluks = _taluksOf(_district);
            _taluk = taluks.isEmpty ? '' : taluks.first;
          }),
        ),
        _PickerField(
          label: 'Taluk',
          hint: 'Select Taluk',
          value: _taluk.isEmpty ? null : _taluk,
          options: _taluksOf(_district),
          onChanged: (v) => setState(() => _taluk = v ?? ''),
        ),
        _field('', 'City / Town', _city, hint: 'e.g. Erode, Bhavani', caps: TextCapitalization.words),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _field('', 'State', _state, hint: 'Tamil Nadu')),
            const SizedBox(width: 10),
            Expanded(child: _field('', 'Country', _country, hint: 'India')),
          ],
        ),
        _mapLinkField('Google Maps Location Link (Optional)', _addressUrl, hint: 'https://maps.app.goo.gl/...'),
      ],
    ),
  ];

  Widget _mapLinkField(String label, TextEditingController c, {required String hint}) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: c,
      builder: (context, value, _) => _field(
        '',
        label,
        c,
        hint: hint,
        keyboard: TextInputType.url,
        icon: Icons.map_outlined,
        suffix: value.text.trim().isEmpty
            ? null
            : TextButton.icon(
                onPressed: () => _openLink(value.text.trim()),
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: const Text('Test Link'),
                style: TextButton.styleFrom(foregroundColor: WebColors.safety600),
              ),
      ),
    );
  }

  Future<void> _openLink(String link) async {
    final uri = Uri.tryParse(link.startsWith('http') ? link : 'https://$link');
    final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) _snack('Could not open this link.', error: true);
  }

  // ─── Step 3: supply and fleet ──────────────────────────────────────────────

  List<Widget> _supplyStep() {
    final subs = _subcategoryOptions;
    return [
      _Section(
        number: 4,
        title: 'Supply Details & Product Categories',
        icon: Icons.inventory_2_outlined,
        children: [
          _PickerField(
            label: 'Primary Product Category',
            hint: 'Select Category (e.g. Aggregates, M-Sand, Cement, TMT Steel)',
            value: _productCategory,
            options: _productCategoryNames,
            onChanged: (v) => setState(() {
              _productCategory = v;
              _subcategories.clear();
            }),
          ),
          if (subs.isNotEmpty) ...[
            const WebFieldLabel('Product Subcategories Supplied'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in subs)
                  FilterChip(
                    label: Text(s),
                    selected: _subcategories.contains(s),
                    showCheckmark: true,
                    checkmarkColor: Colors.white,
                    selectedColor: WebColors.safety600,
                    backgroundColor: Colors.white,
                    labelStyle: AppFonts.body(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: _subcategories.contains(s) ? Colors.white : WebColors.slate700,
                    ),
                    side: BorderSide(color: _subcategories.contains(s) ? WebColors.safety500 : WebColors.slate200),
                    onSelected: (on) => setState(() => on ? _subcategories.add(s) : _subcategories.remove(s)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
      _Section(
        number: 5,
        title: 'Vehicle & Transport Details',
        optional: true,
        icon: Icons.local_shipping_outlined,
        children: [
          _field('', 'Vehicle Number', _vehicleNumber, hint: 'e.g. TN 33 AB 1234', caps: TextCapitalization.characters),
          _PickerField(
            label: 'Vehicle Type',
            hint: 'Select Type',
            value: _vehicleType,
            options: [for (final (value, _) in vendorVehicleTypes) value],
            labels: {for (final (value, label) in vendorVehicleTypes) value: label},
            onChanged: (v) => setState(() => _vehicleType = v),
          ),
          _field('', 'Vehicle Brand', _vehicleBrand, hint: 'e.g. Tata, Ashok Leyland, BharatBenz'),
          _field('', 'Vehicle Model', _vehicleModel, hint: 'e.g. Signa 2823.K, 2820 Tipper'),
          _field('', 'Capacity (CFT / Tons)', _vehicleCapacity, hint: 'e.g. 500 CFT / 25 Tons'),
          const WebFieldLabel('Dimensions (L × W × D)'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (c, hint)) in [
                (_vehicleLength, 'L (ft)'),
                (_vehicleWidth, 'W (ft)'),
                (_vehicleDepth, 'D (ft)'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _field(
                    '',
                    null,
                    c,
                    hint: hint,
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ],
          ),
          const WebFieldLabel('Vehicle Photos (Uploaded directly to AWS S3)'),
          _Thumbnails(urls: _vehicleImages, onRemove: (i) => setState(() => _vehicleImages.removeAt(i))),
          _UploadTile(
            label: 'Upload Vehicle Photos',
            caption: '${_vehicleImages.length} photos attached',
            icon: Icons.add_a_photo_outlined,
            busy: _uploadingVehicle,
            onTap: _pickVehiclePhotos,
          ),
        ],
      ),
    ];
  }

  // ─── Step 4: documents, yards and notes ────────────────────────────────────

  List<Widget> _yardsStep() => [
    _Section(
      number: 6,
      title: 'Business Documents & Certificates',
      icon: Icons.description_outlined,
      children: [
        Text(
          'Upload GST Certificate, PAN Card, MSME / Udyam, Quarry License, or RC books (PDF or images). '
          'All files are securely pushed to AWS S3.',
          style: AppFonts.body(size: 12, color: WebColors.slate500, height: 1.4),
        ),
        const SizedBox(height: 10),
        for (final (i, d) in _documents.indexed)
          _DocumentRow(document: d, onRemove: () => setState(() => _documents.removeAt(i))),
        _UploadTile(
          label: 'Attach Business Documents',
          caption: '${_documents.length} documents attached',
          icon: Icons.attach_file_rounded,
          busy: _uploadingDocs,
          onTap: _pickDocuments,
        ),
      ],
    ),
    _Section(
      number: 7,
      title: 'Stock Point / Yard Address Details (${_stockPoints.length})',
      icon: Icons.warehouse_outlined,
      action: _SmallButton(label: 'Add Another Yard', icon: Icons.add_rounded, onTap: _addStockPoint),
      children: [for (final (i, s) in _stockPoints.indexed) _stockPointCard(i, s)],
    ),
    _Section(
      number: 8,
      title: 'Business Capabilities & Additional Notes',
      icon: Icons.notes_rounded,
      children: [
        _field(
          '',
          null,
          _description,
          hint:
              'Describe manufacturing or crushing plant capacity, fleet sizes, batch certifications, production tolerances...',
          maxLines: 5,
        ),
      ],
    ),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.verified_user_outlined, size: 16, color: WebColors.slate400),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'By submitting this application, you declare that all furnished company information is authentic and verifiable.',
            style: AppFonts.body(size: 11.5, color: WebColors.slate500, height: 1.4),
          ),
        ),
      ],
    ),
  ];

  Widget _stockPointCard(int i, _StockPoint s) {
    final name = s.location.text.trim();
    final taluks = _taluksOf(s.district);
    return Container(
      key: s.key,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      decoration: BoxDecoration(
        color: s.isPrimary ? WebColors.safety50 : WebColors.slate50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.isPrimary ? WebColors.safety200 : WebColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: s.isPrimary ? WebColors.safety600 : WebColors.slate400,
                child: Text(
                  '${i + 1}',
                  style: AppFonts.body(size: 11, weight: FontWeight.w700, color: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name.isEmpty ? 'Stock Point #${i + 1}' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.body(size: 13.5, weight: FontWeight.w700, color: WebColors.slate900),
                ),
              ),
              if (_stockPoints.length > 1)
                IconButton(
                  tooltip: 'Remove yard',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _removeStockPoint(i),
                  icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Color(0xFFDC2626)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (s.isPrimary)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: WebColors.safety100, borderRadius: BorderRadius.circular(99)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, size: 12, color: WebColors.safety600),
                      const SizedBox(width: 3),
                      Text(
                        'Primary Yard',
                        style: AppFonts.body(size: 11, weight: FontWeight.w700, color: WebColors.safety700),
                      ),
                    ],
                  ),
                )
              else
                _SmallButton(label: 'Make Primary', icon: Icons.star_outline_rounded, onTap: () => _makePrimary(i)),
              _SmallButton(
                label: 'Same as Registered Address',
                icon: Icons.content_copy_rounded,
                onTap: () => _copyRegisteredAddress(s),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _field(
            '',
            'Stock Point / Yard Name',
            s.location,
            hint: 'e.g. SIPCOT Yard, Perundurai Crusher Unit 2',
            caps: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
          ),
          _field('', 'Yard Address Line 1', s.address, hint: 'Yard Plot/Shed No., Industrial Estate, Bypass Road'),
          _field(
            '',
            'PIN Code',
            s.pincode,
            hint: 'e.g. 638052',
            keyboard: TextInputType.number,
            maxLength: 6,
            digitsOnly: true,
          ),
          _PickerField(
            label: 'District',
            hint: 'Select District',
            value: s.district.isEmpty ? null : s.district,
            options: tamilNaduDistricts,
            clearable: false,
            onChanged: (v) => setState(() {
              s.district = v ?? _defaultDistrict;
              final list = _taluksOf(s.district);
              s.taluk = list.isEmpty ? '' : list.first;
            }),
          ),
          _PickerField(
            label: 'Taluk',
            hint: 'Select Taluk',
            value: s.taluk.isEmpty ? null : s.taluk,
            options: taluks,
            onChanged: (v) => setState(() => s.taluk = v ?? ''),
          ),
          _field('', 'State', s.state, hint: 'Tamil Nadu'),
          _mapLinkField(
            'Yard Google Maps Link (Optional)',
            s.addressUrl,
            hint: 'Paste Google Maps link for stock point yard',
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  '',
                  'Yard Contact Person',
                  s.contactPerson,
                  hint: 'e.g. Mr. Senthil',
                  caps: TextCapitalization.words,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  '',
                  'Yard Contact Mobile',
                  s.contactPhone,
                  hint: 'e.g. 9876543210',
                  keyboard: TextInputType.phone,
                  maxLength: 10,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Success ───────────────────────────────────────────────────────────────

  Widget _success() {
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Opacity(
              opacity: v.clamp(0, 1),
              child: Transform.scale(scale: 0.9 + 0.1 * v, child: child),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: WebColors.slate200),
                boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 30, offset: Offset(0, 14))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: const BoxDecoration(color: Color(0xFFECFDF5), shape: BoxShape.circle),
                    child: const Icon(Icons.check_circle_rounded, size: 56, color: Color(0xFF059669)),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Application Received Successfully',
                    textAlign: TextAlign.center,
                    style: AppFonts.display(size: 21, weight: FontWeight.w700, color: WebColors.slate900, height: 1.2),
                  ),
                  const SizedBox(height: 10),
                  Text.rich(
                    TextSpan(
                      style: AppFonts.body(size: 13.5, color: WebColors.slate500, height: 1.5),
                      children: [
                        const TextSpan(text: 'Thank you, '),
                        TextSpan(
                          text: _companyName.text.trim(),
                          style: const TextStyle(fontWeight: FontWeight.w700, color: WebColors.slate900),
                        ),
                        const TextSpan(
                          text:
                              '! Your vendor registration has been received. Our vendor onboarding team will review '
                              'your business credentials. All images and documents have been securely archived into '
                              'our AWS cloud storage.',
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 22),
                  GradientButton(
                    height: 48,
                    label: 'Back to Home',
                    icon: Icons.arrow_forward_rounded,
                    textStyle: AppFonts.body(size: 14, weight: FontWeight.w700, color: Colors.white),
                    onPressed: _exit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── Field ─────────────────────────────────────────────────────────────────

  /// A labelled text field; [key] names its check (empty for none). Typing
  /// clears the field's error.
  Widget _field(
    String key,
    String? label,
    TextEditingController controller, {
    String hint = '',
    bool required = false,
    TextInputType? keyboard,
    int? maxLength,
    bool digitsOnly = false,
    TextCapitalization caps = TextCapitalization.none,
    int maxLines = 1,
    IconData? icon,
    Widget? suffix,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) WebFieldLabel(label, required: required),
          TextField(
            controller: controller,
            keyboardType: maxLines > 1 ? TextInputType.multiline : keyboard,
            textCapitalization: caps,
            maxLength: maxLength,
            maxLines: maxLines,
            minLines: maxLines > 1 ? maxLines : null,
            inputFormatters: digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
            style: webInputText,
            decoration: webInputDecoration(
              hint: hint,
              icon: icon,
              suffix: suffix,
            ).copyWith(counterText: '', errorText: key.isEmpty ? null : _errors[key], errorMaxLines: 2),
            onChanged: (v) {
              if (key.isNotEmpty && _errors.containsKey(key)) setState(() => _errors.remove(key));
              onChanged?.call(v);
            },
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Pieces
// ═══════════════════════════════════════════════════════════════════════════

/// "Why Partner" from the website, as a card.
class _WhyPartner extends StatelessWidget {
  const _WhyPartner();

  static const _points = [
    (
      Icons.receipt_long_outlined,
      'Recurring Orders',
      'Direct purchase orders across active contractor sites and infrastructure builds.',
    ),
    (
      Icons.star_outline_rounded,
      'Transparent Scorecards',
      'Earn positive ratings from both RPC engineers and customers to unlock priority allocations.',
    ),
    (
      Icons.warehouse_outlined,
      'Stock Point Recognition',
      'Optimize deliveries from your verified yard or crushing plants with direct route planning.',
    ),
    (
      Icons.local_shipping_outlined,
      'Fleet Logistics Support',
      'Register your vehicle fleet for dedicated site-to-site transit assignments and swift batch payouts.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [WebColors.slate900, WebColors.slate800]),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'WHY PARTNER',
            style: AppFonts.body(size: 10, weight: FontWeight.w800, letterSpacing: 1.4, color: WebColors.safety300),
          ),
          const SizedBox(height: 3),
          Text(
            'Steady Volume & Timely Settlements',
            style: AppFonts.display(size: 16, weight: FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(height: 10),
          for (final (icon, title, text) in _points)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: const Color(0x26F97316), borderRadius: BorderRadius.circular(9)),
                    child: Icon(icon, size: 17, color: WebColors.safety400),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$title\n',
                            style: AppFonts.body(size: 12.5, weight: FontWeight.w700, color: Colors.white),
                          ),
                          TextSpan(
                            text: text,
                            style: AppFonts.body(size: 11.5, color: const Color(0xFFCBD5E1), height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A numbered form section card ("2. Basic Company Information").
class _Section extends StatelessWidget {
  const _Section({
    required this.number,
    required this.title,
    required this.icon,
    required this.children,
    this.optional = false,
    this.action,
  });

  final int number;
  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool optional;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: WebColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: WebColors.safety50, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 17, color: WebColors.safety600),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: '$number. $title',
                    children: [
                      if (optional)
                        TextSpan(
                          text: '  (Optional)',
                          style: AppFonts.body(size: 11.5, weight: FontWeight.w500, color: WebColors.slate400),
                        ),
                    ],
                  ),
                  style: AppFonts.body(size: 14.5, weight: FontWeight.w700, color: WebColors.slate900),
                ),
              ),
            ],
          ),
          if (action != null) ...[const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: action)],
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// An input-looking field that opens a list to pick from.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.hint,
    required this.value,
    required this.options,
    required this.onChanged,
    this.clearable = true,
    this.labels = const {},
  });

  final String label;
  final String hint;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;

  /// Offers a "none" row that clears the choice.
  final bool clearable;

  /// Text shown for an option whose label differs from its value.
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) {
    final current = value;
    final empty = current == null || current.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebFieldLabel(label),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: options.isEmpty && empty
                ? null
                : () async {
                    final picked = await _pickOption(
                      context,
                      title: label,
                      options: options,
                      current: current,
                      clearLabel: clearable ? hint : null,
                      labels: labels,
                    );
                    if (picked != null) onChanged(picked.isEmpty ? null : picked);
                  },
            child: InputDecorator(
              isEmpty: empty,
              decoration: webInputDecoration(
                hint: options.isEmpty && empty ? 'No options yet' : hint,
                suffix: const Icon(Icons.keyboard_arrow_down_rounded, color: WebColors.slate400),
              ),
              child: Text(
                labels[current] ?? current ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: webInputText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bottom-sheet list (with search for long lists). Pops the choice, '' for
/// the [clearLabel] row, or null when dismissed.
Future<String?> _pickOption(
  BuildContext context, {
  required String title,
  required List<String> options,
  String? current,
  String? clearLabel,
  Map<String, String> subtitles = const {},
  Map<String, String> labels = const {},
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (_) => Theme(
      data: AppTheme.customer(),
      child: _OptionSheet(
        title: title,
        options: options,
        current: current,
        clearLabel: clearLabel,
        subtitles: subtitles,
        labels: labels,
      ),
    ),
  );
}

class _OptionSheet extends StatefulWidget {
  const _OptionSheet({
    required this.title,
    required this.options,
    required this.current,
    required this.clearLabel,
    required this.subtitles,
    required this.labels,
  });

  final String title;
  final List<String> options;
  final String? current;
  final String? clearLabel;
  final Map<String, String> subtitles;
  final Map<String, String> labels;

  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    String labelOf(String o) => widget.labels[o] ?? o;
    final shown =
        q.isEmpty ? widget.options : widget.options.where((o) => labelOf(o).toLowerCase().contains(q)).toList();
    final clear = widget.clearLabel;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Text(
                  widget.title,
                  style: AppFonts.display(size: 17, weight: FontWeight.w700, color: WebColors.slate900),
                ),
              ),
              if (widget.options.length > 8)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    style: webInputText,
                    decoration: webInputDecoration(hint: 'Search', icon: Icons.search_rounded),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (clear != null && q.isEmpty)
                      ListTile(
                        title: Text(clear, style: AppFonts.body(size: 14, color: WebColors.slate400)),
                        onTap: () => Navigator.pop(context, ''),
                      ),
                    for (final o in shown)
                      ListTile(
                        title: Text(
                          labelOf(o),
                          style: AppFonts.body(
                            size: 14,
                            weight: o == widget.current ? FontWeight.w700 : FontWeight.w500,
                            color: o == widget.current ? WebColors.safety600 : WebColors.slate900,
                          ),
                        ),
                        subtitle: (widget.subtitles[o] ?? '').isEmpty
                            ? null
                            : Text(widget.subtitles[o]!, style: AppFonts.body(size: 12, color: WebColors.slate500)),
                        trailing: o == widget.current
                            ? const Icon(Icons.check_rounded, color: WebColors.safety600)
                            : null,
                        onTap: () => Navigator.pop(context, o),
                      ),
                    if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No matches',
                          textAlign: TextAlign.center,
                          style: AppFonts.body(size: 13, color: WebColors.slate400),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, required this.icon, required this.onTap, this.danger = false});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFDC2626) : WebColors.slate700;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 34),
        textStyle: AppFonts.body(size: 12, weight: FontWeight.w600),
        side: BorderSide(color: danger ? const Color(0xFFFECACA) : WebColors.slate200),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// A dashed-looking upload area with a caption.
class _UploadTile extends StatelessWidget {
  const _UploadTile({
    required this.label,
    required this.caption,
    required this.icon,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final String caption;
  final IconData icon;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: WebColors.safety50,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: WebColors.safety200),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : Icon(icon, color: WebColors.safety600),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        busy ? 'Uploading...' : label,
                        style: AppFonts.body(size: 13.5, weight: FontWeight.w700, color: WebColors.safety700),
                      ),
                      Text(caption, style: AppFonts.body(size: 11.5, color: WebColors.slate500)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Thumbnails extends StatelessWidget {
  const _Thumbnails({required this.urls, required this.onRemove});
  final List<String> urls;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    if (urls.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, url) in urls.indexed)
            Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    width: 70,
                    height: 70,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 70,
                      height: 70,
                      color: WebColors.slate100,
                      child: const Icon(Icons.image_outlined, color: WebColors.slate400),
                    ),
                  ),
                ),
                Positioned(
                  top: -6,
                  right: -6,
                  child: InkWell(
                    onTap: () => onRemove(i),
                    child: const CircleAvatar(
                      radius: 11,
                      backgroundColor: Color(0xFFDC2626),
                      child: Icon(Icons.close_rounded, size: 13, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.document, required this.onRemove});
  final Json document;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final pdf = str(document, const ['fileType']) == 'pdf';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: WebColors.slate50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WebColors.slate200),
      ),
      child: Row(
        children: [
          Icon(
            pdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
            color: pdf ? const Color(0xFFDC2626) : WebColors.brand600,
          ),
          const SizedBox(width: 10),
          // The file name only, as on the web.
          Expanded(
            child: Text(
              str(document, const ['name'], 'Document'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.slate900),
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 18, color: WebColors.slate400),
          ),
        ],
      ),
    );
  }
}
