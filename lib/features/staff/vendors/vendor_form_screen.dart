import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/map_location_picker.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_directory.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Add / edit vendor — AddVendor.jsx. Six steps (basic, commercial, address,
// supply, vehicles, documents); same validation and payload as the web form.
// ═══════════════════════════════════════════════════════════════════════════

const _fixedState = 'Tamil Nadu';
const _fixedCountry = 'India';
const _addNew = '\u0000add';

final _mapLinkRe = RegExp(
  r'^https?://(www\.)?(google\.[a-z.]+/maps|maps\.google\.[a-z.]+|maps\.app\.goo\.gl|goo\.gl/maps)',
  caseSensitive: false,
);
final _coordsRe = RegExp(r'^-?\d{1,2}(\.\d+)?\s*,\s*-?\d{1,3}(\.\d+)?$');
final _pinRe = RegExp(r'^\d{6}$');

bool _looksLikeMapLink(String v) => _mapLinkRe.hasMatch(v.trim()) || _coordsRe.hasMatch(v.trim());
String _digits(String v) => v.replaceAll(RegExp(r'\D'), '');
String _numText(num? n) => n == null ? '' : (n == n.roundToDouble() ? n.toInt().toString() : n.toString());
num? _parseNum(String v) => num.tryParse(v.trim().replaceAll(',', ''));

/// A Google Maps link and the pincode / coordinates the backend reads from it.
class _Loc {
  _Loc({String url = '', this.pincode = '', this.lat, this.lng, this.autoDistrict})
    : url = TextEditingController(text: url),
      // The edit page keeps a saved link's pincode without looking it up again.
      lastResolved = _pinRe.hasMatch(pincode) ? url.trim() : null;

  final TextEditingController url;
  String pincode;
  num? lat;
  num? lng;
  String status = 'idle'; // idle | loading | found | error
  String message = '';
  String? lastResolved;
  Timer? timer;

  /// What the last link / map pin filled into this block's address and
  /// district (a new block's default district counts): a new link may replace
  /// these, never a value typed or picked by hand.
  String autoAddress = '';
  String? autoDistrict;

  void dispose() {
    timer?.cancel();
    url.dispose();
  }
}

class _BranchDraft {
  _BranchDraft({
    String title = '',
    String address = '',
    String contactPerson = '',
    String contactPhone = '',
    num radius = 25,
    required this.loc,
    this.district = 'Erode',
    this.taluk = '',
    this.addressType = 'Branch',
    this.isPrimary = false,
  }) : title = TextEditingController(text: title),
       address = TextEditingController(text: address),
       contactPerson = TextEditingController(text: contactPerson),
       contactPhone = TextEditingController(text: contactPhone),
       radius = TextEditingController(text: _numText(radius));

  factory _BranchDraft.fromJson(Json b, int index) => _BranchDraft(
    title: str(b, const ['addressTitle'], 'Branch ${index + 1}'),
    address: str(b, const ['address']),
    contactPerson: str(b, const ['contactPerson']),
    contactPhone: str(b, const ['contactPhone']),
    radius: numOr(b, const ['radius'], 25),
    district: str(b, const ['district'], 'Erode'),
    taluk: str(b, const ['taluk']),
    addressType: str(b, const ['addressType'], 'Branch'),
    isPrimary: boolOr(b, const ['isPrimary']),
    loc: _Loc(
      url: str(b, const ['locationUrl', 'addressUrl']),
      pincode: str(b, const ['pincode', 'postalCode']),
      lat: numOrNull(b, const ['latitude']),
      lng: numOrNull(b, const ['longitude']),
    ),
  );

  final TextEditingController title;
  final TextEditingController address;
  final TextEditingController contactPerson;
  final TextEditingController contactPhone;
  final TextEditingController radius;
  final _Loc loc;
  String district;
  String taluk;
  String addressType;
  bool isPrimary;

  /// AddVendor.jsx validates a branch only once something was typed in it.
  bool get filled =>
      address.text.trim().isNotEmpty ||
      title.text.trim().isNotEmpty ||
      loc.url.text.trim().isNotEmpty ||
      loc.pincode.trim().isNotEmpty;

  bool get hasData =>
      address.text.trim().isNotEmpty ||
      district.trim().isNotEmpty ||
      title.text.trim().isNotEmpty ||
      loc.pincode.trim().isNotEmpty;

  Json toJson() {
    final r = _parseNum(radius.text) ?? 0;
    final url = loc.url.text.trim();
    return {
      'addressType': addressType,
      'addressTitle': title.text.trim(),
      'address': address.text.trim(),
      'postalCode': loc.pincode,
      'pincode': loc.pincode,
      'district': district,
      'taluk': taluk,
      'state': _fixedState,
      'country': _fixedCountry,
      'contactPerson': contactPerson.text.trim(),
      'contactPhone': contactPhone.text.trim(),
      'addressUrl': url,
      'locationUrl': url,
      'radius': r > 0 ? r : 25,
      'latitude': loc.lat,
      'longitude': loc.lng,
      'isPrimary': isPrimary,
    };
  }

  void dispose() {
    for (final c in [title, address, contactPerson, contactPhone, radius]) {
      c.dispose();
    }
    loc.dispose();
  }
}

class _SupplyDraft {
  _SupplyDraft(this.line) : qty = TextEditingController(text: _numText(line.stockQuantity));
  final SupplyLine line;
  final TextEditingController qty;
}

class _VehicleDraft {
  _VehicleDraft([Json v = const {}])
    : number = TextEditingController(text: str(v, const ['vehicleNumber'])),
      brand = TextEditingController(text: str(v, const ['vehicleBrand'])),
      model = TextEditingController(text: str(v, const ['vehicleModel'])),
      capacity = TextEditingController(text: str(v, const ['vehicleCapacity'])),
      length = TextEditingController(text: str(v, const ['vehicleLength'])),
      depth = TextEditingController(text: str(v, const ['vehicleDepth'])),
      width = TextEditingController(text: str(v, const ['vehicleWidth'])),
      type = str(v, const ['vehicleType']),
      images = v['vehicleImages'] is List
          ? (v['vehicleImages'] as List).map((e) => '$e').toList()
          : <String>[];

  final TextEditingController number, brand, model, capacity, length, depth, width;
  String type;
  List<String> images;
  bool uploading = false;

  bool get hasData =>
      [number, brand, model, capacity].any((c) => c.text.trim().isNotEmpty) ||
      type.trim().isNotEmpty ||
      images.isNotEmpty;

  Json toJson() => {
    'vehicleNumber': number.text.trim().toUpperCase(),
    'vehicleType': type,
    'vehicleBrand': brand.text.trim(),
    'vehicleModel': model.text.trim(),
    'vehicleLength': length.text.trim(),
    'vehicleDepth': depth.text.trim(),
    'vehicleWidth': width.text.trim(),
    'vehicleCapacity': capacity.text.trim(),
    'vehicleImages': images,
  };

  void dispose() {
    for (final c in [number, brand, model, capacity, length, depth, width]) {
      c.dispose();
    }
  }
}

class VendorFormScreen extends StatefulWidget {
  const VendorFormScreen({super.key, this.vendorId, this.district});

  /// Set when editing (`/staff/vendors/:id/edit`).
  final String? vendorId;

  /// Pre-filled district (the Vendor Assignment "Add vendor in district" shortcut).
  final String? district;

  @override
  State<VendorFormScreen> createState() => _VendorFormScreenState();
}

class _VendorFormScreenState extends State<VendorFormScreen> {
  static const _steps = [
    ('Basic', Icons.badge_outlined),
    ('Commercial', Icons.payments_outlined),
    ('Address', Icons.location_on_outlined),
    ('Supply', Icons.inventory_2_outlined),
    ('Vehicles', Icons.local_shipping_outlined),
    ('Documents', Icons.folder_open_outlined),
  ];

  bool get _isEdit => (widget.vendorId ?? '').isNotEmpty;
  late final VendorRepository _repo = VendorRepository.of(context);
  final _formKey = GlobalKey<FormState>();

  bool _loading = true;
  Object? _loadError;
  int _step = 0;
  bool _saving = false;
  bool _submitted = false;
  Map<int, List<String>> _errors = const {};

  // Masters
  List<VendorMaster> _categories = const [];
  List<VendorMaster> _types = const [];
  List<Json> _productCategories = const [];
  List<Json> _products = const [];
  final Map<String, List<String>> _taluks = {};

  // Basic
  String _code = '';
  final _vendorName = TextEditingController();
  final _company = TextEditingController();
  DateTime? _dob;
  String _dobRaw = '';
  String _image = '';
  bool _uploadingImage = false;
  String _category = '';
  String _type = '';
  String _status = 'active';
  bool _hasGst = false;
  final _gstin = TextEditingController();
  final _email = TextEditingController();
  final _mobile1 = TextEditingController();
  final _mobile2 = TextEditingController();

  // Commercial
  final _creditDays = TextEditingController(text: '0');
  final _creditLimit = TextEditingController(text: '0');
  final _commission = TextEditingController(text: '0');
  final _reference = TextEditingController();

  // Address
  final _address = TextEditingController();
  // A new vendor's district is a default until picked, so a link may set it.
  _Loc _head = _Loc(autoDistrict: 'Erode');
  String _district = 'Erode';
  String _taluk = '';
  final _radius = TextEditingController(text: '25');
  final List<_BranchDraft> _branches = [];

  // Supply / vehicles / documents
  final List<_SupplyDraft> _supply = [];
  final List<_VehicleDraft> _vehicles = [];
  final List<Json> _documents = [];
  int _uploadingDocs = 0;

  /// The saved vendor (edit mode) — its `canManage` opens the form to staff
  /// without the update permission, like the web.
  VendorRecord? _loaded;

  /// Active customers (GET /customers?isActive=true) for "Reachable Customers
  /// in Service Radius"; null while loading.
  List<Json>? _customers;

  @override
  void initState() {
    super.initState();
    final d = widget.district?.trim() ?? '';
    if (d.isNotEmpty) _district = d;
    _load();
    _loadCustomers();
  }

  Future<void> _loadCustomers() async {
    final list = await _safe(_repo.activeCustomers(), const <Json>[]);
    if (mounted) setState(() => _customers = list);
  }

  @override
  void dispose() {
    for (final c in [
      _vendorName,
      _company,
      _gstin,
      _email,
      _mobile1,
      _mobile2,
      _creditDays,
      _creditLimit,
      _commission,
      _reference,
      _address,
      _radius,
    ]) {
      c.dispose();
    }
    _head.dispose();
    for (final b in _branches) {
      b.dispose();
    }
    for (final s in _supply) {
      s.qty.dispose();
    }
    for (final v in _vehicles) {
      v.dispose();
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
      final vendorFuture = _isEdit ? _repo.vendor(widget.vendorId!) : null;
      final results = await Future.wait<Object?>([
        _safe(_repo.categories(), const <VendorMaster>[]),
        _safe(_repo.types(), const <VendorMaster>[]),
        _safe(_repo.productCategories(), const <Json>[]),
        _safe(_repo.products(), const <Json>[]),
        _isEdit ? Future.value('') : _safe(_repo.nextVendorCode(), ''),
        ?vendorFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<VendorMaster>;
        _types = results[1] as List<VendorMaster>;
        _productCategories = results[2] as List<Json>;
        _products = results[3] as List<Json>;
        _code = results[4] as String;
        if (_isEdit) _fill(results[5] as VendorRecord);
        if (_supply.isEmpty) _supply.add(_SupplyDraft(SupplyLine()));
        if (_vehicles.isEmpty) _vehicles.add(_VehicleDraft());
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  /// Populate the form from a saved vendor (AddVendor.jsx edit mode).
  void _fill(VendorRecord v) {
    final r = v.raw;
    _loaded = v;
    _code = v.code;
    _vendorName.text = str(r, const ['vendorName', 'contactPerson']);
    _company.text = str(r, const ['companyName']);
    _dobRaw = v.dob;
    _dob = parseDob(v.dob);
    _image = v.image;
    _category = v.category;
    _type = v.type;
    _status = v.status;
    _hasGst = v.gstin.trim().isNotEmpty;
    _gstin.text = v.gstin;
    _email.text = v.email;
    _mobile1.text = str(r, const ['phone', 'mobileNumber']);
    _mobile2.text = v.alternatePhone;
    _creditDays.text = _numText(v.creditDays);
    _creditLimit.text = _numText(v.creditLimit);
    _commission.text = _numText(v.commission);
    _reference.text = v.reference;
    _address.text = v.address;
    _head.dispose();
    _head = _Loc(url: v.locationUrl, pincode: str(r, const ['pincode']), lat: v.latitude, lng: v.longitude);
    _district = str(r, const ['district'], 'Erode');
    _taluk = v.taluk;
    _radius.text = _numText(v.radius);
    final rawBranches = asJsonList(r['branchAddresses']).isNotEmpty
        ? asJsonList(r['branchAddresses'])
        : asJsonList(r['addresses']);
    for (var i = 0; i < rawBranches.length; i++) {
      _branches.add(_BranchDraft.fromJson(rawBranches[i], i));
    }
    for (final l in v.supplyLines) {
      // The web edit page loads saved rows as retail or wholesale ("both" is offered for new choices).
      l.supplyType = l.supplyType == 'retail' ? 'retail' : 'wholesale';
      _supply.add(_SupplyDraft(l));
    }
    for (final veh in v.vehicles) {
      _vehicles.add(_VehicleDraft(veh));
    }
    _documents.addAll(v.documents);
  }

  // ─── Location URL → pincode (600 ms debounce, like the web) ──────────────

  void _locChanged(_Loc loc) {
    final t = loc.url.text.trim();
    loc.timer?.cancel();
    if (t.isEmpty) {
      setState(() {
        loc
          ..pincode = ''
          ..lat = null
          ..lng = null
          ..status = 'idle'
          ..message = ''
          ..lastResolved = '';
      });
      return;
    }
    if (t == loc.lastResolved) return;
    loc.timer = Timer(const Duration(milliseconds: 600), () => _resolve(loc, t));
  }

  Future<void> _resolve(_Loc loc, String url) async {
    if (!mounted) return;
    loc.lastResolved = url;
    setState(() => loc.status = 'loading');
    try {
      final res = await _repo.resolveLocation(url);
      if (!mounted || loc.url.text.trim() != url) return;
      final fill = await linkFillFrom(res);
      if (!mounted || loc.url.text.trim() != url) return;
      final pin = fill.pincode;
      setState(() {
        if (fill.hasSpot) {
          loc
            ..lat = fill.lat
            ..lng = fill.lng;
        }
        loc.pincode = pin;
        _fillBlock(loc, fill.address, fill.district);
        if (pin.isNotEmpty) {
          loc
            ..status = 'found'
            ..message = fill.message;
        } else {
          loc
            ..status = 'error'
            ..message = fill.hasSpot
                ? 'No pincode found for this map location. Paste the exact Google Maps link of the place.'
                : 'Could not read a location from this link. Paste a Google Maps link or coordinates.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loc
          ..lastResolved =
              '' // allow a retry with the same link
          ..pincode = ''
          ..status = 'error'
          ..message = e is ApiException
              ? e.message
              : 'Could not get the pincode from this link. Please try again.';
      });
    }
  }

  Future<void> _paste(_Loc loc) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    loc.url.text = text;
    _locChanged(loc);
  }

  /// Map pin → its Google Maps link in [loc] and the pincode lookup a pasted
  /// link gets; [apply] fills that address block's street and district.
  Future<void> _pickOnMap(_Loc loc, void Function(PickedLocation picked) apply) async {
    final picked = await pickLocationOnMap(context, initialUrl: loc.url.text, resolve: _repo.resolveLocation);
    if (picked == null || !mounted) return;
    final url = picked.mapsUrl;
    loc.timer?.cancel();
    loc.url.text = url;
    setState(() {
      apply(picked);
      if (picked.address.isNotEmpty) loc.autoAddress = picked.address;
      if (picked.district != null) loc.autoDistrict = picked.district;
    });
    _resolve(loc, url);
  }

  /// A link's address and district go into the block [loc] belongs to (head
  /// office or a branch) where its fields are empty or still what the last
  /// link filled.
  void _fillBlock(_Loc loc, String address, String? district) {
    final head = identical(loc, _head);
    final branch = head ? null : _branches.where((b) => identical(b.loc, loc)).firstOrNull;
    if (!head && branch == null) return;
    final street = branch?.address ?? _address;
    if (address.isNotEmpty && (street.text.trim().isEmpty || street.text == loc.autoAddress)) {
      street.text = loc.autoAddress = address;
    }
    final current = branch?.district ?? _district;
    if (district == null || current != loc.autoDistrict) return;
    loc.autoDistrict = district;
    if (district == current) return;
    if (branch != null) {
      branch
        ..district = district
        ..taluk = '';
    } else {
      _district = district;
      _taluk = '';
    }
  }

  void _applyHeadPick(PickedLocation p) {
    if (p.address.isNotEmpty) _address.text = p.address;
    final d = p.district;
    if (d != null && d != _district) {
      _district = d;
      _taluk = '';
    }
  }

  void _applyBranchPick(_BranchDraft b, PickedLocation p) {
    if (p.address.isNotEmpty) b.address.text = p.address;
    final d = p.district;
    if (d != null && d != b.district) {
      b
        ..district = d
        ..taluk = '';
    }
  }

  // ─── Masters ─────────────────────────────────────────────────────────────

  Future<List<String>> _talukOptions(String district) async {
    final cached = _taluks[district];
    if (cached != null) return cached;
    final list = await _safe(_repo.taluks(district: district), const <String>[]);
    final sorted = {...list}.toList()..sort();
    _taluks[district] = sorted;
    return sorted;
  }

  Future<void> _pickTaluk(String district, String current, ValueChanged<String> onPicked) async {
    final options = await _talukOptions(district);
    if (!mounted) return;
    final res = await pickOne<String>(
      context,
      title: 'Taluk · $district',
      options: [...options, _addNew],
      label: (s) => s == _addNew ? '+ Add new taluk' : s,
      selected: current.isEmpty ? null : current,
      clearLabel: 'No taluk',
    );
    if (res == null || !mounted) return;
    if (res.value != _addNew) {
      setState(() => onPicked(res.value ?? ''));
      return;
    }
    final name =
        (await promptName(context, title: 'Add taluk in $district', label: 'Taluk name'))?.trim() ?? '';
    if (name.isEmpty || !mounted) return;
    final ok = await runAction(context, () => _repo.createTaluk(name, district), success: 'Taluk added.');
    if (!ok || !mounted) return;
    setState(() {
      _taluks[district] = {...?_taluks[district], name}.toList()..sort();
      onPicked(name);
    });
  }

  Future<void> _pickMaster(String kind) async {
    final isCategory = kind == 'categories';
    final list = isCategory ? _categories : _types;
    final current = isCategory ? _category : _type;
    final names = {
      for (final m in list)
        if (m.active) m.name,
      if (!isCategory) ...defaultVendorTypes,
      if (current.isNotEmpty) current,
    }.where((s) => s.trim().isNotEmpty).toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final res = await pickOne<String>(
      context,
      title: isCategory ? 'Vendor category' : 'Vendor type',
      options: [...names, _addNew],
      label: (s) => s == _addNew ? (isCategory ? '+ Add new category' : '+ Add new vendor type') : s,
      selected: current.isEmpty ? null : current,
      clearLabel: 'None',
    );
    if (res == null || !mounted) return;
    if (res.value != _addNew) {
      setState(() => isCategory ? _category = res.value ?? '' : _type = res.value ?? '');
      return;
    }
    final name =
        (await promptName(context, title: isCategory ? 'New vendor category' : 'New vendor type'))?.trim() ??
        '';
    if (name.isEmpty || !mounted) return;
    final ok = await runAction(context, () => _repo.saveMaster(kind, name: name), success: '"$name" added.');
    if (!ok || !mounted) return;
    final fresh = await _safe(isCategory ? _repo.categories() : _repo.types(), list);
    if (!mounted) return;
    setState(() {
      if (isCategory) {
        _categories = fresh;
        _category = name;
      } else {
        _types = fresh;
        _type = name;
      }
    });
  }

  // ─── Supply helpers (website products) ───────────────────────────────────

  List<String> get _productCategoryNames => {
    for (final c in _productCategories)
      if (str(c, const ['name']).isNotEmpty) str(c, const ['name']),
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<String> _subcategoriesFor(String category) {
    if (category.isEmpty) return const [];
    final match = _productCategories.where(
      (c) => str(c, const ['name']).toLowerCase() == category.toLowerCase(),
    );
    if (match.isEmpty) return const [];
    final subs = match.first['subcategories'];
    if (subs is! List) return const [];
    return subs
        .map((s) => s is Map ? str(asJson(s), const ['name', 'title']) : '$s')
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }

  /// Category with subcategories → products of the chosen subcategories only
  /// (none until one is chosen); otherwise every active product of the category.
  List<String> _productsFor(String category, List<String> subs) {
    if (category.isEmpty) return const [];
    final cat = category.trim().toLowerCase();
    final subLowers = subs.map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
    if (_subcategoriesFor(category).isNotEmpty && subLowers.isEmpty) return const [];
    final seen = <String>{};
    final names = <String>[];
    for (final p in _products) {
      if (p['isActive'] == false) continue;
      if (str(p, const ['productCategory', 'category']).trim().toLowerCase() != cat) continue;
      if (subLowers.isNotEmpty &&
          !subLowers.contains(
            str(p, const ['subCategory', 'productSubCategory', 'subCategoryName']).trim().toLowerCase(),
          )) {
        continue;
      }
      final name = str(p, const ['productName', 'name']).trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase())) names.add(name);
    }
    return names..sort((a, b) => a.compareTo(b));
  }

  ({num retail, num wholesale, bool hasProducts}) _limitsFor(SupplyLine l) {
    final matched = <Json>[];
    if (l.productNames.isNotEmpty) {
      for (final name in l.productNames) {
        final n = name.trim().toLowerCase();
        for (final p in _products) {
          if (str(p, const ['productName', 'name']).trim().toLowerCase() == n) {
            matched.add(p);
            break;
          }
        }
      }
    } else if (l.category.isNotEmpty) {
      final cat = l.category.trim().toLowerCase();
      matched.addAll(
        _products.where((p) => str(p, const ['productCategory', 'category']).trim().toLowerCase() == cat),
      );
    }
    if (matched.isEmpty) return (retail: 0, wholesale: 0, hasProducts: false);
    return (
      retail: matched.map((p) => numOr(p, const ['retailStockLimit'])).reduce(math.max),
      wholesale: matched.map((p) => numOr(p, const ['wholesaleStockLimit'])).reduce(math.max),
      hasProducts: true,
    );
  }

  /// Minimum stock the vendor must hold (limit + 1), or null when no limit applies.
  num? _minStock(_SupplyDraft d) {
    final lim = _limitsFor(d.line);
    if (!(lim.hasProducts || lim.retail > 0 || lim.wholesale > 0)) return null;
    final limit = switch (d.line.supplyType) {
      'retail' => lim.retail,
      'both' => math.max(lim.retail, lim.wholesale),
      _ => lim.wholesale,
    };
    return limit + 1;
  }

  // ─── Uploads ─────────────────────────────────────────────────────────────

  Future<void> _uploadImage() async {
    final picked = await pickImages();
    if (picked.isEmpty || !mounted) return;
    setState(() => _uploadingImage = true);
    try {
      final doc = await _repo.uploadDocument(picked.first);
      if (mounted) setState(() => _image = str(doc, const ['url']));
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _uploadVehicleImages(_VehicleDraft v) async {
    final picked = await pickImages(multiple: true);
    if (picked.isEmpty || !mounted) return;
    setState(() => v.uploading = true);
    try {
      for (final f in picked) {
        final doc = await _repo.uploadDocument(f);
        final url = str(doc, const ['url']);
        if (url.isNotEmpty && mounted) setState(() => v.images.add(url));
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => v.uploading = false);
    }
  }

  Future<void> _uploadDocuments() async {
    final picked = await pickDocuments(
      multiple: true,
      extensions: const [
        'pdf',
        'jpg',
        'jpeg',
        'png',
        'webp',
        'doc',
        'docx',
        'xls',
        'xlsx',
        'csv',
        'txt',
        'zip',
      ],
    );
    if (picked.isEmpty || !mounted) return;
    final valid = <PickedUpload>[];
    for (final f in picked) {
      if (await f.file.length() > 50 * 1024 * 1024) {
        if (mounted) showSnack(context, 'File "${f.name}" exceeds the 50 MB limit.');
      } else {
        valid.add(f);
      }
    }
    if (valid.isEmpty || !mounted) return;
    setState(() => _uploadingDocs += valid.length);
    for (final f in valid) {
      try {
        final doc = await _repo.uploadDocument(f);
        if (mounted && str(doc, const ['url']).isNotEmpty) setState(() => _documents.add(doc));
      } catch (e) {
        if (mounted) showErrorSnack(context, e);
      } finally {
        if (mounted) setState(() => _uploadingDocs -= 1);
      }
    }
  }

  // ─── Validation + payload (AddVendor.jsx handleVendorSubmit) ─────────────

  Map<int, List<String>> _validate() {
    final e = <int, List<String>>{};
    void add(int step, String m) => (e[step] ??= []).add(m);

    if (_company.text.trim().isEmpty) add(0, 'Company name is required');
    if (_vendorName.text.trim().isEmpty) add(0, 'Vendor name is required');
    if (_mobile1.text.trim().isEmpty) {
      add(0, 'Mobile number 1 is required');
    } else if (_digits(_mobile1.text).length < 10) {
      add(0, 'Please enter a valid 10-digit mobile number');
    }
    if (_mobile2.text.trim().isNotEmpty && _digits(_mobile2.text).length < 10) {
      add(0, 'Alternate phone must be at least 10 digits');
    }
    if (_hasGst) {
      final gst = _gstin.text.trim().toUpperCase();
      if (gst.isEmpty) {
        add(0, 'GST number is required when GST is Yes');
      } else if (!isValidGstin(gst)) {
        add(0, 'Enter a valid 15-character GST number (e.g. 33ABCDE1234F1Z5)');
      }
    }

    final pin = _head.pincode.trim();
    if (_head.status == 'loading') {
      add(2, 'Please wait — getting the pincode from the Location URL');
    } else if (pin.isEmpty) {
      add(2, "Pincode comes from the Location URL — paste the vendor's Google Maps link");
    } else if (!_pinRe.hasMatch(pin)) {
      add(2, 'Pincode from the Location URL is not a valid 6-digit pincode');
    }
    final url = _head.url.text.trim();
    if (url.isEmpty) {
      add(2, 'Location URL (Google Maps link) is required');
    } else if (!_looksLikeMapLink(url)) {
      add(2, 'Paste a Google Maps link (or coordinates like 11.0168, 76.9558)');
    }
    for (var i = 0; i < _branches.length; i++) {
      final b = _branches[i];
      if (!b.filled) continue;
      if (b.loc.url.text.trim().isEmpty) {
        add(2, 'Branch #${i + 1}: paste the Google Maps link of this branch — its pincode comes from it');
      } else if (b.loc.status == 'loading') {
        add(2, 'Branch #${i + 1}: please wait — getting the pincode from the branch Location URL');
      } else if (!_pinRe.hasMatch(b.loc.pincode.trim())) {
        add(2, 'Branch #${i + 1}: no valid pincode from this branch Location URL — check the link');
      }
    }

    for (var i = 0; i < _supply.length; i++) {
      final d = _supply[i];
      final l = d.line;
      if (l.category.trim().isEmpty) continue;
      final lim = _limitsFor(l);
      if (!(lim.hasProducts || lim.retail > 0 || lim.wholesale > 0)) continue;
      final label = l.productNames.isNotEmpty ? l.productNames.first : l.category;
      final qty = _parseNum(d.qty.text);
      if (qty == null) {
        add(3, 'Please enter a valid vendor stock quantity for $label.');
      } else if (l.supplyType == 'retail' && qty <= lim.retail) {
        add(
          3,
          'Stock quantity for $label ($qty) must be greater than the Retail Stock Limit of ${lim.retail} '
          '(minimum ${lim.retail + 1}).',
        );
      } else if (l.supplyType == 'wholesale' && qty <= lim.wholesale) {
        add(
          3,
          'Stock quantity for $label ($qty) must be greater than the Wholesale Stock Limit of ${lim.wholesale} '
          '(minimum ${lim.wholesale + 1}).',
        );
      } else if (l.supplyType == 'both' && (qty <= lim.retail || qty <= lim.wholesale)) {
        add(
          3,
          'Stock quantity for $label ($qty) must be greater than both Retail (${lim.retail}) and Wholesale '
          '(${lim.wholesale}) Stock Limits (minimum ${math.max(lim.retail, lim.wholesale) + 1}).',
        );
      }
    }
    if (_uploadingDocs > 0 || _uploadingImage || _vehicles.any((v) => v.uploading)) {
      add(_uploadingDocs > 0 ? 5 : (_uploadingImage ? 0 : 4), 'Please wait for the uploads to finish.');
    }
    return e;
  }

  Json _payload() {
    final validSupply = <SupplyLine>[];
    for (final d in _supply) {
      if (d.line.category.trim().isEmpty) continue;
      d.line.stockQuantity = _parseNum(d.qty.text);
      validSupply.add(d.line);
    }
    final mappings = <Json>[];
    for (final s in validSupply) {
      final type = s.supplyType == 'both' ? 'both' : (s.supplyType == 'retail' ? 'retail' : 'wholesale');
      Json m(String sub, String product) => {
        'category': s.category.trim(),
        'subCategory': sub.trim(),
        'productName': product.trim(),
        'supplyType': type,
        'productType': type,
      };
      if (s.subcategories.isNotEmpty) {
        for (final sub in s.subcategories) {
          if (s.productNames.isEmpty) {
            mappings.add(m(sub, ''));
          } else {
            for (final p in s.productNames) {
              mappings.add(m(sub, p));
            }
          }
        }
      } else if (s.productNames.isNotEmpty) {
        for (final p in s.productNames) {
          mappings.add(m('', p));
        }
      } else {
        mappings.add(m('', ''));
      }
    }
    final cats = {for (final s in validSupply) s.category.trim()}.toList();
    final subs = {for (final s in validSupply) ...s.subcategories}.toList();
    final prods = {for (final s in validSupply) ...s.productNames}.toList();

    final branches = _branches.where((b) => b.hasData).map((b) => b.toJson()).toList();
    final vehicles = _vehicles.where((v) => v.hasData).map((v) => v.toJson()).toList();
    final primary = vehicles.isNotEmpty ? vehicles.first : const <String, dynamic>{};
    final url = _head.url.text.trim();
    final dob = _dob == null
        ? _dobRaw
        : '${_dob!.year.toString().padLeft(4, '0')}-${_dob!.month.toString().padLeft(2, '0')}-'
              '${_dob!.day.toString().padLeft(2, '0')}';
    final gstin = _hasGst ? _gstin.text.trim().toUpperCase() : '';
    final category = _category.trim();

    return {
      if (_isEdit) 'id': widget.vendorId,
      'vendorName': _vendorName.text.trim(),
      'contactPerson': _vendorName.text.trim(),
      'companyName': _company.text.trim(),
      'dob': dob,
      'vendorImage': _image,
      'image': _image,
      'logo': _image,
      'vendorCategory': category,
      'vendorType': _type,
      'hasGst': _hasGst,
      'gstin': gstin,
      'email': _email.text.trim(),
      'mobileNumber1': _mobile1.text.trim(),
      'mobileNumber2': _mobile2.text.trim(),
      'phone': _digits(_mobile1.text),
      'alternatePhone': _digits(_mobile2.text),
      'creditDays': _parseNum(_creditDays.text) ?? 0,
      'creditLimit': _parseNum(_creditLimit.text) ?? 0,
      'commission': _parseNum(_commission.text) ?? 0,
      'status': _status,
      'reference': _reference.text.trim(),
      'address': _address.text.trim(),
      'postalCode': _head.pincode,
      'pincode': _head.pincode,
      'district': _district,
      'taluk': _taluk,
      'state': _fixedState,
      'country': _fixedCountry,
      'locationUrl': url,
      'addressUrl': url,
      'radius': (_parseNum(_radius.text) ?? 0) > 0 ? _parseNum(_radius.text) : 25,
      'latitude': _head.lat,
      'longitude': _head.lng,
      'addresses': branches,
      'branchAddresses': branches,
      'vehicles': vehicles,
      'vehicleNumber': primary['vehicleNumber'] ?? '',
      'vehicleType': primary['vehicleType'] ?? '',
      'vehicleBrand': primary['vehicleBrand'] ?? '',
      'vehicleModel': primary['vehicleModel'] ?? '',
      'vehicleCapacity': primary['vehicleCapacity'] ?? '',
      'vehicleLength': primary['vehicleLength'] ?? '',
      'vehicleDepth': primary['vehicleDepth'] ?? '',
      'vehicleWidth': primary['vehicleWidth'] ?? '',
      'vehicleImages': primary['vehicleImages'] ?? const <String>[],
      'documents': _documents,
      'supplyDetails': [for (final s in validSupply) s.toJson()],
      'productMappings': mappings,
      'productCategory': cats.join(', '),
      'productSubCategories': subs,
      'productSubCategory': subs.join(', '),
      'productNames': prods,
      'productName': prods.join(', '),
      'primaryCategory': cats.isNotEmpty ? cats.first : (category.isNotEmpty ? category : 'General'),
    };
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _submitted = true);
    _formKey.currentState?.validate();
    final errs = _validate();
    if (errs.isNotEmpty) {
      setState(() {
        _errors = errs;
        _step = errs.keys.reduce(math.min);
      });
      showErrorSnack(context, ApiException('Please fix the highlighted errors before saving.'));
      return;
    }
    setState(() {
      _errors = const {};
      _saving = true;
    });
    try {
      await _repo.saveVendor(_payload(), id: widget.vendorId);
      if (!mounted) return;
      showSnack(context, _isEdit ? 'Vendor updated successfully!' : 'Vendor created successfully!');
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorSnack(context, e);
    }
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final access = VendorAccess.of(staffPermissions(context), context.watch<AuthController>().user);
    // The web form checks only edits: update on Vendors List, or the vendor's
    // own `canManage` flag; a failed load shows the server's message.
    final loadError = _loadError;
    final offline = loadError is ApiException && loadError.isNetwork;
    final denied =
        _isEdit &&
        !_loading &&
        !offline &&
        (loadError != null || !(access.canEditVendors || _loaded?.raw['canManage'] == true));
    final allowed = !denied;
    final title = _isEdit ? 'Edit Vendor Details' : 'Create New Vendor';
    return RequireAccess(
      module: ModuleKeys.vendors,
      submodule: 'vendors-list',
      title: title,
      child: Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: denied
            ? MessageView(
                icon: Icons.lock_outline_rounded,
                title: 'Access Denied',
                message: loadError is ApiException && loadError.message.isNotEmpty
                    ? loadError.message
                    : 'You do not have permission to edit this vendor.',
                actionLabel: 'Back to Vendors',
                onAction: () => context.pop(),
              )
            : _loading
            ? const LoadingView()
            : _loadError != null
            ? MessageView.error(_loadError!, onRetry: _load)
            : Form(
                key: _formKey,
                autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
                child: Column(
                  children: [
                    _stepStrip(),
                    Expanded(
                      child: IndexedStack(
                        index: _step,
                        children: [
                          _page(0, _basicStep()),
                          _page(1, _commercialStep()),
                          _page(2, _addressStep()),
                          _page(3, _supplyStep()),
                          _page(4, _vehicleStep()),
                          _page(5, _documentStep()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        bottomNavigationBar: !allowed || _loading || _loadError != null
            ? null
            : SubmitBar(
                label: _isEdit ? 'Save Changes' : 'Create Vendor',
                loading: _saving,
                onPressed: _save,
                secondary: _step < _steps.length - 1
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: () => setState(() => _step += 1),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: const Text('Next'),
                      )
                    : OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: () => setState(() => _step -= 1),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back'),
                      ),
              ),
      ),
    );
  }

  Widget _stepStrip() {
    final c = context.panel;
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: c.bgCard,
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        itemCount: _steps.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final (label, icon) = _steps[i];
          final on = i == _step;
          final hasError = _errors.containsKey(i);
          final color = hasError ? c.danger : (on ? c.action : c.textMuted);
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() => _step = i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: on ? color.withValues(alpha: 0.12) : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: on || hasError ? color : c.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(hasError ? Icons.error_outline_rounded : icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Text(
                    '${i + 1}. $label',
                    style: AppFonts.panel(
                      size: 12.5,
                      weight: on ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _page(int step, List<Widget> children) {
    final errs = _errors[step];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (errs != null && errs.isNotEmpty) ...[
            FormErrorBox(errs.map((m) => '• $m').join('\n')),
            const SizedBox(height: 12),
          ],
          ...children,
        ],
      ),
    );
  }

  // Step 1 — basic details
  List<Widget> _basicStep() {
    final c = context.panel;
    return [
      FormSection(
        title: 'Vendor Basic Information',
        icon: Icons.badge_outlined,
        children: [
          Row(
            children: [
              Container(
                width: 68,
                height: 68,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(16)),
                child: _uploadingImage
                    ? const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : _image.isNotEmpty
                    ? AppNetworkImage(_image)
                    : Icon(Icons.storefront_outlined, color: c.textMuted, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Vendor ID', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                    Text(
                      _code.isNotEmpty ? _code : (_isEdit ? '—' : 'Assigned on save'),
                      style: AppFonts.mono(size: 15, weight: FontWeight.w700, color: c.action),
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: _uploadingImage ? null : _uploadImage,
                          icon: const Icon(Icons.photo_camera_outlined, size: 18),
                          label: Text(_image.isEmpty ? 'Add photo' : 'Change'),
                        ),
                        if (_image.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() => _image = ''),
                            style: TextButton.styleFrom(foregroundColor: c.danger),
                            child: const Text('Remove'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          PanelTextField(
            controller: _vendorName,
            label: 'Vendor Name',
            required: true,
            icon: Icons.person_outline_rounded,
            hint: 'Enter vendor name',
          ),
          PanelTextField(
            controller: _company,
            label: 'Company Name',
            required: true,
            icon: Icons.business_outlined,
            hint: 'Enter company name',
          ),
          PanelDateField(
            label: 'Date of Birth',
            value: _dob,
            firstDate: DateTime(1930),
            lastDate: DateTime.now(),
            onChanged: (d) => setState(() {
              _dob = d;
              if (d == null) _dobRaw = '';
            }),
          ),
          PickerField(
            label: 'Vendor Category',
            value: _category,
            icon: Icons.category_outlined,
            hint: 'Select or add category',
            onTap: () => _pickMaster('categories'),
          ),
          PickerField(
            label: 'Vendor Type',
            value: _type,
            icon: Icons.merge_type_rounded,
            hint: 'Select or add vendor type',
            onTap: () => _pickMaster('types'),
          ),
          // The web keeps contact and GST inside "Vendor Basic Information".
          PanelTextField(
            controller: _mobile1,
            label: 'Mobile Number 1',
            hint: 'Enter 10-digit number',
            required: true,
            icon: RpcIcons.call,
            keyboardType: TextInputType.phone,
            validator: (v) => _digits(v).length < 10 ? 'Please enter a valid 10-digit mobile number' : null,
          ),
          PanelTextField(
            controller: _mobile2,
            label: 'Mobile Number 2',
            hint: 'Enter secondary number',
            icon: Icons.phone_android_outlined,
            keyboardType: TextInputType.phone,
            validator: (v) => _digits(v).length < 10 ? 'Alternate phone must be at least 10 digits' : null,
          ),
          PanelTextField(
            controller: _email,
            label: 'Email ID',
            icon: RpcIcons.mail,
            hint: 'e.g. vendor@example.com',
            keyboardType: TextInputType.emailAddress,
          ),
          Text(
            'Used for vendor communication and portal login username.',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
          Text(
            'GST Registered?',
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
          ),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Yes'), icon: Icon(Icons.verified_outlined, size: 16)),
              ButtonSegment(value: false, label: Text('No'), icon: Icon(Icons.block_rounded, size: 16)),
            ],
            selected: {_hasGst},
            onSelectionChanged: (s) => setState(() => _hasGst = s.first),
          ),
          if (_hasGst)
            PanelTextField(
              controller: _gstin,
              label: 'GST Number',
              required: true,
              icon: Icons.numbers_rounded,
              hint: 'e.g. 33ABCDE1234F1Z5',
              maxLength: 15,
              validator: (v) => isValidGstin(v) ? null : 'Enter a valid 15-character GST number',
            ),
        ],
      ),
    ];
  }

  // Step 2 — commercial terms
  List<Widget> _commercialStep() => [
    FormSection(
      title: 'Commercial Terms, Status & Reference',
      icon: Icons.payments_outlined,
      children: [
        PanelTextField(
          controller: _creditDays,
          label: 'Credit Days (No. of days)',
          hint: 'Enter credit days',
          icon: Icons.event_repeat_rounded,
          keyboardType: TextInputType.number,
          validator: Validators.positive,
        ),
        PanelTextField(
          controller: _creditLimit,
          label: 'Credit Limit (₹)',
          hint: 'Enter credit limit',
          icon: Icons.account_balance_wallet_outlined,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: Validators.positive,
        ),
        PanelTextField(
          controller: _commission,
          label: 'Commission (%)',
          hint: 'Enter commission percent',
          icon: Icons.percent_rounded,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: Validators.positive,
        ),
        PanelDropdown<String>(
          key: ValueKey('status-$_status'),
          label: 'Status',
          value: _status,
          items: {'active', 'inactive', 'pending', _status}.toList(),
          itemLabel: VendorStatuses.label,
          icon: Icons.toggle_on_outlined,
          onChanged: (v) => setState(() => _status = v ?? _status),
        ),
        Text(
          VendorStatuses.isActive(_status)
              ? 'Available for Customer RFQ, Order negotiation and Dispatch vendor selection.'
              : 'Not available in Customer RFQ, Order negotiation or Dispatch vendor selection '
                    '(approve the vendor — set Active — to use it).',
          style: AppFonts.panel(size: 11.5, color: context.panel.textMuted),
        ),
        PanelTextField(
          controller: _reference,
          label: 'Reference / Introducer',
          icon: Icons.handshake_outlined,
          hint: 'Enter reference or introducer',
        ),
      ],
    ),
  ];

  // Step 3 — head office + branches
  List<Widget> _addressStep() => [
    FormSection(
      title: 'Primary / Head Office Address',
      icon: Icons.location_city_outlined,
      children: [
        PanelTextField(
          controller: _address,
          label: 'Address',
          hint: 'Enter full street address, yard number, landmark',
          maxLines: 3,
          icon: Icons.home_work_outlined,
        ),
        _locationFields(_head, required: true, onPick: () => _pickOnMap(_head, _applyHeadPick)),
        PanelDropdown<String>(
          key: ValueKey('district-$_district'),
          label: 'District',
          value: _district,
          items: {...tamilNaduDistricts, _district}.toList(),
          icon: Icons.map_outlined,
          onChanged: (v) => setState(() {
            if (v != null && v != _district) {
              _district = v;
              _taluk = '';
            }
          }),
        ),
        PickerField(
          label: 'Taluk',
          value: _taluk,
          icon: Icons.place_outlined,
          hint: 'Select taluk',
          onTap: () => _pickTaluk(_district, _taluk, (t) => _taluk = t),
        ),
        PanelTextField(
          controller: _radius,
          label: 'Service Radius (in KM)',
          hint: 'e.g. 25',
          icon: Icons.radar_rounded,
          keyboardType: TextInputType.number,
          validator: Validators.positive,
          onChanged: (_) => setState(() {}),
        ),
        _radiusChips(),
        Text(
          'State: $_fixedState · Country: $_fixedCountry',
          style: AppFonts.panel(size: 11.5, color: context.panel.textMuted),
        ),
      ],
    ),
    _reachableCustomersSection(),
    FormSection(
      title: 'Branch Addresses (${_branches.length})',
      icon: Icons.store_mall_directory_outlined,
      trailing: TextButton.icon(
        onPressed: () => setState(() {
          _branches.add(
            _BranchDraft(
              title: 'Branch ${_branches.length + 1}',
              district: _district,
              loc: _Loc(autoDistrict: _district),
            ),
          );
        }),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add Branch Address'),
      ),
      children: [
        if (_branches.isEmpty)
          const InlineEmpty(
            'No branch addresses added yet. Add branch offices, warehouses, godowns, or alternate site locations.',
          ),
        for (var i = 0; i < _branches.length; i++) _branchCard(i),
      ],
    ),
  ];

  /// The web's quick radius tags (10 / 25 / 50 / 100 / 200 km).
  Widget _radiusChips() {
    final c = context.panel;
    final current = _parseNum(_radius.text);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final km in const [10, 25, 50, 100, 200])
          ChoiceChip(
            label: Text('$km km'),
            selected: current == km,
            selectedColor: c.action.withValues(alpha: 0.15),
            onSelected: (_) => setState(() => _radius.text = '$km'),
          ),
      ],
    );
  }

  /// "Reachable Customers in Service Radius": active customers with the same
  /// pincode or within the radius of the head office, nearest first (50 shown).
  Widget _reachableCustomersSection() {
    final c = context.panel;
    final radius = (_parseNum(_radius.text) ?? 0) > 0 ? _parseNum(_radius.text)! : 25;
    // The web prints the raw field value (`radius || 25`).
    final km = _radius.text.trim().isEmpty ? '25' : _radius.text.trim();
    final customers = _customers;
    final rows = customers == null
        ? const <ReachableCustomer>[]
        : reachableCustomers(
            customers,
            pincode: _head.pincode,
            district: _district,
            locationUrl: _head.url.text.trim(),
            latitude: _head.lat,
            longitude: _head.lng,
            radiusKm: radius,
          );
    final pin = _head.pincode.trim();
    return FormSection(
      title: 'Reachable Customers in Service Radius',
      icon: Icons.storefront_outlined,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Pill(
              '${rows.length} ${rows.length == 1 ? 'Customer' : 'Customers'} matched within $km km',
              color: c.action,
              dense: true,
            ),
            Text(
              'Filtered by PIN ${pin.isEmpty ? 'N/A' : pin} & $km km delivery reach',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ],
        ),
        if (customers == null)
          Row(
            children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text('Calculating nearby customers...', style: AppFonts.panel(size: 12, color: c.textMuted)),
            ],
          )
        else if (rows.isEmpty)
          InlineEmpty(
            'No registered customers found within $km km of PIN "${pin.isEmpty ? _district : pin}". '
            'Try increasing the service radius or verify the vendor postal code.',
            icon: Icons.person_search_outlined,
          )
        else
          for (final r in rows.take(50))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.bgMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.name,
                          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        if (r.company.isNotEmpty)
                          Text(r.company, style: AppFonts.panel(size: 11, color: c.textMuted)),
                        Text(
                          '${r.contact} · ${r.area} · PIN ${r.pincode}',
                          style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (r.exactPin)
                    Pill('Same Pincode', color: c.success, dense: true)
                  else if (r.distanceKm == null)
                    Pill('Within $km km', color: c.textMuted, dense: true)
                  else
                    Pill('~${r.distanceKm} km away', color: c.info, dense: true),
                ],
              ),
            ),
      ],
    );
  }

  Widget _branchCard(int i) {
    final c = context.panel;
    final b = _branches[i];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Branch #${i + 1}',
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Remove branch',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
                onPressed: () => setState(() => _branches.removeAt(i).dispose()),
              ),
            ],
          ),
          PanelTextField(
            controller: b.title,
            label: 'Branch Title / Office Name',
            hint: 'Enter branch name',
            icon: Icons.label_outline_rounded,
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: b.address,
            label: 'Branch Street Address',
            hint: 'Enter branch street address, yard number, landmark',
            maxLines: 2,
            icon: Icons.home_work_outlined,
          ),
          const SizedBox(height: 10),
          _locationFields(b.loc, onPick: () => _pickOnMap(b.loc, (p) => _applyBranchPick(b, p))),
          const SizedBox(height: 10),
          PanelDropdown<String>(
            key: ValueKey('branch-$i-${b.district}'),
            label: 'District',
            value: b.district,
            items: {...tamilNaduDistricts, b.district}.toList(),
            icon: Icons.map_outlined,
            onChanged: (v) => setState(() {
              if (v != null && v != b.district) {
                b
                  ..district = v
                  ..taluk = '';
              }
            }),
          ),
          const SizedBox(height: 10),
          PickerField(
            label: 'Taluk',
            value: b.taluk,
            icon: Icons.place_outlined,
            hint: 'Select taluk',
            onTap: () => _pickTaluk(b.district, b.taluk, (t) => b.taluk = t),
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: b.contactPerson,
            label: 'Contact Person',
            hint: 'Enter contact person',
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: b.contactPhone,
            label: 'Contact Phone',
            hint: 'Enter 10-digit number',
            icon: RpcIcons.call,
            keyboardType: TextInputType.phone,
            validator: Validators.mobile,
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: b.radius,
            label: 'Service Radius (in KM)',
            hint: 'e.g. 25',
            icon: Icons.radar_rounded,
            keyboardType: TextInputType.number,
            validator: Validators.positive,
          ),
        ],
      ),
    );
  }

  Widget _locationFields(_Loc loc, {bool required = false, VoidCallback? onPick}) {
    final c = context.panel;
    final color = switch (loc.status) {
      'found' => c.success,
      'error' => c.danger,
      _ => c.textMuted,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelTextField(
          controller: loc.url,
          label: 'Location URL (Google Maps Link)',
          required: required,
          icon: Icons.pin_drop_outlined,
          hint: 'https://maps.app.goo.gl/… or 11.0168, 76.9558',
          keyboardType: TextInputType.url,
          onChanged: (_) => _locChanged(loc),
          validator: (v) => _looksLikeMapLink(v) ? null : 'Paste a Google Maps link (or coordinates)',
          suffix: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Paste link',
                icon: const Icon(Icons.content_paste_rounded, size: 20),
                onPressed: () => _paste(loc),
              ),
              if (onPick != null) MapPickButton(onPressed: _saving ? null : onPick),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              if (loc.status == 'loading')
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(
                  loc.status == 'error'
                      ? Icons.error_outline_rounded
                      : (loc.pincode.isNotEmpty
                            ? Icons.check_circle_outline_rounded
                            : Icons.info_outline_rounded),
                  size: 18,
                  color: color,
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.pincode.isNotEmpty ? 'Pincode ${loc.pincode}' : 'Pincode —',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      loc.status == 'loading'
                          ? 'Getting the pincode from the link…'
                          : loc.message.isNotEmpty
                          ? loc.message
                          : (loc.pincode.isNotEmpty
                                ? 'Saved pincode for this link'
                                : 'The pincode is read from the location link'),
                      style: AppFonts.panel(
                        size: 11.5,
                        color: loc.status == 'error' ? c.danger : c.textMuted,
                      ),
                    ),
                    if (loc.lat != null && loc.lng != null)
                      Text(
                        '${loc.lat!.toStringAsFixed(5)}, ${loc.lng!.toStringAsFixed(5)}',
                        style: AppFonts.mono(size: 11, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              if (loc.status == 'error' && loc.url.text.trim().isNotEmpty)
                TextButton(onPressed: () => _resolve(loc, loc.url.text.trim()), child: const Text('Retry')),
            ],
          ),
        ),
      ],
    );
  }

  // Step 4 — supply details (website product catalogue)
  List<Widget> _supplyStep() => [
    NoticeBanner(
      icon: Icons.info_outline_rounded,
      color: context.panel.info,
      title: 'Supply Details (Product Categories & Subcategories)',
      message:
          'When a customer is created with these Categories and Subcategories, this vendor will automatically '
          "match and appear in the customer's Vendors tab.",
    ),
    const SizedBox(height: 12),
    for (var i = 0; i < _supply.length; i++) _supplyCard(i),
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      onPressed: () => setState(() => _supply.add(_SupplyDraft(SupplyLine()))),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add Product Category'),
    ),
    if (_supply.any((d) => d.line.category.isNotEmpty)) ...[
      const SizedBox(height: 12),
      _matchingSummary(),
    ],
  ];

  /// "Currently Matching Categories & Subcategories:" under the supply rows.
  Widget _matchingSummary() {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Currently Matching Categories & Subcategories:',
            style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.action),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in _supply)
                if (d.line.category.isNotEmpty)
                  Pill(
                    '${d.line.supplyType.isEmpty ? 'wholesale' : d.line.supplyType} · ${d.line.category}: '
                    '${d.line.subcategories.isEmpty ? 'All Subcategories' : d.line.subcategories.join(', ')}',
                    color: c.action,
                    dense: true,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _supplyCard(int i) {
    final c = context.panel;
    final d = _supply[i];
    final l = d.line;
    final subOptions = _subcategoriesFor(l.category);
    final productOptions = _productsFor(l.category, l.subcategories);
    final minStock = _minStock(d);
    return FormSection(
      title: 'Supply line ${i + 1}',
      icon: Icons.inventory_2_outlined,
      trailing: _supply.length > 1 || l.category.isNotEmpty
          ? IconButton(
              tooltip: 'Remove this Category',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
              onPressed: () => setState(() {
                _supply.removeAt(i).qty.dispose();
                if (_supply.isEmpty) _supply.add(_SupplyDraft(SupplyLine()));
              }),
            )
          : null,
      children: [
        PickerField(
          label: 'Product Category',
          value: l.category,
          icon: Icons.category_outlined,
          hint: 'Select product category',
          onTap: () async {
            final names = _productCategoryNames;
            final res = await pickOne<String>(
              context,
              title: 'Product category',
              options: [...names, _addNew],
              label: (s) => s == _addNew ? '+ Type a category' : s,
              selected: l.category.isEmpty ? null : l.category,
              clearLabel: 'None',
            );
            if (res == null || !mounted) return;
            var value = res.value ?? '';
            if (value == _addNew) {
              value = (await promptName(context, title: 'Product category', label: 'Category'))?.trim() ?? '';
              if (value.isEmpty || !mounted) return;
            }
            setState(() {
              if (value != l.category) {
                l
                  ..category = value
                  ..subcategories = []
                  ..productNames = [];
              }
            });
          },
        ),
        PickerField(
          label: 'Product Subcategory (Multiple Select)',
          value: l.subcategories.join(', '),
          icon: Icons.account_tree_outlined,
          enabled: subOptions.isNotEmpty || l.subcategories.isNotEmpty,
          hint: l.category.isEmpty
              ? 'Select product category first'
              : (subOptions.isEmpty ? 'No subcategories for this category' : 'Select subcategories'),
          onTap: () async {
            final picked = await pickMany(
              context,
              title: 'Subcategories · ${l.category}',
              options: {...subOptions, ...l.subcategories}.toList(),
              selected: l.subcategories,
            );
            if (picked == null || !mounted) return;
            setState(() {
              l.subcategories = picked;
              final allowed = _productsFor(l.category, picked).map((s) => s.toLowerCase()).toSet();
              l.productNames = l.productNames.where((p) => allowed.contains(p.toLowerCase())).toList();
            });
          },
        ),
        PickerField(
          label: 'Product Name (Multiple Select)',
          value: l.productNames.join(', '),
          icon: Icons.shopping_bag_outlined,
          enabled: productOptions.isNotEmpty || l.productNames.isNotEmpty,
          hint: l.category.isEmpty
              ? 'Select product category first'
              : (subOptions.isNotEmpty && l.subcategories.isEmpty
                    ? 'Choose subcategories first'
                    : (productOptions.isEmpty ? 'No products in this category' : 'Select products')),
          onTap: () async {
            final picked = await pickMany(
              context,
              title: 'Products · ${l.category}',
              options: {...productOptions, ...l.productNames}.toList(),
              selected: l.productNames,
            );
            if (picked != null && mounted) setState(() => l.productNames = picked);
          },
        ),
        Text(
          'Vendor / Supply Type',
          style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
        ),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'wholesale', label: Text('Wholesale')),
            ButtonSegment(value: 'retail', label: Text('Retail')),
            ButtonSegment(value: 'both', label: Text('Both (Retail & Wholesale)')),
          ],
          selected: {l.supplyType == 'retail' || l.supplyType == 'both' ? l.supplyType : 'wholesale'},
          onSelectionChanged: (s) => setState(() => l.supplyType = s.first),
        ),
        PanelTextField(
          controller: d.qty,
          label: 'Vendor Stock Quantity',
          icon: Icons.stacked_bar_chart_rounded,
          required: minStock != null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          hint: minStock == null ? 'Enter stock qty' : '(Min: > ${Fmt.number(minStock - 1)})',
          onChanged: (_) => setState(() {}),
          validator: (v) {
            final q = _parseNum(v);
            if (q == null) return 'Enter a number';
            if (minStock != null && q < minStock) return 'Must be more than ${Fmt.number(minStock - 1)}';
            return null;
          },
        ),
        if (minStock != null)
          Text(
            'Stock limit for ${Fmt.label(l.supplyType)}: ${Fmt.number(minStock - 1)}. '
            'Enter at least ${Fmt.number(minStock)}.',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
      ],
    );
  }

  // Step 5 — vehicles
  List<Widget> _vehicleStep() => [
    for (var i = 0; i < _vehicles.length; i++) _vehicleCard(i),
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      onPressed: () => setState(() => _vehicles.add(_VehicleDraft())),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add Another Vehicle'),
    ),
  ];

  Widget _vehicleCard(int i) {
    final c = context.panel;
    final v = _vehicles[i];
    return FormSection(
      title: 'Vehicle ${i + 1}',
      icon: Icons.local_shipping_outlined,
      trailing: IconButton(
        tooltip: 'Remove vehicle',
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
        onPressed: () => setState(() => _vehicles.removeAt(i).dispose()),
      ),
      children: [
        PanelTextField(
          controller: v.number,
          label: 'Vehicle Number',
          hint: 'Enter vehicle number',
          icon: Icons.pin_outlined,
        ),
        PickerField(
          label: 'Vehicle Type',
          value: v.type,
          icon: Icons.local_shipping_outlined,
          hint: 'Select or add vehicle type',
          onTap: () async {
            final res = await pickOne<String>(
              context,
              title: 'Vehicle type',
              options: [
                ...{...defaultVehicleTypes, if (v.type.isNotEmpty) v.type},
                _addNew,
              ],
              label: (s) => s == _addNew ? '+ Other type' : s,
              selected: v.type.isEmpty ? null : v.type,
              clearLabel: 'None',
            );
            if (res == null || !mounted) return;
            var value = res.value ?? '';
            if (value == _addNew) {
              value = (await promptName(context, title: 'Vehicle type', label: 'Type'))?.trim() ?? '';
              if (value.isEmpty || !mounted) return;
            }
            setState(() => v.type = value);
          },
        ),
        Row(
          children: [
            Expanded(
              child: PanelTextField(controller: v.brand, label: 'Vehicle Brand', hint: 'Enter vehicle brand'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PanelTextField(controller: v.model, label: 'Vehicle Model', hint: 'Enter vehicle model'),
            ),
          ],
        ),
        PanelTextField(controller: v.capacity, label: 'Vehicle Capacity', hint: 'Enter vehicle capacity'),
        Row(
          children: [
            Expanded(
              child: PanelTextField(
                controller: v.length,
                label: 'Length',
                hint: 'L (ft)',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PanelTextField(
                controller: v.depth,
                label: 'Depth',
                hint: 'D (ft)',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PanelTextField(
                controller: v.width,
                label: 'Width',
                hint: 'W (ft)',
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var k = 0; k < v.images.length; k++)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AppNetworkImage(v.images[k], width: 76, height: 64),
                  ),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: InkWell(
                      onTap: () => setState(() => v.images.removeAt(k)),
                      child: Container(
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        padding: const EdgeInsets.all(2),
                        child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: v.uploading ? null : () => _uploadVehicleImages(v),
              child: Container(
                width: 76,
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.border),
                  color: c.bgMuted,
                ),
                child: Center(
                  child: v.uploading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.add_a_photo_outlined, color: c.textMuted),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Step 6 — documents
  List<Widget> _documentStep() {
    final c = context.panel;
    return [
      FormSection(
        title: 'Vendor Documents (${_documents.length})',
        icon: Icons.folder_open_outlined,
        spacing: 6,
        children: [
          Text(
            'GST certificate, PAN, cancelled cheque, licences… (max 50 MB each)',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          for (var i = 0; i < _documents.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.description_outlined, color: c.action),
              title: Text(
                str(_documents[i], const ['name'], 'Document'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 13.5, color: c.textPrimary),
              ),
              subtitle: Text(
                [
                  str(_documents[i], const ['fileType']).toUpperCase(),
                  if (numOr(_documents[i], const ['size']) > 0)
                    '${(numOr(_documents[i], const ['size']) / 1024).toStringAsFixed(0)} KB',
                ].where((s) => s.isNotEmpty).join(' • '),
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
              trailing: IconButton(
                tooltip: 'Remove document',
                icon: Icon(Icons.close_rounded, color: c.danger),
                onPressed: () => setState(() => _documents.removeAt(i)),
              ),
            ),
          if (_uploadingDocs > 0)
            Row(
              children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text(
                  'Uploading $_uploadingDocs file${_uploadingDocs == 1 ? '' : 's'}…',
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ],
            ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: _uploadDocuments,
            icon: const Icon(Icons.upload_file_rounded),
            label: const Text('Upload Documents'),
          ),
        ],
      ),
    ];
  }
}
