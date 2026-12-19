import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/map_location_picker.dart';
import '../widgets/panel_form.dart';
import 'companies_screens.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'company_detail_data.dart';
import '../../../widgets/web_dropdown.dart';

// Add / Edit Company (web `O4`): the company master form, its location-URL
// pincode lookup and the create / update payload.

class CompanyFormScreen extends StatelessWidget {
  const CompanyFormScreen({super.key, this.companyId, this.initial});
  final String? companyId;
  final CompanyRecord? initial;

  @override
  Widget build(BuildContext context) {
    final editing = companyId != null;
    final title = editing ? 'Edit Company' : 'Add Company';
    return CrmGate(
      module: ModuleKeys.crm,
      submodule: 'companies',
      page: 'companies-create-edit',
      action: editing ? 'update' : 'create',
      title: title,
      child: !editing
          ? const _CompanyForm()
          : initial != null && initial!.id == companyId
          ? _CompanyForm(company: initial)
          : _LoadCompany(id: companyId!, title: title),
    );
  }
}

class _LoadCompany extends StatefulWidget {
  const _LoadCompany({required this.id, required this.title});
  final String id;
  final String title;

  @override
  State<_LoadCompany> createState() => _LoadCompanyState();
}

class _LoadCompanyState extends State<_LoadCompany> {
  late Future<CompanyRecord> _future = CrmRecordsRepository.of(context).company(widget.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CompanyRecord>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasData) return _CompanyForm(company: snap.data);
        return Scaffold(
          appBar: AppBar(title: LiveTitle(Text(widget.title)), flexibleSpace: const AppBarSkyline()),
          body: snap.hasError
              ? MessageView.error(
                  snap.error!,
                  onRetry: () =>
                      setState(() => _future = CrmRecordsRepository.of(context).company(widget.id)),
                )
              : const LoadingView(),
        );
      },
    );
  }
}

