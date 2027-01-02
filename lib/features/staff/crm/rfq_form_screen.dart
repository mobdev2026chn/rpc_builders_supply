import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_form_logic.dart';
import '../../../widgets/web_dropdown.dart';

export 'rfq_form_logic.dart' show rfqSources, rfqCustomerCategories, rfqPaymentTerms;

// Create Customer RFQ — live web page n4 (/erp/crm-sales/customer-rfq/new).
// Register the enquiry against an existing / new customer or lead, or an
// existing company; add carts of products, each cart with one vendor and a
// purchase rate (vendor calling sheet), then POST /rfqs. The logic lives in
// rfq_form_logic.dart; this file is the mobile layout.

final _phonePattern = RegExp(r'^[0-9+\s-]{7,15}$');
final _pinPattern = RegExp(r'^[0-9]{6}$');

String _numText(num? v) => v == null ? '' : (v == v.truncate() ? '${v.toInt()}' : '$v');
num? _parseNum(String t) => num.tryParse(t.replaceAll(RegExp(r'[₹,\s]'), ''));

/// The web's rate inputs have `min: 0`: no minus sign.
final _rateInput = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
void _setText(TextEditingController c, String t) {
  if (c.text != t) c.text = t;
}

class RfqFormScreen extends StatelessWidget {
  const RfqFormScreen({
    super.key,
    this.customerId,
    this.companyId,
    this.leadId,
    this.rfqId,
    this.initialRfq,
  });

  final String? customerId;
  final String? companyId;
  final String? leadId;
  final String? rfqId;
  final RfqRecord? initialRfq;

  bool get _isEdit => rfqId != null && rfqId!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return CrmGate(
      module: ModuleKeys.crm,
      submodule: 'customer-rfq',
      page: _isEdit ? 'rfq-list' : 'rfq-create',
      action: _isEdit ? 'update' : 'create',
      title: _isEdit ? 'Edit Customer RFQ' : 'Create Customer RFQ',
      child: _RfqForm(
        customerId: customerId,
        companyId: companyId,
        leadId: leadId,
        rfqId: rfqId,
        initialRfq: initialRfq,
      ),
    );
  }
}

/// Text controllers of one product line.
class _ItemCtrls {
  _ItemCtrls(RfqFormItem i)
    : category = TextEditingController(text: i.category),
      qty = TextEditingController(text: _numText(i.quantity)),
      price = TextEditingController(text: _numText(i.price)),
      specs = TextEditingController(text: i.specs);

  final TextEditingController category;
  final TextEditingController qty;
  final TextEditingController price;
  final TextEditingController specs;

  void sync(RfqFormItem i) {
    _setText(category, i.category);
    if (_parseNum(qty.text.replaceAll('-', '')) != i.quantity) _setText(qty, _numText(i.quantity));
    if (_parseNum(price.text) != i.price) _setText(price, _numText(i.price));
    _setText(specs, i.specs);
  }

  void dispose() {
    for (final c in [category, qty, price, specs]) {
      c.dispose();
    }
  }
}

class _MasterOption {
  const _MasterOption(this.value, this.label, this.id);
  final Object value;
  final String label;
  final String id;
}

class _Picked {
  const _Picked(this.value, [this.message]);
  final Object value;
  final String? message;
}

class _RfqForm extends StatefulWidget {
  const _RfqForm({this.customerId, this.companyId, this.leadId, this.rfqId, this.initialRfq});
  final String? customerId;
  final String? companyId;
  final String? leadId;
  final String? rfqId;
  final RfqRecord? initialRfq;

  @override
  State<_RfqForm> createState() => _RfqFormState();
}