class _CompanyForm extends StatefulWidget {
  const _CompanyForm({this.company});
  final CompanyRecord? company;

  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm> {
  final _formKey = GlobalKey<FormState>();
  late final CompanyRecord? _c = widget.company;
  bool get _editing => _c != null;
  String _v(String k) => _c == null ? '' : str(_c.raw, [k]);
  num? _num(String k) => _c == null ? null : numOrNull(_c.raw, [k]);

  // O4 setFieldsValue on edit: `e.x || default`; initialValues on create.
  late final _name = TextEditingController(text: _v('name'));
  late final _legalName = TextEditingController(text: _v('legalName'));
  late final _locationUrl = TextEditingController(text: _v('locationUrl'));
  late final _pincode = TextEditingController(text: _v('pincode'));
  late final _address = TextEditingController(text: _v('address'));
  late final _contactPerson = TextEditingController(text: _v('contactPerson'));
  late final _contactDesignation = TextEditingController(text: _v('contactDesignation'));
  late final _phone = TextEditingController(text: _v('phone'));
  late final _altPhone = TextEditingController(text: _v('altPhone'));
  late final _email = TextEditingController(text: _v('email'));
  late final _accountsEmail = TextEditingController(text: _v('accountsEmail'));
  late final _website = TextEditingController(text: _v('website'));
  late final _notes = TextEditingController(text: _v('notes'));
  late final _creditLimit = TextEditingController(text: _jsNum(_num('creditLimit') ?? 0));
  late final _creditDueDays = TextEditingController(text: _jsNum(_orDefault(_num('creditDueDays'), 30)));
  late final _creditAlert = TextEditingController(text: _jsNum(_orDefault(_num('creditAlertThreshold'), 10000)));
  late final _gstin = TextEditingController(text: _v('gstin'));
  late final _pan = TextEditingController(text: _v('panNumber'));
  late final _cin = TextEditingController(text: _v('cinNumber'));
  late final _tan = TextEditingController(text: _v('tanNumber'));
  late final _msme = TextEditingController(text: _v('msmeNumber'));
  late final _bankName = TextEditingController(text: _v('bankName'));
  late final _accountNumber = TextEditingController(text: _v('accountNumber'));
  late final _ifsc = TextEditingController(text: _v('ifscCode'));
  late final _branch = TextEditingController(text: _v('branchName'));

  late String _type = _v('companyType').isEmpty ? 'Client / Buyer' : _v('companyType');
  late String _industry = _v('industry').isEmpty ? 'Commercial & Infrastructure' : _v('industry');
  late String _status = _v('status').isEmpty ? 'Active' : _v('status');
  late num _rating = _orDefault(_num('rating'), 5);
  late String? _district = _editing ? (_v('city').isEmpty ? 'Chennai' : _v('city')) : null;
  late final String _country = _v('country').isEmpty ? 'India' : _v('country');
  late final String _state = _v('state').isEmpty ? 'Tamil Nadu' : _v('state');
  late String _paymentTerms = _v('paymentTerms').isEmpty ? '30 Days Credit' : _v('paymentTerms');
  late String? _assignedTo = _c == null || _c.assignedTo.isEmpty ? null : _c.assignedTo;
  late String _assignedToName = _v('assignedToName');
  late String _assignedToEmail = _v('assignedToEmail');
  List<Json> _staff = [];
  bool _staffLoading = true;
  String _nextId = '';
  bool _nextIdLoading = false;
  bool _saving = false;
  Timer? _urlTimer;
  late String _lastResolvedUrl = _initialResolved();
  String _lookupMsg = '';
  bool _lookupError = false;
  bool _lookupLoading = false;

  // What the last link / map pin filled: a new one may replace these, never
  // what was typed or picked by hand.
  String _autoAddress = '';
  String? _autoDistrict;

  static num _orDefault(num? v, num fallback) => v == null || v == 0 ? fallback : v;
  static String _jsNum(num n) => n == n.truncate() ? '${n.toInt()}' : '$n';

  /// C4: a saved link whose pincode is already six digits is not looked up again.
  String _initialResolved() {
    final url = _v('locationUrl').trim();
    return url.isNotEmpty && RegExp(r'^\d{6}$').hasMatch(_v('pincode')) ? url : '';
  }

  List<TextEditingController> get _controllers => [
    _name,
    _legalName,
    _locationUrl,
    _pincode,
    _address,
    _contactPerson,
    _contactDesignation,
    _phone,
    _altPhone,
    _email,
    _accountsEmail,
    _website,
    _notes,
    _creditLimit,
    _creditDueDays,
    _creditAlert,
    _gstin,
    _pan,
    _cin,
    _tan,
    _msme,
    _bankName,
    _accountNumber,
    _ifsc,
    _branch,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOptions());
  }

  @override
  void dispose() {
    _urlTimer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _onLocationUrlChanged(String value) {
    _urlTimer?.cancel();
    final url = value.trim();
    if (url.isEmpty) {
      _lastResolvedUrl = '';
      setState(() {
        _lookupMsg = '';
        _lookupError = false;
        _lookupLoading = false;
      });
      return;
    }
    if (url == _lastResolvedUrl) return;
    _urlTimer = Timer(const Duration(milliseconds: 600), () => _resolveLocation(url));
  }

  /// The web's location-URL hook (C4, district field = `city`).
  Future<void> _resolveLocation(String url) async {
    _lastResolvedUrl = url;
    setState(() {
      _lookupMsg = 'Fetching pincode from the location…';
      _lookupError = false;
      _lookupLoading = true;
    });
    try {
      final res = await CrmRecordsRepository.of(context).resolveLocationUrl(url);
      if (!mounted || _locationUrl.text.trim() != url) return;
      final fill = await linkFillFrom(res);
      if (!mounted || _locationUrl.text.trim() != url) return;
      setState(() {
        _lookupLoading = false;
        if (fill.pincode.isNotEmpty) _pincode.text = fill.pincode;
        final d = fill.district;
        if (d != null && ((_district ?? '').isEmpty || _district == _autoDistrict)) _district = _autoDistrict = d;
        if (fill.address.isNotEmpty && (_address.text.trim().isEmpty || _address.text == _autoAddress)) {
          _address.text = _autoAddress = fill.address;
        }
        _lookupMsg = fill.message;
        _lookupError = fill.pincode.isEmpty;
      });
    } catch (e) {
      if (!mounted) return;
      _lastResolvedUrl = '';
      setState(() {
        _lookupLoading = false;
        _lookupMsg = e is ApiException && e.data is Map && str(asJson(e.data), const ['message']).isNotEmpty
            ? str(asJson(e.data), const ['message'])
            : 'Could not get the pincode from this link. Enter it manually.';
        _lookupError = true;
      });
    }
  }

  /// Map pin → its Google Maps link in Location URL, the pin's address,
  /// pincode and district; then the same pincode lookup as a pasted link.
  Future<void> _pickOnMap() async {
    final picked = await pickLocationOnMap(
      context,
      initialUrl: _locationUrl.text,
      resolve: CrmRecordsRepository.of(context).resolveLocationUrl,
    );
    if (picked == null || !mounted) return;
    final url = picked.mapsUrl;
    _urlTimer?.cancel();
    setState(() {
      _locationUrl.text = url;
      if (picked.address.isNotEmpty) _address.text = _autoAddress = picked.address;
      if (picked.pincode.isNotEmpty) _pincode.text = picked.pincode;
      if (picked.district != null) _district = _autoDistrict = picked.district;
    });
    _resolveLocation(url);
  }

  Future<void> _loadOptions() async {
    if (!mounted) return;
    final repo = CrmRecordsRepository.of(context);
    if (!_editing) {
      setState(() => _nextIdLoading = true);
      repo
          .nextCompanyId()
          .then((id) {
            if (mounted) setState(() => _nextId = id);
          })
          .catchError((_) {})
          .whenComplete(() {
            if (mounted) setState(() => _nextIdLoading = false);
          });
    }
    try {
      final users = companyFormStaff(await repo.userDocuments());
      if (mounted) setState(() => _staff = users);
    } catch (_) {
      /* the account manager stays optional */
    } finally {
      if (mounted) setState(() => _staffLoading = false);
    }
  }

  /// Account manager picked: its name / email go along (hidden fields).
  void _pickStaff(String? id) => setState(() {
    _assignedTo = id;
    final u = id == null ? null : _staff.where((s) => idOf(s) == id).firstOrNull;
    if (id == null) {
      _assignedToName = '';
      _assignedToEmail = '';
    } else if (u != null) {
      _assignedToName = str(u, const ['name', 'fullName']);
      _assignedToEmail = str(u, const ['email']);
    }
  });

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      showSnack(context, 'Please fix the highlighted fields before saving.');
      return;
    }
    final values = <String, dynamic>{
      'name': _name.text,
      'legalName': _legalName.text,
      'companyType': _type,
      'industry': _industry,
      'status': _status,
      'assignedTo': ?_assignedTo,
      'assignedToName': _assignedToName,
      'assignedToEmail': _assignedToEmail,
      'rating': _rating,
      'contactPerson': _contactPerson.text,
      'contactDesignation': _contactDesignation.text,
      'phone': _phone.text,
      'altPhone': _altPhone.text,
      'email': _email.text,
      'accountsEmail': _accountsEmail.text,
      'website': _website.text,
      'locationUrl': _locationUrl.text,
      'pincode': _pincode.text,
      'city': _district,
      'country': _country,
      'state': _state,
      'address': _address.text,
      'creditLimit': num.tryParse(_creditLimit.text.replaceAll(',', '').trim()),
      'paymentTerms': _paymentTerms,
      'creditDueDays': num.tryParse(_creditDueDays.text.trim()),
      'creditAlertThreshold': num.tryParse(_creditAlert.text.trim()),
      'gstin': _gstin.text,
      'panNumber': _pan.text,
      'cinNumber': _cin.text,
      'tanNumber': _tan.text,
      'msmeNumber': _msme.text,
      'bankName': _bankName.text,
      'accountNumber': _accountNumber.text,
      'ifscCode': _ifsc.text,
      'branchName': _branch.text,
      'notes': _notes.text,
    };
    final body = companyFormPayload(values, editing: _editing);
    setState(() => _saving = true);
    try {
      final repo = CrmRecordsRepository.of(context);
      if (_editing) {
        await repo.updateCompany(_c!.id, body);
        if (!mounted) return;
        showSnack(context, 'Company updated successfully!');
        context.pop(true);
      } else {
        final created = await repo.createCompany(body);
        if (!mounted) return;
        showSnack(context, 'Company registered successfully!');
        if (created.id.isNotEmpty) {
          context.pushReplacement('/staff/companies/${created.id}', extra: created);
        } else {
          context.pop(true);
        }
      }
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String v, String message) => v.trim().isEmpty ? message : null;

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    IconData? icon,
    bool required = false,
    TextInputType? keyboardType,
    int maxLines = 1,
    int? maxLength,
    String? Function(String v)? validator,
    ValueChanged<String>? onChanged,
    Widget? suffix,
  }) => PanelTextField(
    controller: controller,
    label: required ? '$label *' : label,
    hint: hint,
    icon: icon,
    keyboardType: keyboardType,
    maxLines: maxLines,
    maxLength: maxLength,
    validator: validator,
    onChanged: onChanged,
    suffix: suffix,
  );

  Widget _readOnly(String label, String value, {String? hint, IconData? icon}) {
    final c = context.panel;
    return InputDecorator(
      decoration: InputDecoration(labelText: label, prefixIcon: icon == null ? null : Icon(icon, size: 20)),
      child: Text(
        value.isEmpty ? (hint ?? '') : value,
        style: AppFonts.panel(
          size: 14,
          weight: value.isEmpty ? FontWeight.w400 : FontWeight.w600,
          color: value.isEmpty ? c.textSubtle : c.textPrimary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final displayId = _editing ? _c!.companyId : _nextId;
    final staffIds = [for (final s in _staff) idOf(s)];
    if (_assignedTo != null && !staffIds.contains(_assignedTo)) staffIds.insert(0, _assignedTo!);
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Company${displayId.isEmpty ? '' : ' ($displayId)'}' : 'Add Company')),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Update Company' : 'Save Company',
        icon: Icons.save_rounded,
        loading: _saving,
        onPressed: _saving ? null : _submit,
        secondary: OutlinedButton(onPressed: _saving ? null : () => context.pop(), child: const Text('Cancel')),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            // The web shows the first group without a heading.
            CrmFormGroup(
              children: [
                _readOnly(
                  'Company ID',
                  displayId,
                  hint: _nextIdLoading ? 'Generating Company ID...' : 'Auto-generated upon save',
                  icon: Icons.badge_outlined,
                ),
                _field(
                  _name,
                  'Company Name',
                  required: true,
                  hint: 'e.g. Larsen & Toubro Construction Ltd',
                  icon: Icons.business_rounded,
                  validator: (v) => _required(v, 'Please enter company name'),
                ),
                _field(
                  _legalName,
                  'Legal / Registered Name',
                  hint: 'As per GST / PAN certificate',
                  icon: Icons.gavel_rounded,
                ),
                PanelDropdown<String>(
                  label: 'Company Type',
                  required: true,
                  value: _type,
                  items: {...companyTypes, _type}.toList(),
                  icon: Icons.category_outlined,
                  onChanged: (v) => setState(() => _type = v ?? _type),
                ),
                PanelDropdown<String>(
                  label: 'Industry',
                  value: _industry,
                  items: {...companyIndustries, _industry}.toList(),
                  icon: Icons.factory_outlined,
                  onChanged: (v) => setState(() => _industry = v ?? _industry),
                ),
                PanelDropdown<String>(
                  label: 'Relationship Status',
                  value: _status,
                  items: {...companyStatuses, _status}.toList(),
                  icon: Icons.flag_outlined,
                  onChanged: (v) => setState(() => _status = v ?? _status),
                ),
                PanelDropdown<String>(
                  key: ValueKey('staff-${staffIds.length}-$_assignedTo'),
                  label: 'Assigned Account Manager',
                  value: _assignedTo,
                  items: staffIds,
                  hint: _staffLoading ? 'Loading…' : 'Select staff member',
                  icon: Icons.support_agent_rounded,
                  itemLabel: (id) {
                    final s = _staff.where((x) => idOf(x) == id).firstOrNull;
                    return s == null ? '$_assignedToName ($_assignedToEmail)' : companyFormStaffLabel(s);
                  },
                  onChanged: _pickStaff,
                ),
                if (_assignedTo != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: () => _pickStaff(null), child: const Text('Clear')),
                  ),
                Row(
                  children: [
                    Text('Initial Rating', style: AppFonts.panel(size: 13, color: c.textMuted)),
                    const SizedBox(width: 8),
                    for (var i = 1; i <= 5; i++)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        // allowHalf: tapping a full star again makes it half.
                        onPressed: () => setState(() => _rating = _rating == i ? i - 0.5 : i),
                        icon: Icon(
                          _rating >= i
                              ? Icons.star_rounded
                              : (_rating >= i - 0.5 ? Icons.star_half_rounded : Icons.star_border_rounded),
                          color: c.action,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            FormSection(
              title: 'Primary Contact & Communication',
              icon: Icons.contact_phone_outlined,
              children: [
                _field(_contactPerson, 'Contact Person Name', hint: 'e.g. Rajesh Kannan', icon: Icons.person_outline_rounded),
                _field(_contactDesignation, 'Designation / Role', hint: 'e.g. GM - Procurement', icon: Icons.badge_outlined),
                _field(
                  _phone,
                  'Mobile / Direct Phone',
                  required: true,
                  hint: 'e.g. 9876543210',
                  keyboardType: TextInputType.phone,
                  icon: RpcIcons.call,
                  validator: (v) => _required(v, 'Please enter contact phone'),
                ),
                _field(
                  _altPhone,
                  'Alternative Phone / Landline',
                  hint: 'e.g. 044-24567890',
                  keyboardType: TextInputType.phone,
                  icon: RpcIcons.call,
                ),
                _field(
                  _email,
                  'Official Email',
                  hint: 'procurement@company.com',
                  keyboardType: TextInputType.emailAddress,
                  icon: RpcIcons.mail,
                ),
                _field(
                  _accountsEmail,
                  'Accounts / Billing Email',
                  hint: 'accounts@company.com',
                  keyboardType: TextInputType.emailAddress,
                  icon: RpcIcons.mail,
                ),
                _field(
                  _website,
                  'Corporate Website',
                  hint: 'https://www.company.com',
                  keyboardType: TextInputType.url,
                  icon: Icons.language_rounded,
                ),
              ],
            ),
            FormSection(
              title: 'Registered Address',
              icon: Icons.place_outlined,
              children: [
                _field(
                  _locationUrl,
                  'Location URL',
                  hint: 'https://maps.google.com/?q=... or https://maps.app.goo.gl/...',
                  keyboardType: TextInputType.url,
                  icon: Icons.map_outlined,
                  onChanged: _onLocationUrlChanged,
                  suffix: MapPickButton(onPressed: _saving ? null : _pickOnMap),
                ),
                Text(
                  '(Paste Google Maps link to auto-fill pincode & district, or tap Map to pin the spot)',
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                _field(
                  _pincode,
                  'Pincode',
                  required: true,
                  hint: 'Enter 6-digit pincode',
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  icon: Icons.pin_drop_outlined,
                  validator: (v) => v.trim().isEmpty
                      ? 'Pincode is required'
                      : (RegExp(r'^[0-9]{6}$').hasMatch(v) ? null : 'Please enter a valid 6-digit pincode'),
                ),
                if (_lookupMsg.isNotEmpty)
                  Text(
                    _lookupMsg,
                    style: AppFonts.panel(
                      size: 11.5,
                      color: _lookupLoading ? c.textMuted : (_lookupError ? c.danger : c.success),
                    ),
                  ),
                WebDropdownField<String>(
                  key: ValueKey('district-$_district'),
                  initialValue: _district,
                  isExpanded: true,
                  hint: const Text('Select district'),
                  decoration: const InputDecoration(
                    labelText: 'District *',
                    prefixIcon: Icon(Icons.location_city_outlined, size: 20),
                  ),
                  items: [
                    for (final d in {...tamilNaduDistricts, ?_district}) DropdownMenuItem(value: d, child: Text(d)),
                  ],
                  onChanged: (v) => setState(() => _district = v),
                  validator: (v) => v == null || v.isEmpty ? 'District is required' : null,
                ),
                _readOnly('Country *', _country, icon: Icons.language_rounded),
                _readOnly('State *', _state, icon: Icons.map_outlined),
                _field(
                  _address,
                  'Address',
                  required: true,
                  hint: 'Door no., street, area / landmark',
                  maxLines: 2,
                  icon: Icons.home_work_outlined,
                  validator: (v) => _required(v, 'Address is required'),
                ),
              ],
            ),
            FormSection(
              title: 'Commercial & Credit Terms',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                _field(
                  _creditLimit,
                  'Credit Limit (₹)',
                  hint: '0 (No Credit / Advance)',
                  keyboardType: TextInputType.number,
                  icon: Icons.currency_rupee_rounded,
                ),
                PanelDropdown<String>(
                  label: 'Payment Terms',
                  value: _paymentTerms,
                  items: {...companyPaymentTerms, _paymentTerms}.toList(),
                  icon: Icons.schedule_rounded,
                  onChanged: (v) => setState(() => _paymentTerms = v ?? _paymentTerms),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _creditDueDays,
                        'Credit Due (Days)',
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final n = num.tryParse(v.trim());
                          return v.trim().isEmpty || (n != null && n >= 0 && n <= 180) ? null : '0 - 180';
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(_creditAlert, 'Alert Threshold (₹)', keyboardType: TextInputType.number),
                    ),
                  ],
                ),
              ],
            ),
            FormSection(
              title: 'Tax, Legal & Bank Details',
              icon: Icons.verified_outlined,
              children: [
                _field(_gstin, 'GSTIN Number', hint: 'e.g. 33AAAAA0000A1Z5', maxLength: 15),
                _field(_pan, 'PAN Number', hint: 'e.g. AAAAA0000A', maxLength: 10),
                _field(_cin, 'CIN Number', hint: 'L/U followed by digits'),
                _field(_tan, 'TAN Number', hint: 'TAN Number'),
                _field(_msme, 'MSME / Udyam', hint: 'UDYAM-XX-XX-XXXX'),
                _field(_bankName, 'Bank Name', hint: 'e.g. HDFC Bank Ltd', icon: Icons.account_balance_outlined),
                _field(_accountNumber, 'Account Number', hint: 'Account Number', keyboardType: TextInputType.number),
                _field(_ifsc, 'IFSC Code', hint: 'e.g. HDFC0001234', maxLength: 11),
                _field(_branch, 'Branch Name', hint: 'Branch name'),
              ],
            ),
            FormSection(
              title: 'Internal Notes & Remarks',
              icon: Icons.notes_rounded,
              children: [
                _field(
                  _notes,
                  'Notes / Remarks',
                  hint: 'Additional background, preferred delivery slots, key business terms, project locations...',
                  maxLines: 3,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