class _RfqFormState extends State<_RfqForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _pincode = TextEditingController();
  final _company = TextEditingController();
  final _gst = TextEditingController();
  final _permanent = TextEditingController();
  final _delivery = TextEditingController();
  final _deliveryPin = TextEditingController();
  final _notes = TextEditingController();

  /// Register inquiry as: customer | lead | company.
  String _intake = 'customer';

  /// Record status per intake (the web keeps one per type).
  final Map<String, String> _status = {'customer': 'existing', 'lead': 'existing', 'company': 'existing'};
  Json? _record;
  Set<String> _locked = {};
  String? _location;
  String? _customerType = 'Retail Buyer';
  String _quotationType = 'single';
  String _source = 'direct lead';
  String _paymentMode = 'Pending';
  String? _assignedUser;
  String _assignedName = '';
  bool _saving = false;
  bool _prefilling = false;

  List<Json> _staff = [];
  bool _staffLoading = true;
  List<Json> _unitMasters = [];
  List<Json> _gstMasters = [];
  List<RfqFormProduct> _products = [];
  bool _productsLoading = true;
  List<Json> _vendors = [];
  bool _vendorsLoading = true;
  List<Json> _accountCompanies = [];
  bool _accountLoading = true;
  Map<String, Json> _pinVendors = {};
  String _pinFor = '';
  bool _pinLoading = false;

  List<Json> _savedAddresses = [];
  String _addressQuery = '';
  bool _addressLoading = false;
  int? _savedIdx;
  bool _frozen = false;
  bool _hasPermanent = false;
  Timer? _phoneDebounce;

  final List<RfqFormItem> _items = rfqInitialItems();
  final Map<String, _ItemCtrls> _ctrls = {};
  final Map<String, TextEditingController> _purchase = {};

  CrmRecordsRepository get _repo => CrmRecordsRepository.of(context);
  bool get _isEdit => widget.rfqId != null && widget.rfqId!.isNotEmpty;
  String get _subMode => _status[_intake]!;
  bool get _isNew => _intake != 'company' && _subMode == 'new';
  String get _partyWord => _intake;
  String get _pin => _deliveryPin.text.trim().isNotEmpty ? _deliveryPin.text.trim() : _pincode.text.trim();
  bool get _pinValid => RegExp(r'^\d{6}$').hasMatch(_pin);

  @override
  void initState() {
    super.initState();
    _phone.addListener(_onPhone);
    _pincode.addListener(_onPin);
    _deliveryPin.addListener(_onPin);
    _permanent.addListener(_onPermanent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAll();
    });
  }

  @override
  void dispose() {
    _phoneDebounce?.cancel();
    for (final c in [
      _name,
      _phone,
      _email,
      _password,
      _pincode,
      _company,
      _gst,
      _permanent,
      _delivery,
      _deliveryPin,
      _notes,
      ..._purchase.values,
    ]) {
      c.dispose();
    }
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ─── Loading ────────────────────────────────────────────────────────────────

  void _loadAll() {
    final repo = _repo;
    final superAdmin = staffPermissions(context, listen: false).isSuperAdmin;
    final meId = context.read<AuthController>().user?.id;
    _loadMasters(repo);
    repo
        .products()
        .then((list) {
          if (mounted) setState(() => _products = list.map((p) => RfqFormProduct.fromJson(p.raw)).toList());
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => _productsLoading = false);
        });
    repo
        .vendors()
        .then((list) {
          if (mounted) setState(() => _vendors = list.map((v) => v.raw).where(rfqVendorSelectable).toList());
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => _vendorsLoading = false);
        });
    repo
        .activeAccountCompanies()
        .then((list) {
          if (mounted) setState(() => _accountCompanies = list);
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => _accountLoading = false);
        });
    _prefill(repo, _loadStaff(repo, superAdmin, meId));
  }

  Future<void> _loadMasters([CrmRecordsRepository? r]) async {
    final repo = r ?? _repo;
    try {
      final units = await repo.rfqUnitMasters();
      if (mounted) setState(() => _unitMasters = units);
    } catch (_) {}
    try {
      final rates = await repo.rfqGstRateMasters();
      if (mounted) setState(() => _gstMasters = rates);
    } catch (_) {}
  }

  /// staff-options (Super Admin falls back to /users when it is empty);
  /// everyone else defaults "Assigned Staff" to themself.
  Future<void> _loadStaff(CrmRecordsRepository repo, bool superAdmin, String? meId) async {
    var options = <Json>[];
    try {
      options = (await repo.staffOptions()).map((s) => s.raw).toList();
    } catch (_) {}
    var users = <Json>[];
    if (superAdmin && options.isEmpty) {
      try {
        users = await repo.rfqStaffUsers();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _staff = rfqStaffList(options, users);
      _staffLoading = false;
      if (!superAdmin && _assignedUser == null && meId != null && meId.isNotEmpty) {
        final self = _staff.where((s) => str(s, const ['_id', 'id']) == meId).firstOrNull;
        if (self != null) {
          _assignedUser = meId;
          _assignedName = str(self, const ['fullName', 'name']);
        }
      }
    });
  }

  /// Opened from a customer / company / lead: that record is linked (web
  /// navigation state customer / company / lead).
  Future<void> _prefill(CrmRecordsRepository repo, Future<void> staff) async {
    if (_isEdit) {
      await _prefillEdit(repo, staff);
      return;
    }
    final type = widget.customerId != null
        ? 'customer'
        : widget.companyId != null
        ? 'company'
        : widget.leadId != null
        ? 'lead'
        : null;
    if (type == null) return;
    setState(() {
      _prefilling = true;
      _intake = type;
      _status[type] = 'existing';
    });
    try {
      await staff;
      final Json rec = switch (type) {
        'customer' => (await repo.customer(widget.customerId!)).raw,
        'company' => (await repo.company(widget.companyId!)).raw,
        _ => (await repo.leads()).firstWhere(
          (l) => str(l, const ['_id', 'id']) == widget.leadId || str(l, const ['leadId']) == widget.leadId,
          orElse: () => const {},
        ),
      };
      if (!mounted) return;
      if (rec.isEmpty) {
        showSnack(context, 'The selected $type could not be found.');
      } else {
        _selectRecord(rec);
      }
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _prefilling = false);
    }
  }

  // ─── Linked record ──────────────────────────────────────────────────────────

  /// Opened via "Edit RFQ": fetches GET /rfqs/:id, blocks moved RFQs and
  /// hydrates party details, addresses, assignee and product carts.
  Future<void> _prefillEdit(CrmRecordsRepository repo, Future<void> staff) async {
    setState(() => _prefilling = true);
    try {
      await staff;
      Json existing = widget.initialRfq?.raw ?? const {};
      try {
        existing = (await repo.rfq(widget.rfqId!)).raw;
      } catch (_) {
        if (existing.isEmpty) rethrow;
      }
      if (!mounted) return;
      if (rfqIsMovedToOrder(existing)) {
        showSnack(context, 'This RFQ has already been moved to Order Management and cannot be edited.');
        Navigator.of(context).pop(false);
        return;
      }
      final rawSrc = str(existing, const ['sourceType']).toLowerCase();
      final srcType = (rawSrc == 'company' || rawSrc == 'lead' || rawSrc == 'customer')
          ? rawSrc
          : (str(existing, const ['companyRef', 'companyId']).isNotEmpty
                ? 'company'
                : (str(existing, const ['leadId']).isNotEmpty ? 'lead' : 'customer'));
      String digits10(String v) {
        final d = v.replaceAll(RegExp(r'\D'), '');
        return d.length > 10 ? d.substring(d.length - 10) : d;
      }

      final cleanPhone = digits10(str(existing, const ['phone']));
      Json? matched;
      try {
        if (srcType == 'customer') {
          final custId = str(existing, const ['customerId']);
          final list = (await repo.customers()).map((c) => c.raw).toList();
          matched = list.where((c) {
            final idMatch = custId.isNotEmpty &&
                (str(c, const ['_id', 'id']) == custId || str(c, const ['customerId']) == custId);
            final phoneMatch = cleanPhone.length >= 7 && digits10(str(c, const ['mobile', 'phone'])) == cleanPhone;
            return idMatch || phoneMatch;
          }).firstOrNull;
        } else if (srcType == 'lead') {
          final leadId = str(existing, const ['leadId']);
          final list = await repo.leads();
          matched = list.where((l) {
            final idMatch = leadId.isNotEmpty &&
                (str(l, const ['_id', 'id']) == leadId || str(l, const ['leadId']) == leadId);
            final phoneMatch = cleanPhone.length >= 7 && digits10(str(l, const ['mobile', 'phone'])) == cleanPhone;
            return idMatch || phoneMatch;
          }).firstOrNull;
        } else if (srcType == 'company') {
          final compRef = idOf(existing['companyRef']);
          final compId = str(existing, const ['companyId']);
          final list = await repo.rfqCompanies();
          matched = list.where((co) {
            final refMatch = compRef.isNotEmpty && str(co, const ['_id', 'id']) == compRef;
            final idMatch = compId.isNotEmpty && str(co, const ['companyId']) == compId;
            return refMatch || idMatch;
          }).firstOrNull;
        }
      } catch (_) {}
      if (!mounted) return;
      final hydratedItems = rfqFormItemsFromExisting(existing);
      final assignee = rfqResolveAssignee(existing, _staff);
      _update(() {
        _intake = srcType;
        _status[srcType] = 'existing';
        _record = matched;
        _locked = matched == null
            ? {}
            : {
                for (final k in rfqLockableFields)
                  if ((rfqRecordFields(srcType, matched)[k] ?? '').trim().isNotEmpty) k,
              };
        _name.text = str(existing, const ['customerName', 'name']);
        _company.text = str(existing, const ['companyName', 'company']);
        _phone.text = str(existing, const ['phone']);
        _email.text = str(existing, const ['email']);
        _gst.text = str(existing, const ['gst', 'gstNumber']);
        _permanent.text = str(existing, const ['permanentAddress']);
        _delivery.text = str(existing, const ['deliveryAddress', 'doorNo']);
        _deliveryPin.text = str(existing, const ['deliveryPincode', 'pincode']);
        _pincode.text = str(existing, const ['pincode', 'deliveryPincode']);
        final loc = str(existing, const ['location']);
        _location = loc.isEmpty ? null : loc;
        final qt = str(existing, const ['quotationType'], 'single').toLowerCase();
        _quotationType = (qt == 'bulk' || qt == 'single') ? qt : 'single';
        final pm = str(existing, const ['paymentMode', 'paymentStatus'], 'Pending');
        _paymentMode = rfqPaymentTerms.containsKey(pm) ? pm : 'Pending';
        final src = str(existing, const ['source'], 'direct lead');
        _source = rfqSources.containsKey(src) ? src : 'direct lead';
        final ctype = str(existing, const ['customerType']);
        _customerType = rfqCustomerCategories.contains(ctype) ? ctype : _customerType;
        _notes.text = str(existing, const ['notes']);
        if (assignee != null) {
          _assignedUser = assignee.$1.isEmpty ? null : assignee.$1;
          _assignedName = assignee.$2;
        }
        _items
          ..clear()
          ..addAll(hydratedItems);
      });
      _refreshSavedAddresses();
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _prefilling = false);
    }
  }

  /// Ot / kt / At — fill (and lock) the fields from the record.
  void _selectRecord(Json n) {
    final c = rfqRecordFields(_intake, n);
    final assignee = _intake == 'company'
        ? rfqResolveAssignee(n, _staff, idField: 'assignedTo', nameFields: const ['assignedToName', 'assignedToEmail'])
        : rfqResolveAssignee(n, _staff);
    setState(() {
      _record = n;
      _name.text = c['customerName']!;
      _phone.text = c['phone']!;
      _email.text = c['email']!;
      _pincode.text = c['pincode']!;
      _permanent.text = c['permanentAddress']!;
      _company.text = c['company']!;
      _gst.text = c['gst']!;
      _location = c['location']!.isEmpty ? null : c['location'];
      _customerType = c['customerType']!.isEmpty ? 'Retail Buyer' : c['customerType'];
      _savedIdx = null;
      _frozen = false;
      _delivery.clear();
      _deliveryPin.clear();
      _password.clear();
      _locked = {
        for (final k in rfqLockableFields)
          if ((c[k] ?? '').trim().isNotEmpty) k,
      };
      if (assignee != null) {
        _assignedUser = assignee.$1.isEmpty ? null : assignee.$1;
        _assignedName = assignee.$2;
      }
    });
    _refreshSavedAddresses();
  }

  /// wt — unlink the record and clear the party / delivery fields.
  void _resetParty() {
    setState(() {
      _record = null;
      _locked = {};
      _savedIdx = null;
      _frozen = false;
      for (final c in [
        _name,
        _phone,
        _email,
        _pincode,
        _permanent,
        _delivery,
        _deliveryPin,
        _company,
        _gst,
        _password,
      ]) {
        c.clear();
      }
      _location = null;
      _customerType = null;
    });
    _refreshSavedAddresses();
  }

  Future<void> _pickRecord() async {
    final repo = _repo;
    final intake = _intake;
    final picked = await showSearchPicker<Json>(
      context,
      title: switch (intake) {
        'company' => 'Select registered company',
        'lead' => 'Select existing lead',
        _ => 'Select registered customer',
      },
      load: () async => switch (intake) {
        'company' => await repo.rfqCompanies(),
        'lead' => await repo.leads(),
        _ => (await repo.customers()).map((c) => c.raw).toList(),
      },
      titleOf: (j) => rfqRecordOptionLabel(intake, j),
      emptyText: 'No matches',
    );
    if (picked != null && mounted && intake == _intake) _selectRecord(picked);
  }

  // ─── Delivery address ───────────────────────────────────────────────────────

  void _onPhone() {
    _phoneDebounce?.cancel();
    _phoneDebounce = Timer(const Duration(milliseconds: 400), _refreshSavedAddresses);
  }

  void _onPermanent() {
    final has = _permanent.text.trim().isNotEmpty;
    if (has != _hasPermanent && mounted) setState(() => _hasPermanent = has);
  }

  /// GET /rfqs/delivery-addresses whenever its params change (web Se).
  Future<void> _refreshSavedAddresses() async {
    if (!mounted) return;
    final q = rfqSavedAddressQuery(_intake, _record, _phone.text);
    final key = q == null ? '' : jsonEncode(q);
    if (key == _addressQuery) return;
    _addressQuery = key;
    if (q == null) {
      setState(() {
        _savedAddresses = [];
        _addressLoading = false;
      });
      return;
    }
    setState(() => _addressLoading = true);
    try {
      final list = await _repo.savedDeliveryAddresses(q);
      if (mounted && _addressQuery == key) setState(() => _savedAddresses = list);
    } catch (_) {
      if (mounted && _addressQuery == key) setState(() => _savedAddresses = []);
    } finally {
      if (mounted && _addressQuery == key) setState(() => _addressLoading = false);
    }
  }

  /// Et — "Copy Permanent Address".
  void _copyPermanent() {
    final e = _permanent.text.trim();
    final t = _pincode.text.trim();
    if (e.isEmpty) {
      showSnack(context, 'No permanent address available to copy.');
      return;
    }
    setState(() {
      _savedIdx = null;
      _frozen = false;
      _delivery.text = e;
      if (t.isNotEmpty) _deliveryPin.text = t;
    });
    showSnack(context, 'Permanent address copied to delivery address.');
  }

  /// Dt — pick (or clear) a saved delivery address; a picked one is frozen.
  void _useSavedAddress(int? idx) {
    if (idx == null) {
      setState(() {
        _savedIdx = null;
        _frozen = false;
        _delivery.clear();
        _deliveryPin.clear();
      });
      return;
    }
    if (idx >= _savedAddresses.length) return;
    final n = _savedAddresses[idx];
    setState(() {
      _savedIdx = idx;
      _frozen = true;
      _delivery.text = str(n, const ['address']);
      _deliveryPin.text = str(n, const ['pincode']);
    });
  }

  Future<void> _pickSavedAddress() async {
    final list = [for (var i = 0; i < _savedAddresses.length; i++) i];
    final idx = await showSearchPicker<int>(
      context,
      title: 'Select saved delivery address',
      load: () async => list,
      titleOf: (i) => rfqSavedAddressLabel(_savedAddresses[i]),
      emptyText: 'No saved delivery addresses',
    );
    if (idx != null && mounted) _useSavedAddress(idx);
  }

  // ─── Vendors ────────────────────────────────────────────────────────────────

  /// GET /vendors?pincode=&radiusRule=service-area for the delivery (else
  /// permanent) pincode.
  void _onPin() {
    if (!mounted) return;
    final d = _pin;
    if (!_pinValid) {
      setState(() {
        _pinFor = '';
        _pinVendors = {};
      });
      return;
    }
    if (d == _pinFor) return;
    setState(() => _pinFor = d);
    _loadPinVendors(d);
  }

  Future<void> _loadPinVendors(String d) async {
    setState(() => _pinLoading = true);
    try {
      final list = await _repo.vendors(pincode: d);
      if (!mounted || _pinFor != d) return;
      setState(() {
        _pinVendors = {
          for (final v in list.map((v) => v.raw))
            if (rfqVendorSelectable(v)) rfqVendorId(v): v,
        };
      });
    } catch (_) {
      if (mounted && _pinFor == d) setState(() => _pinVendors = {});
    } finally {
      if (mounted && _pinFor == d) setState(() => _pinLoading = false);
    }
  }

  /// The district the vendors are matched on (form location, else the
  /// linked customer / lead's district).
  String get _matchLocation {
    if ((_location ?? '').trim().isNotEmpty) return _location!.trim();
    final r = _record;
    if (r != null && _intake != 'company') return str(r, const ['district', 'location']);
    return '';
  }

  RfqFormCartVendors _cartVendors(RfqFormCart cart) => rfqCartVendors(
    cart: cart,
    vendors: rfqMergeVendors(_vendors, _pinValid ? _pinVendors : const {}),
    pinVendors: _pinValid ? _pinVendors : const {},
    pincode: _pin,
    location: _matchLocation,
  );

  Future<void> _pickCartVendor(RfqFormCart cart, RfqFormCartVendors view) async {
    final picked = await showSearchPicker<Json>(
      context,
      title: 'Select Registered Vendor',
      load: () async => view.shown,
      titleOf: view.optionLabel,
      emptyText: 'No vendors found',
    );
    if (picked == null || !mounted) return;
    _update(() => rfqSelectCartVendor(_items, cart.cartId, picked));
  }

  /// The cart's Account Company (GET /account-companies?status=Active).
  Future<void> _pickAccountCompany(RfqFormCart cart) async {
    final picked = await showSearchPicker<Json>(
      context,
      title: 'Select Account Company',
      load: () async => _accountCompanies,
      titleOf: rfqAccountCompanyLabel,
      emptyText: 'No account companies found',
    );
    if (picked == null || !mounted) return;
    _update(() => rfqSetCartAccountCompany(_items, cart.cartId, picked));
  }

  Future<void> _openCallingSheet(RfqFormCart cart) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.88,
        child: _CallingSheet(
          items: _items,
          cartId: cart.cartId,
          vendors: () {
            final c = rfqCarts(_items).where((c) => c.cartId == cart.cartId).firstOrNull;
            return c == null ? const <Json>[] : _cartVendors(c).filtered;
          },
          onChanged: () => _update(() {}),
        ),
      ),
    );
    if (mounted) _update(() {});
  }

  // ─── Items ──────────────────────────────────────────────────────────────────

  _ItemCtrls _ctrl(RfqFormItem i) => _ctrls.putIfAbsent(i.id, () => _ItemCtrls(i));

  TextEditingController _purchaseCtrl(RfqFormCart cart) =>
      _purchase.putIfAbsent(cart.cartId, () => TextEditingController(text: _numText(cart.first.negotiatedPrice)));

  /// Apply [change] to the items, then bring the controllers back in line
  /// (and drop the ones of removed items / carts after this frame).
  void _update(void Function() change) {
    setState(change);
    for (final i in _items) {
      _ctrls[i.id]?.sync(i);
    }
    final carts = rfqCarts(_items);
    for (final cart in carts) {
      final c = _purchase[cart.cartId];
      if (c != null && _parseNum(c.text) != cart.first.negotiatedPrice) {
        _setText(c, _numText(cart.first.negotiatedPrice));
      }
    }
    final ids = _items.map((e) => e.id).toSet();
    final cartIds = carts.map((e) => e.cartId).toSet();
    final stale = <Object>[];
    _ctrls.removeWhere((k, v) {
      if (ids.contains(k)) return false;
      stale.add(v);
      return true;
    });
    _purchase.removeWhere((k, v) {
      if (cartIds.contains(k)) return false;
      stale.add(v);
      return true;
    });
    if (stale.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final s in stale) {
        if (s is _ItemCtrls) s.dispose();
        if (s is TextEditingController) s.dispose();
      }
    });
  }

  void _warn(String? message) {
    if (message != null) showSnack(context, message);
  }

  Future<void> _pickProduct(int index) async {
    final options = rfqProductOptions(_products, _items, index);
    final p = await showSearchPicker<RfqFormProduct>(
      context,
      title: 'Material / product name',
      load: () async => options,
      titleOf: (p) => p.label,
      leadingOf: (p) =>
          ClipRRect(borderRadius: BorderRadius.circular(8), child: AppNetworkImage(p.image, width: 40, height: 40)),
      emptyText: 'No products found',
    );
    if (p == null || !mounted || index >= _items.length) return;
    _update(() => rfqApplyProduct(_items[index], p));
  }

  /// Quantity blur: an empty / invalid / non-positive quantity becomes 1.
  void _fixQuantity(RfqFormItem item) {
    final q = item.quantity;
    _update(() {
      item.quantity = q == null || q <= 0 ? 1 : q;
      rfqRecalc(item);
    });
  }

  List<_MasterOption> get _unitOptions => _unitMasters.isNotEmpty
      ? [
          for (final u in _unitMasters)
            _MasterOption(str(u, const ['name']), str(u, const ['name']), str(u, const ['_id', 'id'])),
        ]
      : [for (final u in rfqDefaultUnits) _MasterOption(u, u, '')];

  List<_MasterOption> get _gstOptions => [
    for (final g in _gstMasters.isNotEmpty ? _gstMasters : rfqDefaultGstRates)
      _MasterOption(numOr(g, const ['rate']), rfqGstLabel(g), str(g, const ['_id', 'id'])),
  ];

  String _gstLabelOf(num rate) => _gstOptions.where((o) => o.value == rate).firstOrNull?.label ?? '${_numText(rate)}%';

  Future<void> _pickUnit(RfqFormItem item) async {
    final superAdmin = staffPermissions(context, listen: false).isSuperAdmin;
    final repo = _repo;
    final picked = await _showMasterSheet(
      title: 'Unit of measure',
      options: () => _unitOptions,
      selected: item.unit,
      canManage: superAdmin,
      addHint: 'Type new unit...',
      numeric: false,
      deleteTitle: 'Delete Unit of Measure',
      onAdd: (text) async {
        final t = text.trim();
        if (t.isEmpty) return (null, 'Please enter a unit of measure');
        if (_unitOptions.any((o) => o.label.toLowerCase() == t.toLowerCase())) {
          return (_Picked(t, 'Unit "$t" already exists'), null);
        }
        final carts = rfqCartsError(_items);
        if (carts != null) return (null, carts);
        try {
          await repo.createRfqUnit(t);
          await _loadMasters(repo);
          return (_Picked(t, 'Unit "$t" added to database'), null);
        } catch (e) {
          return (null, _errorOr(e, 'Failed to add unit of measure'));
        }
      },
      onDelete: (o) async {
        final carts = rfqCartsError(_items);
        if (carts != null) return carts;
        try {
          await repo.deleteRfqUnit(o.id);
          _update(() => rfqDropUnit(_items, o.label));
          await _loadMasters(repo);
          return 'Unit "${o.label}" deleted from database';
        } catch (e) {
          return _errorOr(e, 'Failed to delete unit');
        }
      },
    );
    if (picked == null || !mounted) return;
    _update(() => item.unit = picked.value as String);
    _warn(picked.message);
  }

  Future<void> _pickGst(RfqFormItem item) async {
    final superAdmin = staffPermissions(context, listen: false).isSuperAdmin;
    final repo = _repo;
    final picked = await _showMasterSheet(
      title: 'GST Rate (%)',
      options: () => _gstOptions,
      selected: item.gstPercent,
      canManage: superAdmin,
      addHint: 'New rate %',
      numeric: true,
      deleteTitle: 'Delete GST Rate',
      onAdd: (text) async {
        final t = text.trim();
        if (t.isEmpty) return (null, 'Please enter a GST rate percentage');
        final n = num.tryParse(t);
        if (n == null || n < 0 || n > 100) return (null, 'Please enter a valid rate between 0 and 100');
        if (_gstOptions.any((o) => o.value == n)) {
          return (_Picked(n, 'GST rate ${_numText(n)}% already exists'), null);
        }
        final carts = rfqCartsError(_items);
        if (carts != null) return (null, carts);
        final label = '${_numText(n)}% GST';
        try {
          await repo.createRfqGstRate(n, label);
          await _loadMasters(repo);
          return (_Picked(n, 'GST rate "$label" added to database'), null);
        } catch (e) {
          return (null, _errorOr(e, 'Failed to add GST rate'));
        }
      },
      onDelete: (o) async {
        final carts = rfqCartsError(_items);
        if (carts != null) return carts;
        try {
          await repo.deleteRfqGstRate(o.id);
          _update(() => rfqDropGstRate(_items, o.value as num));
          await _loadMasters(repo);
          return 'GST rate ${o.label} deleted from database';
        } catch (e) {
          return _errorOr(e, 'Failed to delete GST rate');
        }
      },
    );
    if (picked == null || !mounted) return;
    _update(() {
      item.gstPercent = picked.value as num;
      rfqRecalc(item);
    });
    _warn(picked.message);
  }

  String _errorOr(Object e, String fallback) {
    final text = crmErrorText(e);
    return text.trim().isEmpty ? fallback : text;
  }

  Future<_Picked?> _showMasterSheet({
    required String title,
    required List<_MasterOption> Function() options,
    required Object selected,
    required bool canManage,
    required String addHint,
    required bool numeric,
    required String deleteTitle,
    required Future<(_Picked?, String?)> Function(String text) onAdd,
    required Future<String> Function(_MasterOption o) onDelete,
  }) => showModalBottomSheet<_Picked>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: _MasterSheet(
        title: title,
        options: options,
        selected: selected,
        canManage: canManage,
        addHint: addHint,
        numeric: numeric,
        deleteTitle: deleteTitle,
        onAdd: onAdd,
        onDelete: onDelete,
      ),
    ),
  );

  // ─── Submit ─────────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      showSnack(context, 'Please fill the highlighted fields.');
      return;
    }
    final itemsError = rfqItemsError(_items);
    if (itemsError != null) {
      showSnack(context, itemsError);
      return;
    }
    final payload = rfqCreatePayload(
      v: RfqFormValues(
        customerName: _name.text,
        phone: _phone.text,
        email: _email.text,
        location: _location,
        pincode: _pincode.text.trim(),
        permanentAddress: _permanent.text,
        exactDeliveryAddress: _delivery.text,
        deliveryPincode: _deliveryPin.text.trim(),
        quotationType: _quotationType,
        paymentMode: _paymentMode,
        source: _source,
        notes: _notes.text,
        customerType: _customerType,
        company: _company.text,
        gst: _gst.text,
        password: _password.text,
        assignedTo: _assignedName,
        assignedToUser: _assignedUser,
      ),
      items: _items,
      intake: _intake,
      status: _subMode,
      record: _record,
    );
    setState(() => _saving = true);
    Json res;
    try {
      res = _isEdit ? await _repo.updateRfq(widget.rfqId!, payload) : await _repo.createRfq(payload);
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          _errorOr(e, 'Failed to ${_isEdit ? 'update' : 'submit'} Customer RFQ. Please check the fields and try again.'),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    if (_isEdit) {
      showSnack(context, str(res, const ['message'], 'RFQ updated successfully!'));
      context.pop(true);
      return;
    }
    showSnack(context, rfqCreatedToast(res));
    await _showSuccess(res);
  }

  Future<void> _showSuccess(Json res) async {
    final intake = _intake;
    final rfq = asJson(res['rfq'] ?? res['data'] ?? res);
    final customer = asJson(res['customer']);
    final lead = asJson(res['lead']);
    final orderIds = (rfq['orderIds'] is List ? rfq['orderIds'] as List : const []).map((e) => '$e').toList();
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final c = ctx.panel;
        return AlertDialog(
          icon: Icon(Icons.check_circle_rounded, color: c.success, size: 44),
          title: Text(rfqSuccessTitle(intake), textAlign: TextAlign.center),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rfqSuccessRefs(intake, res, _record),
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textMuted),
                ),
                if (orderIds.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Generated Vendor Orders (${orderIds.length}):',
                    style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: [for (final id in orderIds) Pill(id, color: c.action, dense: true)],
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  rfqSuccessText(intake),
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 13, color: c.textMuted),
                ),
              ],
            ),
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actionsOverflowButtonSpacing: 4,
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx, 'list'), child: const Text('View in Customer RFQs')),
            if (customer.isNotEmpty)
              TextButton(onPressed: () => Navigator.pop(ctx, 'customer'), child: const Text('View customer profile')),
            if (lead.isNotEmpty)
              TextButton(onPressed: () => Navigator.pop(ctx, 'lead'), child: const Text('View in leads CRM')),
            TextButton(onPressed: () => Navigator.pop(ctx, 'another'), child: const Text('Create another')),
          ],
        );
      },
    );
    if (!mounted) return;
    final fromList = widget.customerId == null && widget.companyId == null && widget.leadId == null;
    switch (choice) {
      case 'another':
        _resetAll();
      case 'customer':
        context.pushReplacement('/staff/customers/${str(customer, const ['_id', 'customerId'])}');
      case 'lead':
        context.pushReplacement('/staff/leads');
      default:
        if (fromList) {
          context.pop(true);
        } else {
          context.pushReplacement('/staff/rfqs');
        }
    }
  }

  /// "Create another" — the form back to its initial values (the intake and
  /// record status stay, like the web).
  void _resetAll() {
    _resetParty();
    _update(() {
      _notes.clear();
      _quotationType = 'single';
      _source = 'direct lead';
      _paymentMode = 'Pending';
      _customerType = 'Retail Buyer';
      _assignedUser = null;
      _assignedName = '';
      _items
        ..clear()
        ..addAll(rfqInitialItems());
    });
  }

  // ─── UI ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final carts = rfqCarts(_items);
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_isEdit ? 'Edit Customer RFQ' : 'Create Customer RFQ')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _isEdit ? 'Update RFQ' : 'Submit RFQ',
        icon: Icons.save_outlined,
        loading: _saving,
        onPressed: _saving || _prefilling ? null : _submit,
        secondary: OutlinedButton(
          onPressed: () => context.pop(),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text('Cancel'),
        ),
      ),
      // A Column (not a lazy ListView) so every field stays mounted and is
      // validated on submit, even when scrolled out of view.
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_prefilling) const LinearProgressIndicator(minHeight: 2),
              _partySection(context),
              _quotationSection(context),
              _materialsSection(context, carts),
              _totalsCard(context, carts),
            ],
          ),
        ),
      ),
    );
  }

  Widget _partySection(BuildContext context) {
    final c = context.panel;
    final title = rfqIntakeTitle(_intake);
    final record = _record;
    return FormSection(
      title: switch (_intake) {
        'company' => 'Company Details',
        'lead' => 'Lead Details',
        _ => 'Customer Details',
      },
      icon: switch (_intake) {
        'company' => Icons.apartment_rounded,
        'lead' => Icons.flag_outlined,
        _ => Icons.person_outline_rounded,
      },
      children: [
        PanelDropdown<String>(
          key: ValueKey('intake-$_intake'),
          label: 'Register inquiry as',
          value: _intake,
          items: const ['customer', 'lead', 'company'],
          itemLabel: rfqIntakeTitle,
          icon: Icons.how_to_reg_outlined,
          onChanged: (v) {
            if (v == null || v == _intake) return;
            setState(() => _intake = v);
            _resetParty();
          },
        ),
        PanelDropdown<String>(
          key: ValueKey('status-$_intake-$_subMode'),
          label: 'Record status',
          value: _subMode,
          items: _intake == 'company' ? const ['existing'] : const ['existing', 'new'],
          itemLabel: (s) => s == 'new' ? 'New' : 'Existing',
          icon: Icons.fact_check_outlined,
          onChanged: (v) {
            if (v == null) return;
            setState(() => _status[_intake] = v);
            _resetParty();
          },
        ),
        if (_subMode == 'existing')
          _PickField(
            key: ValueKey('record-$_intake-${record == null ? '' : str(record, const ['_id', 'id'])}'),
            label: switch (_intake) {
              'company' => 'Select registered company',
              'lead' => 'Select existing lead',
              _ => 'Select registered customer',
            },
            hint: _intake == 'company' ? 'Search by company name, ID, or phone' : 'Search by name, mobile, or ID',
            value: record == null ? null : rfqRecordOptionLabel(_intake, record),
            icon: Icons.search_rounded,
            requiredMessage: switch (_intake) {
              'company' => 'Please select a company from the database',
              'lead' => 'Please select a lead from the CRM',
              _ => 'Please select a customer from the database',
            },
            onTap: _pickRecord,
            onClear: record == null ? null : _resetParty,
          ),
        if (record != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(
              rfqLinkedLabel(_intake, record),
              color: switch (_intake) {
                'company' => Colors.purple,
                'lead' => c.info,
                _ => c.success,
              },
            ),
          ),
        if (record != null && _locked.isNotEmpty)
          _InfoBox(
            title: 'Details fetched from the selected $_partyWord are locked',
            text: 'To change them, edit the $_partyWord profile. Empty fields can still be filled in for this RFQ.',
          ),
        _Text(
          controller: _name,
          label: switch (_intake) {
            'company' => 'Company / Contact name',
            'lead' => 'Lead name',
            _ => 'Customer name',
          },
          hint: switch (_intake) {
            'company' => 'Enter company name',
            'lead' => 'Enter lead name',
            _ => 'Enter customer name',
          },
          icon: Icons.person_outline_rounded,
          requiredMessage: '$title name is required',
          locked: _locked.contains('customerName'),
        ),
        _Text(
          controller: _phone,
          label: '${_intake == 'company' ? 'Company' : title} phone number',
          hint: 'Enter ${_intake == 'company' ? 'company' : _partyWord} phone number',
          icon: RpcIcons.call,
          keyboardType: TextInputType.phone,
          requiredMessage: '$title phone number is required',
          validator: (v) => _phonePattern.hasMatch(v) ? null : 'Please enter a valid phone number',
          locked: _locked.contains('phone'),
        ),
        _Text(
          controller: _email,
          label: '$title email',
          hint: 'Enter ${_intake == 'company' ? 'company' : _partyWord} email address',
          icon: RpcIcons.mail,
          keyboardType: TextInputType.emailAddress,
          validator: Validators.email,
          locked: _locked.contains('email'),
        ),
        if (_isNew)
          _Text(
            controller: _password,
            label: _intake == 'customer' ? 'Customer portal password' : 'Lead portal password',
            hint: 'Set portal password (min 6 characters)',
            icon: Icons.lock_outline_rounded,
            obscure: true,
            validator: (v) => v.length >= 6 ? null : 'Password must be at least 6 characters',
          ),
        _SelectField<String>(
          key: ValueKey('loc-$_location-${_locked.contains('location')}'),
          label: 'District / Location',
          hint: 'Select district',
          value: _location,
          items: tamilNaduDistricts,
          icon: Icons.map_outlined,
          requiredMessage: 'District / Location is required',
          onChanged: _locked.contains('location') ? null : (v) => setState(() => _location = v),
        ),
        _Text(
          controller: _pincode,
          label: 'Permanent pincode',
          hint: 'Enter 6-digit permanent pincode (optional)',
          icon: Icons.pin_drop_outlined,
          keyboardType: TextInputType.number,
          maxLength: 6,
          validator: (v) => _pinPattern.hasMatch(v) ? null : 'Please enter a valid 6-digit pincode',
          locked: _locked.contains('pincode'),
          tooltip:
              'Fetched from the selected customer / lead / company. You can also specify the exact delivery pincode '
              'in Delivery Address Details below.',
        ),
        _SelectField<String>(
          key: ValueKey('type-$_customerType-${_locked.contains('customerType')}'),
          label: _intake == 'customer' ? 'Customer category' : 'Lead category',
          hint: 'Select category',
          value: _customerType,
          items: {...rfqCustomerCategories, ?_customerType}.toList(),
          icon: Icons.category_outlined,
          onChanged: _locked.contains('customerType') ? null : (v) => setState(() => _customerType = v),
        ),
        _Text(
          controller: _company,
          label: 'Company / Entity name',
          hint: 'Enter company name (optional)',
          icon: Icons.apartment_rounded,
          locked: _locked.contains('company'),
        ),
        _Text(
          controller: _gst,
          label: 'GST number',
          hint: 'Enter GST number (optional)',
          icon: Icons.receipt_outlined,
          locked: _locked.contains('gst'),
        ),
        _Text(
          controller: _permanent,
          label: 'Permanent address',
          hint: 'Enter permanent address (optional)',
          icon: Icons.home_outlined,
          maxLines: 2,
          locked: _locked.contains('permanentAddress'),
          helper: record == null
              ? null
              : _locked.contains('permanentAddress')
              ? 'Fetched from the $_partyWord address (address, district, state - pincode)'
              : 'This $_partyWord has no permanent address saved — enter it optionally',
        ),
        _deliveryBox(context),
      ],
    );
  }

  Widget _deliveryBox(BuildContext context) {
    final c = context.panel;
    final idx = _savedIdx;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.location_on_outlined, size: 18, color: c.action),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Delivery Address Details',
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: _hasPermanent
                  ? 'Copy permanent address into delivery address'
                  : 'Enter or fetch a permanent address first',
              child: OutlinedButton.icon(
                onPressed: _hasPermanent ? _copyPermanent : null,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Permanent Address'),
              ),
            ),
          ),
          if (_savedAddresses.isNotEmpty) ...[
            const SizedBox(height: 10),
            _PickField(
              key: ValueKey('saved-$idx'),
              label: 'Saved delivery address',
              hint: 'Select saved delivery address',
              value: idx == null || idx >= _savedAddresses.length ? null : rfqSavedAddressLabel(_savedAddresses[idx]),
              icon: Icons.bookmark_outline_rounded,
              loading: _addressLoading,
              onTap: _savedAddresses.isEmpty ? null : _pickSavedAddress,
              onClear: idx == null ? null : () => _useSavedAddress(null),
            ),
          ],
          if (_frozen) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded, size: 14, color: c.textMuted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Auto-filled & frozen from saved delivery address. Clear the dropdown or click “Copy Permanent '
                    'Address” to enter a new address.',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          _Text(
            controller: _delivery,
            label: 'Exact delivery address',
            hint: 'Enter exact site / delivery address',
            icon: Icons.location_on_outlined,
            maxLines: 2,
            requiredMessage: 'Exact delivery address is required',
            locked: _frozen,
          ),
          const SizedBox(height: 12),
          _Text(
            controller: _deliveryPin,
            label: 'Pincode',
            hint: '6-digit pincode',
            icon: Icons.pin_drop_outlined,
            keyboardType: TextInputType.number,
            maxLength: 6,
            requiredMessage: 'Delivery pincode is required',
            validator: (v) => _pinPattern.hasMatch(v) ? null : 'Please enter a valid 6-digit pincode',
            locked: _frozen,
          ),
        ],
      ),
    );
  }

  Widget _quotationSection(BuildContext context) {
    final options = {
      for (final s in _staff) str(s, const ['_id', 'id']): rfqStaffLabel(s),
    };
    final assigned = _assignedUser;
    return FormSection(
      title: 'Quotation Parameters',
      icon: Icons.description_outlined,
      children: [
        Text(
          'Quotation scope',
          style: AppFonts.panel(size: 13, weight: FontWeight.w500, color: context.panel.textMuted),
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'single', label: Text('Single quotation')),
            ButtonSegment(value: 'bulk', label: Text('Bulk project quote')),
          ],
          selected: {_quotationType},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _quotationType = s.first),
        ),
        _PickField(
          key: ValueKey('staff-$assigned'),
          label: 'Sales Executive / Assigned Staff',
          hint: _staffLoading ? 'Loading staff…' : 'Select assigned staff',
          value: assigned == null
              ? null
              : (options[assigned] ?? (_assignedName.isEmpty ? 'Assigned staff' : _assignedName)),
          icon: Icons.person_pin_outlined,
          loading: _staffLoading,
          requiredMessage: 'Please select assigned staff',
          tooltip:
              'Vendors in product line items will automatically show vendors allocated to this staff or matching '
              'their district.',
          onTap: () async {
            final picked = await showSearchPicker<Json>(
              context,
              title: 'Select assigned staff',
              load: () async => _staff,
              titleOf: rfqStaffLabel,
              emptyText: 'No staff found',
            );
            if (picked == null || !mounted) return;
            setState(() {
              _assignedUser = str(picked, const ['_id', 'id']);
              _assignedName = str(picked, const ['fullName', 'name']);
            });
          },
        ),
        PanelDropdown<String>(
          key: ValueKey('source-$_source'),
          label: 'Inquiry channel',
          value: _source,
          items: rfqSources.keys.toList(),
          itemLabel: (k) => rfqSources[k] ?? k,
          icon: Icons.campaign_outlined,
          onChanged: (v) => setState(() => _source = v ?? 'direct lead'),
        ),
        PanelDropdown<String>(
          key: ValueKey('pay-$_paymentMode'),
          label: 'Payment terms',
          value: _paymentMode,
          items: rfqPaymentTerms.keys.toList(),
          itemLabel: (k) => rfqPaymentTerms[k] ?? k,
          icon: Icons.payments_outlined,
          onChanged: (v) => setState(() => _paymentMode = v ?? 'Pending'),
        ),
        _Text(
          controller: _notes,
          label: 'Quotation notes / requirements',
          hint: 'Additional notes, site delivery instructions, or client requirements',
          icon: Icons.notes_rounded,
          maxLines: 3,
        ),
      ],
    );
  }

  Widget _materialsSection(BuildContext context, List<RfqFormCart> carts) {
    final c = context.panel;
    return FormSection(
      title: 'Requested Materials & Products',
      icon: Icons.shopping_cart_outlined,
      trailing: Pill(
        '${carts.length} ${carts.length == 1 ? 'Cart' : 'Carts'} · '
        '${_items.length} ${_items.length == 1 ? 'Product' : 'Products'}',
        color: c.action,
        dense: true,
      ),
      children: [
        for (final cart in carts) _cartCard(context, cart, carts.length),
        OutlinedButton.icon(
          onPressed: () => _update(() => rfqAddCart(_items)),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.action,
            side: BorderSide(color: c.action),
            minimumSize: const Size.fromHeight(44),
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add another cart'),
        ),
      ],
    );
  }

  Widget _cartCard(BuildContext context, RfqFormCart cart, int cartCount) {
    final c = context.panel;
    final n = cart.cartIndex + 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: c.bgCard,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Text(
                  'Cart #$n',
                  style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
                ),
              ),
              const SizedBox(width: 6),
              Pill(
                '${cart.items.length} ${cart.items.length == 1 ? 'Product' : 'Products'}',
                color: c.info,
                dense: true,
              ),
              const Spacer(),
              if (cartCount > 1)
                IconButton(
                  tooltip: 'Remove this entire cart',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _update(() => _warn(rfqRemoveCart(_items, cart.cartId))),
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Cart Total with GST: ${rfqMoney(cart.totalWithGst)}',
            style: AppFonts.panel(
              size: 13,
              weight: FontWeight.w700,
              color: cart.totalWithGst > 0 ? c.success : c.textMuted,
            ),
          ),
          const SizedBox(height: 10),
          _PickField(
            key: ValueKey('account-${cart.cartId}-${cart.first.accountCompanyId}'),
            label: 'Account Company',
            markRequired: true,
            hint: 'Select Account Company *',
            value: cart.first.accountCompanyId.isEmpty ? null : cart.first.accountCompanyName,
            icon: Icons.account_balance_outlined,
            loading: _accountLoading,
            onTap: () => _pickAccountCompany(cart),
            onClear: cart.first.accountCompanyId.isEmpty
                ? null
                : () => _update(() => rfqSetCartAccountCompany(_items, cart.cartId, null)),
          ),
          const SizedBox(height: 10),
          for (var r = 0; r < cart.items.length; r++) _itemBlock(context, cart, r),
          _vendorBlock(context, cart),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _update(() => rfqAddProductToCart(_items, cart.cartId)),
              style: TextButton.styleFrom(foregroundColor: c.action),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text('Add product to Cart #$n'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemBlock(BuildContext context, RfqFormCart cart, int r) {
    final c = context.panel;
    final item = cart.items[r];
    final index = cart.flat[r];
    final ctrl = _ctrl(item);
    final multi = cart.items.length > 1;
    return Container(
      key: ObjectKey(item),
      margin: EdgeInsets.only(top: r > 0 ? 12 : 0),
      padding: EdgeInsets.only(top: r > 0 ? 12 : 0),
      decoration: BoxDecoration(
        border: r > 0 ? Border(top: BorderSide(color: c.borderSubtle)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${multi ? 'Product #${r + 1}: ' : ''}'
                  '${item.name.isNotEmpty ? item.name : 'Product Line Item ${r + 1}'}',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              if (multi)
                Text(
                  'Item Total: ${rfqMoney(item.lineTotal)}',
                  style: AppFonts.panel(
                    size: 12,
                    weight: FontWeight.w600,
                    color: item.lineTotal > 0 ? c.success : c.textMuted,
                  ),
                ),
              if (_items.length > 1)
                IconButton(
                  tooltip: 'Remove this product item',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _update(() => _warn(rfqRemoveItem(_items, index))),
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _PickField(
            key: ValueKey('product-${item.id}-${item.productId}-${item.name}'),
            label: 'Material / product name',
            markRequired: true,
            hint: 'Select from catalog or enter product name',
            value: item.name.isEmpty ? null : item.name,
            icon: Icons.inventory_2_outlined,
            loading: _productsLoading,
            onTap: () => _pickProduct(index),
            onClear: item.name.isEmpty && item.productId.isEmpty
                ? null
                : () => _update(() => rfqApplyProduct(item, null)),
          ),
          const SizedBox(height: 10),
          _Text(
            controller: ctrl.category,
            label: 'Category / material type',
            hint: 'e.g. Cement, Steel, Aggregate',
            onChanged: (v) => setState(() {
              item.category = v;
              rfqRecalc(item);
            }),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Focus(
                  onFocusChange: (has) {
                    if (!has) _fixQuantity(item);
                  },
                  child: _Text(
                    controller: ctrl.qty,
                    label: 'Quantity *',
                    hint: 'e.g. 1.5',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (v) => setState(() {
                      item.quantity = _parseNum(v.replaceAll('-', ''))?.abs();
                      rfqRecalc(item);
                    }),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickField(
                  key: ValueKey('unit-${item.id}-${item.unit}'),
                  label: 'Unit of measure',
                  hint: 'Select or add unit',
                  value: item.unit.isEmpty ? null : item.unit,
                  onTap: () => _pickUnit(item),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Text(
                  controller: ctrl.price,
                  label: 'Selling Rate (₹ / unit)',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: _rateInput,
                  onChanged: (v) => setState(() {
                    item.price = _parseNum(v);
                    rfqRecalc(item);
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickField(
                  key: ValueKey('gst-${item.id}-${item.gstPercent}'),
                  label: 'GST Rate (%)',
                  hint: 'Select or add GST rate',
                  value: _gstLabelOf(item.gstPercent),
                  onTap: () => _pickGst(item),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: c.bgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text.rich(
                  TextSpan(
                    text: 'Taxable Base: ',
                    children: [
                      TextSpan(
                        text: rfqMoney(item.taxableBase),
                        style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ],
                  ),
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                Text.rich(
                  TextSpan(
                    text: 'GST (${_numText(item.gstPercent)}%): ',
                    children: [
                      TextSpan(
                        text: '+${rfqMoney(item.lineGst)}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: c.info),
                      ),
                    ],
                  ),
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                Text(
                  'Item Total: ${rfqMoney(item.lineTotal)}',
                  style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.success),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _Text(
            controller: ctrl.specs,
            label: 'Specifications / grade / brand notes',
            hint: 'e.g. 53 Grade OPC, 20mm Blue Metal, Fe 550D TMT',
            onChanged: (v) => item.specs = v,
          ),
        ],
      ),
    );
  }

  Widget _vendorBlock(BuildContext context, RfqFormCart cart) {
    final c = context.panel;
    final n = cart.cartIndex + 1;
    final r = cart.first;
    final view = _cartVendors(cart);
    final purchase = _purchaseCtrl(cart);
    final single = cart.items.length == 1;
    final negotiated = r.negotiatedPrice ?? 0;
    final cartItemTotalWithGst = cart.totalWithGst;
    final exceedsItemTotal = negotiated > cartItemTotalWithGst;
    final deliveryErrorText = exceedsItemTotal
        ? 'Delivery Charge cannot exceed Item Total (${rfqMoney(cartItemTotalWithGst)}).'
        : null;
    final deliveryHelperText = !exceedsItemTotal
        ? (cartItemTotalWithGst <= 0
            ? 'Item Total is ₹0 — Delivery Charge cannot exceed ₹0.'
            : (!single && negotiated > 0
                ? 'Common delivery charge applied to all ${cart.items.length} products in Cart #$n'
                : null))
        : null;
    String chip(String mode) => switch (mode) {
      'matched' => '🎯 Location & Product (${view.matched.length})',
      'location' => '📍 ${view.label} (${view.byLocation.length})',
      'product' => '📦 Cart Products (${view.byProduct.length})',
      _ => 'All Vendors (${view.all.length})',
    };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.storefront_outlined, size: 16, color: c.action),
              Text(
                'Vendor for this cart',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
              ),
              if (r.vendorName.isNotEmpty)
                Pill(r.vendorType.isEmpty ? 'Supplier' : r.vendorType, color: Colors.cyan.shade700, dense: true),
              Pill('Registered vendors', color: c.info, dense: true),
            ],
          ),
          if (view.showNotice) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              decoration: BoxDecoration(
                color: c.warningLight,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.warning.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notice: No vendors match both location "${view.label}" and products in this cart. Showing all '
                    'available vendors below.',
                    style: AppFonts.panel(size: 11.5, color: c.warning),
                  ),
                  if (view.mode != 'all')
                    TextButton(
                      onPressed: () => _update(() => rfqSetCartFilter(_items, cart.cartId, 'all')),
                      style: TextButton.styleFrom(
                        foregroundColor: c.action,
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text('View All Vendors (${view.all.length})'),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Vendor Match:',
            style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.textMuted),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final mode in [
                if (view.matched.isNotEmpty) 'matched',
                if (view.byLocation.isNotEmpty) 'location',
                if (view.byProduct.isNotEmpty) 'product',
                'all',
              ])
                ChoiceChip(
                  label: Text(chip(mode), style: const TextStyle(fontSize: 11.5)),
                  selected: view.mode == mode,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _update(() => rfqSetCartFilter(_items, cart.cartId, mode)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _openCallingSheet(cart),
              icon: const Icon(Icons.call_outlined, size: 16),
              label: Text('Call & Compare Vendors (${view.shown.length})'),
            ),
          ),
          const SizedBox(height: 10),
          _PickField(
            key: ValueKey('vendor-${cart.cartId}-${r.vendorId}'),
            label: 'Select Registered Vendor (applies to all products in Cart #$n)',
            markRequired: true,
            hint: view.placeholder,
            value: r.vendorId.isEmpty
                ? null
                : view.vendorUnavailable
                ? '${r.vendorName.isEmpty ? 'Vendor' : r.vendorName} (not available — pending / inactive / blocked)'
                : view.optionLabel(view.all.firstWhere((v) => rfqVendorId(v) == r.vendorId)),
            icon: Icons.storefront_outlined,
            loading: _vendorsLoading || _pinLoading,
            onTap: () => _pickCartVendor(cart, view),
            onClear: r.vendorId.isEmpty ? null : () => _update(() => rfqSelectCartVendor(_items, cart.cartId, null)),
          ),
          if (r.vendorName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(
                  r.vendorName,
                  style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
                if (r.vendorPhone.isNotEmpty)
                  Text('☎ ${r.vendorPhone}', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                if (r.vendorAddress.isNotEmpty)
                  Text('📍 ${r.vendorAddress}', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ],
            ),
          ],
          const SizedBox(height: 10),
          _Text(
            controller: purchase,
            label: single ? 'Delivery Charge ₹' : 'Delivery Charge (Common for Cart #$n)',
            hint: 'Delivery charge',
            helper: deliveryHelperText,
            errorText: deliveryErrorText,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: _rateInput,
            validator: (v) {
              final val = _parseNum(v) ?? 0;
              if (val > cartItemTotalWithGst) {
                return 'Delivery Charge cannot exceed Item Total (${rfqMoney(cartItemTotalWithGst)}).';
              }
              return null;
            },
            onChanged: (v) => setState(() => rfqSetCartPurchaseRate(_items, cart.cartId, _parseNum(v))),
          ),
        ],
      ),
    );
  }

  Widget _totalsCard(BuildContext context, List<RfqFormCart> carts) {
    final c = context.panel;
    final subtotal = rfqSubtotal(_items);
    final gst = rfqTotalGst(_items);
    final grand = subtotal + gst;
    final vendors = rfqAssignedVendors(_items);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmountRow('Total items', '${_items.length}'),
          AmountRow('Total quantity', _numText(rfqTotalQuantity(_items))),
          AmountRow('Taxable Subtotal', rfqMoney(subtotal)),
          AmountRow('Total GST', '+${rfqMoney(gst)}', color: c.info),
          const Divider(),
          AmountRow('Grand Total (Incl. GST)', rfqMoney(grand), bold: true, color: grand > 0 ? c.success : c.textMuted),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.infoLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Row(
              children: [
                Icon(Icons.storefront_outlined, size: 16, color: c.info),
                const SizedBox(width: 8),
                Expanded(
                  child: vendors.isEmpty
                      ? Text(
                          'Each product cart creates an individual order',
                          style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                        )
                      : Text.rich(
                          TextSpan(
                            text: 'Assigned Vendors: ',
                            children: [
                              TextSpan(
                                text: vendors.join(', '),
                                style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ],
                          ),
                          style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                        ),
                ),
                const SizedBox(width: 6),
                Pill(
                  '${carts.length} ${carts.length == 1 ? 'Cart Order' : 'Cart Orders Split'}',
                  color: c.info,
                  dense: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Form fields ──────────────────────────────────────────────────────────────

/// Text input with the web's exact required / pattern messages. [locked]
/// fields (fetched from the linked record) are read-only with a lock icon.
class _Text extends StatelessWidget {
  const _Text({
    required this.controller,
    required this.label,
    this.hint,
    this.icon,
    this.requiredMessage,
    this.validator,
    this.keyboardType,
    this.maxLines = 1,
    this.maxLength,
    this.locked = false,
    this.obscure = false,
    this.helper,
    this.errorText,
    this.tooltip,
    this.onChanged,
    this.inputFormatters,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? icon;
  final String? requiredMessage;
  final String? Function(String value)? validator;
  final TextInputType? keyboardType;
  final int maxLines;
  final int? maxLength;
  final bool locked;
  final bool obscure;
  final String? helper;
  final String? errorText;
  final String? tooltip;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TextFormField(
      controller: controller,
      inputFormatters: inputFormatters,
      readOnly: locked,
      obscureText: obscure,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      maxLines: obscure ? 1 : maxLines,
      maxLength: maxLength,
      onChanged: onChanged,
      style: locked ? TextStyle(color: c.textMuted) : null,
      decoration: InputDecoration(
        labelText: requiredMessage != null ? '$label *' : label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        errorText: errorText,
        errorMaxLines: 3,
        counterText: maxLength == null ? null : '',
        alignLabelWithHint: maxLines > 1,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: locked
            ? Tooltip(
                message: 'Fetched from the selected record',
                child: Icon(Icons.lock_outline_rounded, size: 18, color: c.textSubtle),
              )
            : tooltip == null
            ? null
            : Tooltip(
                message: tooltip!,
                triggerMode: TooltipTriggerMode.tap,
                child: Icon(Icons.info_outline_rounded, size: 18, color: c.textSubtle),
              ),
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty) return requiredMessage;
        return validator?.call(value);
      },
    );
  }
}

/// Dropdown with the web's required message.
class _SelectField<T> extends StatelessWidget {
  const _SelectField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.icon,
    this.requiredMessage,
  });

  final String label;
  final T? value;
  final List<T> items;
  final ValueChanged<T?>? onChanged;
  final String? hint;
  final IconData? icon;
  final String? requiredMessage;

  @override
  Widget build(BuildContext context) {
    return WebDropdownField<T>(
      initialValue: items.contains(value) ? value : null,
      isExpanded: true,
      hint: hint == null ? null : Text(hint!),
      decoration: InputDecoration(
        labelText: requiredMessage != null ? '$label *' : label,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: onChanged == null ? const Icon(Icons.lock_outline_rounded, size: 18) : null,
      ),
      items: [
        for (final item in items)
          DropdownMenuItem<T>(
            value: item,
            child: Text('$item', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      validator: (v) => requiredMessage != null && v == null ? requiredMessage : null,
    );
  }
}

/// Tappable select (opens a picker sheet) with optional clear and the web's
/// required message.
class _PickField extends StatelessWidget {
  const _PickField({
    super.key,
    required this.label,
    this.value,
    this.hint,
    this.icon,
    this.onTap,
    this.onClear,
    this.requiredMessage,
    this.markRequired = false,
    this.loading = false,
    this.tooltip,
  });

  final String label;
  final String? value;
  final String? hint;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final String? requiredMessage;
  final bool markRequired;
  final bool loading;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = value ?? '';
    return FormField<String>(
      initialValue: value,
      validator: (_) => requiredMessage != null && text.isEmpty ? requiredMessage : null,
      builder: (state) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: requiredMessage != null || markRequired ? '$label *' : label,
            hintText: hint,
            hintMaxLines: 2,
            errorText: state.errorText,
            prefixIcon: icon == null ? null : Icon(icon, size: 20),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                if (tooltip != null)
                  Tooltip(
                    message: tooltip!,
                    triggerMode: TooltipTriggerMode.tap,
                    child: Icon(Icons.info_outline_rounded, size: 18, color: c.textSubtle),
                  ),
                if (onClear != null)
                  IconButton(
                    tooltip: 'Clear',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                else
                  const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.arrow_drop_down_rounded)),
              ],
            ),
          ),
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 14, color: c.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.infoLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.info.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: c.info),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(text, style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Unit / GST masters sheet ─────────────────────────────────────────────────

/// Pick a unit or GST rate; Super Admin can add a new one or delete one.
class _MasterSheet extends StatefulWidget {
  const _MasterSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.canManage,
    required this.addHint,
    required this.numeric,
    required this.deleteTitle,
    required this.onAdd,
    required this.onDelete,
  });

  final String title;
  final List<_MasterOption> Function() options;
  final Object selected;
  final bool canManage;
  final String addHint;
  final bool numeric;
  final String deleteTitle;
  final Future<(_Picked?, String?)> Function(String text) onAdd;
  final Future<String> Function(_MasterOption o) onDelete;

  @override
  State<_MasterSheet> createState() => _MasterSheetState();
}

class _MasterSheetState extends State<_MasterSheet> {
  final _add = TextEditingController();
  String _q = '';
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  Future<void> _submitAdd() async {
    setState(() => _busy = true);
    final (picked, message) = await widget.onAdd(_add.text);
    if (!mounted) return;
    if (picked != null) {
      Navigator.pop(context, picked);
      return;
    }
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Future<void> _delete(_MasterOption o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.deleteTitle),
        content: Text('Delete "${o.label}" permanently?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.panel.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final message = await widget.onDelete(o);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final options = widget.options().where((o) => q.isEmpty || o.label.toLowerCase().contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Text(
              widget.title,
              style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PanelSearchField(
              hint: 'Search…',
              debounce: const Duration(milliseconds: 150),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              itemCount: options.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
              itemBuilder: (_, i) {
                final o = options[i];
                final selected = o.value == widget.selected;
                return ListTile(
                  dense: true,
                  title: Text(
                    o.label,
                    style: AppFonts.panel(
                      size: 14,
                      weight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? c.action : c.textPrimary,
                    ),
                  ),
                  leading: Icon(
                    selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    size: 18,
                    color: selected ? c.action : c.textSubtle,
                  ),
                  trailing: widget.canManage && o.id.isNotEmpty
                      ? IconButton(
                          tooltip: 'Delete',
                          onPressed: _busy ? null : () => _delete(o),
                          icon: Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
                        )
                      : null,
                  onTap: () => Navigator.pop(context, _Picked(o.value)),
                );
              },
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Text(_message!, style: AppFonts.panel(size: 12, color: c.textMuted)),
            ),
          if (widget.canManage)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _add,
                        keyboardType: widget.numeric
                            ? const TextInputType.numberWithOptions(decimal: true)
                            : TextInputType.text,
                        decoration: InputDecoration(hintText: widget.addHint, isDense: true),
                        onSubmitted: (_) => _submitAdd(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c.action),
                      onPressed: _busy ? null : _submitAdd,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Vendor calling sheet ─────────────────────────────────────────────────────

/// "Vendor Calling & Rate Comparison": quote each vendor's rate and remarks,
/// choose one, or assign the lowest quote (web inline negotiation sheet).
class _CallingSheet extends StatefulWidget {
  const _CallingSheet({required this.items, required this.cartId, required this.vendors, required this.onChanged});
  final List<RfqFormItem> items;
  final String cartId;
  final List<Json> Function() vendors;
  final VoidCallback onChanged;

  @override
  State<_CallingSheet> createState() => _CallingSheetState();
}

class _CallingSheetState extends State<_CallingSheet> {
  final Map<String, TextEditingController> _rates = {};
  final Map<String, TextEditingController> _remarks = {};
  final _search = TextEditingController();

  int get _firstIndex => widget.items.indexWhere((t) => t.cartId == widget.cartId);
  RfqFormItem? get _first {
    final i = _firstIndex;
    return i < 0 ? null : widget.items[i];
  }

  @override
  void dispose() {
    for (final c in [..._rates.values, ..._remarks.values, _search]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The rate the web shows: the quote's rate, else the cart's purchase rate
  /// for the selected vendor.
  num? _shownRate(RfqFormItem r, Json v) {
    final q = rfqQuoteOf(r, v);
    if (q != null && q.containsKey('rate') && q['rate'] != null) return numOr(q, const ['rate']);
    final selected = r.vendorId == rfqVendorId(v);
    return selected && (r.negotiatedPrice ?? 0) != 0 ? r.negotiatedPrice : null;
  }

  TextEditingController _rateCtrl(RfqFormItem r, Json v) =>
      _rates.putIfAbsent(rfqVendorId(v), () => TextEditingController(text: _numText(_shownRate(r, v))));

  TextEditingController _remarkCtrl(RfqFormItem r, Json v) => _remarks.putIfAbsent(
    rfqVendorId(v),
    () => TextEditingController(text: str(rfqQuoteOf(r, v) ?? const {}, const ['notes'])),
  );

  void _changed({bool resync = false}) {
    widget.onChanged();
    final r = _first;
    if (resync && r != null) {
      for (final v in widget.vendors()) {
        final c = _rates[rfqVendorId(v)];
        if (c != null && _parseNum(c.text) != _shownRate(r, v)) _setText(c, _numText(_shownRate(r, v)));
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = _first;
    final vendors = widget.vendors();
    if (r == null) return const SizedBox.shrink();
    final q = _search.text.trim().toLowerCase();
    final shown = q.isEmpty
        ? vendors
        : vendors
              .where(
                (v) => const ['companyName', 'vendorName', 'phone', 'mobileNumber', 'district', 'city', 'vendorType']
                    .any((k) => '${v[k] ?? ''}'.toLowerCase().contains(q)),
              )
              .toList();
    final lowest = rfqLowestQuote(r);
    final unit = r.unit.isEmpty ? 'unit' : r.unit;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Text(
              'Vendor Calling & Rate Comparison (${shown.length} Suppliers)',
              style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          if (lowest != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Pill(
                      'Lowest Quoted: ${rfqMoney(numOr(lowest, const ['rate']))} '
                      '(${str(lowest, const ['vendorName'])})',
                      color: c.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c.success),
                    onPressed: () {
                      final (warning, toast) = rfqAssignLowest(widget.items, widget.cartId, vendors);
                      if (warning != null || toast != null) showSnack(context, (warning ?? toast)!);
                      _changed(resync: true);
                    },
                    child: const Text('Assign Lowest Rate'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search vendor name, phone, district...',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const MessageView(icon: Icons.storefront_outlined, title: 'No vendors match your search.')
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final v = shown[i];
                      final id = rfqVendorId(v);
                      final selected = r.vendorId == id;
                      final phone = rfqVendorPhone(v);
                      final place = str(v, const ['district', 'city']);
                      final type = str(v, const ['vendorType']);
                      return Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
                        decoration: BoxDecoration(
                          color: selected ? c.successLight : c.bgMuted,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: selected ? c.success : c.borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  rfqVendorName(v),
                                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                                ),
                                if (type.isNotEmpty) Pill(type, color: c.textMuted, dense: true),
                                if (selected) Pill('SELECTED VENDOR', color: c.success, dense: true),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                phone.isEmpty
                                    ? Text('No phone', style: AppFonts.panel(size: 11.5, color: c.textMuted))
                                    : InkWell(
                                        onTap: () => callNumber(phone),
                                        child: Text(
                                          '☎ $phone',
                                          style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.info),
                                        ),
                                      ),
                                if (place.isNotEmpty)
                                  Text('📍 $place', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                SizedBox(
                                  width: 100,
                                  child: TextField(
                                    controller: _rateCtrl(r, v),
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: _rateInput,
                                    decoration: InputDecoration(
                                      labelText: 'Quoted Rate (₹/$unit)',
                                      hintText: 'Rate',
                                      isDense: true,
                                    ),
                                    onChanged: (t) {
                                      final quote = rfqQuoteOf(r, v);
                                      rfqUpdateQuote(
                                        widget.items,
                                        _firstIndex,
                                        v,
                                        rate: _parseNum(t),
                                        notes: quote == null ? null : str(quote, const ['notes']),
                                      );
                                      _changed();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _remarkCtrl(r, v),
                                    decoration: const InputDecoration(
                                      labelText: 'Calling Remarks',
                                      hintText: 'Terms / delivery info',
                                      isDense: true,
                                    ),
                                    onChanged: (t) {
                                      final quote = rfqQuoteOf(r, v);
                                      rfqUpdateQuote(
                                        widget.items,
                                        _firstIndex,
                                        v,
                                        rate: quote == null ? null : numOrNull(quote, const ['rate']),
                                        notes: t,
                                      );
                                      _changed();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                selected
                                    ? FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: c.success,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () => _choose(r, v),
                                        icon: const Icon(Icons.check_circle_rounded, size: 16),
                                        label: const Text('Assigned'),
                                      )
                                    : OutlinedButton(
                                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: () => _choose(r, v),
                                        child: const Text('Choose This'),
                                      ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Hide Calling Sheet')),
            ),
          ),
        ],
      ),
    );
  }

  /// U(cartId, vendor, shown rate or null).
  void _choose(RfqFormItem r, Json v) {
    final d = _shownRate(r, v);
    final toast = rfqAssignCartVendor(widget.items, widget.cartId, v, d != null && d != 0 ? d : null);
    showSnack(context, toast);
    _changed(resync: true);
  }
}
