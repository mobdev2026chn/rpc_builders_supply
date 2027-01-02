import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../widgets/panel_form.dart';

// Fields the live web's Add Lead (AddLead.jsx) and Add Customer
// (AddCustomer.jsx) pages share: the source list and labels, the Live
// Marketing block, Customer Category / Type, the Company Name options,
// Product Category Type and Additional Contacts. Minified web names are
// noted on each.

// ─── Sources ──────────────────────────────────────────────────────────────────

/// HZ — the Live Marketing source value.
const crmLiveMarketingSource = 'live_marketing';

/// a8e / _7e — the standard channels when /leads/enums has no `sources`.
const crmDefaultSources = ['whatsapp', 'indiamart', 'facebook', 'website', 'direct', 'referel', crmLiveMarketingSource];

/// GZ — the source is Live Marketing.
bool crmIsLiveMarketing(Object? source) {
  final t = '${source ?? ''}'.toLowerCase().trim();
  return t == 'live_marketing' || t == 'live marketing' || t == 'livemarketing';
}

/// KZ — the label of a standard channel.
String crmSourceLabel(Object? source) {
  final t = '${source ?? ''}'.toLowerCase().trim();
  if (t == 'referel' || t == 'referral') return 'Referral';
  if (t == 'indiamart') return 'IndiaMART';
  if (t == 'whatsapp') return 'WhatsApp';
  if (crmIsLiveMarketing(t)) return 'Live Marketing';
  return t.isEmpty ? 'Website' : t[0].toUpperCase() + t.substring(1);
}

/// The "Standard Channels" values: the enums' `sources` (null → the default
/// list), Live Marketing added when missing, "agent" dropped.
List<String> crmStandardSources(List<String>? fromEnums) {
  final e = [...(fromEnums ?? crmDefaultSources)];
  if (!e.any(crmIsLiveMarketing)) e.add(crmLiveMarketingSource);
  return e.where((s) => s.toLowerCase() != 'agent').toList();
}

// ─── Live Marketing ───────────────────────────────────────────────────────────

/// UZ — the construction stages.
const crmConstructionStages = ['Stage 1', 'Stage 2', 'Stage 3', 'Stage 4'];

/// WZ — the star rating of a construction stage (0 for none).
int crmStageRating(Object? stage) => switch ('${stage ?? ''}') {
  'Stage 1' => 5,
  'Stage 2' => 4,
  'Stage 3' => 3,
  'Stage 4' => 2,
  _ => 0,
};

/// Construction Stage, the read-only star Rating and the required Site Photo,
/// shown while the source is Live Marketing. The form owns the upload: it
/// gets the picked file through [onPhoto] and passes the stored url back as
/// [photoUrl].
class CrmLiveMarketingFields extends StatelessWidget {
  const CrmLiveMarketingFields({
    super.key,
    required this.stage,
    required this.onStage,
    required this.photoUrl,
    required this.onPhoto,
    required this.onRemovePhoto,
    this.uploading = false,
    this.enabled = true,
  });

  final String? stage;
  final ValueChanged<String?> onStage;
  final String photoUrl;
  final ValueChanged<PickedUpload> onPhoto;
  final VoidCallback onRemovePhoto;
  final bool uploading;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rating = crmStageRating(stage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelDropdown<String>(
          key: ValueKey('construction-stage-$stage'),
          label: 'Construction Stage',
          value: stage,
          items: crmConstructionStages,
          required: true,
          requiredMessage: 'Please select construction stage',
          hint: 'Select construction stage',
          icon: Icons.construction_rounded,
          onChanged: onStage,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              'Rating',
              style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
            ),
            const SizedBox(width: 12),
            for (var i = 1; i <= 5; i++)
              Icon(
                i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 22,
                color: i <= rating ? const Color(0xFFFADB14) : c.textSubtle,
              ),
          ],
        ),
        const SizedBox(height: 12),
        FormField<String>(
          validator: (_) => photoUrl.isEmpty ? 'Site photo is required for Live Marketing' : null,
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilePickField(
                label: 'Site Photo *',
                picked: const [],
                imagesOnly: true,
                multiple: false,
                existingUrls: [if (photoUrl.isNotEmpty) photoUrl],
                onRemoveExisting: enabled ? (_) => onRemovePhoto() : null,
                onPicked: (files) {
                  if (files.isNotEmpty && enabled && !uploading) {
                    onPhoto(files.first);
                  }
                },
              ),
              if (uploading)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('Uploading site photo...', style: AppFonts.panel(size: 12, color: c.textMuted)),
                    ],
                  ),
                ),
              if (state.hasError && photoUrl.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Customer Category / Type ─────────────────────────────────────────────────

/// qZ — Customer Category.
const crmCustomerCategories = ['Individual', 'Company'];

/// JZ — the Customer Types of each category.
const crmCustomerTypesByCategory = {
  'Individual': ['Mesthri', 'Engineer', 'Contractors', 'End user'],
  'Company': ['Manufacturers', 'Traders', 'Transport', 'Builders'],
};

/// YZ — the Customer Type options of [category] (none until one is picked).
List<String> crmCustomerTypesFor(String? category) => crmCustomerTypesByCategory[category] ?? const [];

/// The saved category when it is one of the options.
String? crmMatchCustomerCategory(Object? saved) {
  final s = '${saved ?? ''}'.trim();
  return crmCustomerCategories.contains(s) ? s : null;
}

/// Edit prefill: the saved type when it is one of the category's options
/// (any case), else none.
String? crmMatchCustomerType(String? category, Object? saved) {
  final s = '${saved ?? ''}'.trim().toLowerCase();
  return crmCustomerTypesFor(category).where((t) => t.toLowerCase() == s).firstOrNull;
}

// ─── Company Name ─────────────────────────────────────────────────────────────

/// The companies the "Company Name" select lists (those with a name).
List<Json> crmNamedCompanies(List<Json> companies) =>
    companies.where((c) => str(c, const ['name']).isNotEmpty).toList();

/// "Name (companyId)", or the name alone.
String crmCompanyLabel(Json c) {
  final name = str(c, const ['name']);
  final id = str(c, const ['companyId']);
  return id.isEmpty ? name : '$name ($id)';
}

// ─── Product Category Type ────────────────────────────────────────────────────

/// Product Category Type values (labels Primary / Secondary).
const crmProductCategoryTypes = ['primary', 'secondary'];

String crmProductCategoryTypeLabel(String v) => v == 'secondary' ? 'Secondary' : 'Primary';

/// The product is of [type]: `productType`, missing counting as primary.
bool crmProductIsType(Json product, String type) {
  final t = product['productType'];
  final v = t == null || t == '' ? 'primary' : '$t';
  return v.toLowerCase().trim() == type;
}

/// Unique `productCategory` options of [type] (preserving insertion order).
List<String> crmProductCategoriesOfType(List<Json> products, String? type) {
  if (type == null || type.isEmpty) return const [];
  final cats = <String>{};
  for (final p in products) {
    if (!crmProductIsType(p, type)) continue;
    final c = str(p, const ['productCategory']).trim();
    if (c.isNotEmpty) cats.add(c);
  }
  return cats.toList();
}

/// Unique `subCategory` / `productSubCategory` options of [type] and [category].
List<String> crmProductSubCategoriesOf(List<Json> products, String? type, String? category) {
  if (type == null || type.isEmpty || category == null || category.trim().isEmpty) return const [];
  final targetCat = category.trim();
  final subs = <String>{};
  for (final p in products) {
    if (!crmProductIsType(p, type)) continue;
    if (str(p, const ['productCategory']).trim() != targetCat) continue;
    final sub = str(p, const ['subCategory', 'productSubCategory']).trim();
    if (sub.isNotEmpty) subs.add(sub);
  }
  return subs.toList();
}

/// The Add Lead "Products" options filtered by [type], optional [category],
/// and optional [subCategory] (getProductCascadeOptions).
List<String> crmProductNamesOfType(
  List<Json> products,
  String? type, {
  String? category,
  String? subCategory,
}) {
  if (type == null || type.isEmpty) return const [];
  final targetCat = (category ?? '').trim();
  final targetSub = (subCategory ?? '').trim();
  final names = <String>{};
  for (final p in products) {
    if (!crmProductIsType(p, type)) continue;
    if (targetCat.isNotEmpty && str(p, const ['productCategory']).trim() != targetCat) continue;
    if (targetSub.isNotEmpty && str(p, const ['subCategory', 'productSubCategory']).trim() != targetSub) continue;
    final n = str(p, const ['productName', 'name', 'title']).trim();
    if (n.isNotEmpty) names.add(n);
  }
  return names.toList();
}

// ─── Additional Contacts ──────────────────────────────────────────────────────

String _digits10(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(0, 10) : d;
}

/// One "Additional Contacts" row.
class CrmContactRow {
  CrmContactRow({String name = '', String phone = ''})
    : name = TextEditingController(text: name),
      phone = TextEditingController(text: phone);

  final TextEditingController name;
  final TextEditingController phone;

  void dispose() {
    name.dispose();
    phone.dispose();
  }
}

/// Edit prefill: `contactName || name`, `phoneNumber || phone` (digits, max 10).
List<CrmContactRow> crmContactRowsFrom(Object? saved) => [
  for (final c in asJsonList(saved))
    CrmContactRow(
      name: str(c, const ['contactName', 'name']),
      phone: _digits10(str(c, const ['phoneNumber', 'phone'])),
    ),
];

/// N6e — the rows with a name and a 10-digit phone.
List<Json> crmAdditionalContactsPayload(List<CrmContactRow> rows) => [
  for (final r in rows)
    if (r.name.text.trim().isNotEmpty && _digits10(r.phone.text).length == 10)
      {'contactName': r.name.text.trim(), 'phoneNumber': _digits10(r.phone.text)},
];

/// The "Additional Contacts" box: a row per contact (name + 10-digit phone,
/// both required) and "Add Contact".
class CrmAdditionalContacts extends StatelessWidget {
  const CrmAdditionalContacts({
    super.key,
    required this.rows,
    required this.onAdd,
    required this.onRemove,
    this.enabled = true,
  });

  final List<CrmContactRow> rows;
  final VoidCallback onAdd;
  final ValueChanged<CrmContactRow> onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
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
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Additional Contacts',
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      TextSpan(
                        text: ' (Synced automatically to Contact Management)',
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: enabled ? onAdd : null,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Contact'),
              ),
            ],
          ),
          for (final r in rows)
            Padding(
              key: ObjectKey(r),
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: r.name,
                          enabled: enabled,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Contact Name *',
                            hintText: 'Enter contact name',
                            prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                          ),
                          validator: (v) => (v ?? '').isEmpty ? 'Enter contact name' : null,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: r.phone,
                          enabled: enabled,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Phone Number *',
                            hintText: 'Enter 10-digit phone number',
                            prefixIcon: Icon(Icons.phone_outlined, size: 20),
                          ),
                          validator: (v) {
                            final t = v ?? '';
                            if (t.isEmpty) return 'Enter 10-digit phone number';
                            if (!RegExp(r'^\d{10}$').hasMatch(t)) {
                              return 'Phone number must be exactly 10 digits';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove contact',
                    onPressed: enabled ? () => onRemove(r) : null,
                    icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Web AddCustomer extras: Purchase Prefs, Project Status, Ratings, Usage/Sample Rows ──

const crmPeriodicPurchaseTimes = ['daily', 'weekly', 'monthly'];
const crmCustomerPurchaseTypes = ['bulk', 'retail'];
const crmProjectStatuses = ['upcoming', 'ongoing'];
const crmSampleStatuses = ['Not Given', 'Given'];

String crmOptionLabel(String v) => v.isEmpty ? '—' : '${v[0].toUpperCase()}${v.substring(1).toLowerCase()}';

class CrmCatalogProduct {
  const CrmCatalogProduct({
    required this.id,
    required this.productName,
    required this.productType,
    required this.productCategory,
    required this.productSubCategory,
  });

  final String id;
  final String productName;
  final String productType;
  final String productCategory;
  final String productSubCategory;
}

/// Web `normalizeCatalogProducts`: keeps catalog items with id and name.
List<CrmCatalogProduct> crmNormalizeCatalogProducts(List<Json> rawProducts) {
  final out = <CrmCatalogProduct>[];
  for (final p in rawProducts) {
    final id = str(p, const ['_id', 'id']).trim();
    final name = str(p, const ['productName', 'name', 'title']).trim();
    if (id.isEmpty || name.isEmpty) continue;
    final typeRaw = str(p, const ['productType'], 'primary').trim().toLowerCase();
    final cat = str(p, const ['productCategory']).trim();
    final sub = str(p, const ['subCategory', 'productSubCategory']).trim();
    out.add(
      CrmCatalogProduct(
        id: id,
        productName: name,
        productType: typeRaw.isEmpty ? 'primary' : typeRaw,
        productCategory: cat,
        productSubCategory: sub,
      ),
    );
  }
  return out;
}

class CrmProductCascade {
  const CrmProductCascade({
    required this.categories,
    required this.subCategories,
    required this.items,
  });

  final List<String> categories;
  final List<String> subCategories;
  final List<CrmCatalogProduct> items;
}

/// Web `getProductCascadeOptions`: Category → Subcategory → Product Name.
CrmProductCascade crmProductCascade(
  List<CrmCatalogProduct> catalog, {
  String? productType,
  String? category,
  String? subCategory,
}) {
  final targetType = (productType ?? '').trim().toLowerCase();
  final byType = targetType.isEmpty ? catalog : catalog.where((p) => p.productType == targetType).toList();
  final catSet = <String>{};
  for (final p in byType) {
    if (p.productCategory.isNotEmpty) catSet.add(p.productCategory);
  }
  final targetCat = (category ?? '').trim();
  final byCat = targetCat.isEmpty ? byType : byType.where((p) => p.productCategory == targetCat).toList();
  final subSet = <String>{};
  if (targetCat.isNotEmpty) {
    for (final p in byCat) {
      if (p.productSubCategory.isNotEmpty) subSet.add(p.productSubCategory);
    }
  }
  final targetSub = (subCategory ?? '').trim();
  final items = targetSub.isEmpty ? byCat : byCat.where((p) => p.productSubCategory == targetSub).toList();
  return CrmProductCascade(categories: catSet.toList(), subCategories: subSet.toList(), items: items);
}

class CrmProductEntry {
  CrmProductEntry({
    this.productCategory,
    this.productSubCategory,
    this.productId,
    this.productName = '',
    this.quantity = '',
    this.sampleStatus = 'Not Given',
  });

  String? productCategory;
  String? productSubCategory;
  String? productId;
  String productName;
  String quantity;
  String sampleStatus;
}

List<CrmProductEntry> crmMapUsageRows(Object? list) {
  final out = <CrmProductEntry>[];
  for (final item in asJsonList(list)) {
    final p = item['product'];
    final id = p is Map ? str(asJson(p), const ['_id', 'id']) : str(item, const ['product']);
    if (id.isEmpty) continue;
    final cat = str(item, const ['productCategory']).isNotEmpty
        ? str(item, const ['productCategory'])
        : (p is Map ? str(asJson(p), const ['productCategory']) : '');
    final sub = str(item, const ['productSubCategory']).isNotEmpty
        ? str(item, const ['productSubCategory'])
        : (p is Map ? str(asJson(p), const ['subCategory', 'productSubCategory']) : '');
    final name = str(item, const ['productName']).isNotEmpty
        ? str(item, const ['productName'])
        : (p is Map ? str(asJson(p), const ['productName', 'name']) : '');
    out.add(
      CrmProductEntry(
        productCategory: cat.isEmpty ? null : cat,
        productSubCategory: sub.isEmpty ? null : sub,
        productId: id,
        productName: name,
      ),
    );
  }
  return out;
}

List<CrmProductEntry> crmMapSampleRows(Object? list) {
  final out = <CrmProductEntry>[];
  for (final sp in asJsonList(list)) {
    final p = sp['product'];
    final id = p is Map ? str(asJson(p), const ['_id', 'id']) : str(sp, const ['product']);
    if (id.isEmpty) continue;
    final cat = str(sp, const ['productCategory']).isNotEmpty
        ? str(sp, const ['productCategory'])
        : (p is Map ? str(asJson(p), const ['productCategory']) : '');
    final sub = str(sp, const ['productSubCategory']).isNotEmpty
        ? str(sp, const ['productSubCategory'])
        : (p is Map ? str(asJson(p), const ['subCategory', 'productSubCategory']) : '');
    final name = str(sp, const ['productName']).isNotEmpty
        ? str(sp, const ['productName'])
        : (p is Map ? str(asJson(p), const ['productName', 'name']) : '');
    final qty = sp['quantity'];
    out.add(
      CrmProductEntry(
        productCategory: cat.isEmpty ? null : cat,
        productSubCategory: sub.isEmpty ? null : sub,
        productId: id,
        productName: name,
        quantity: qty == null ? '' : '$qty',
        sampleStatus: str(sp, const ['sampleStatus']) == 'Given' ? 'Given' : 'Not Given',
      ),
    );
  }
  return out;
}

List<Json> crmCurrentUsagePayload(List<CrmProductEntry> rows) => [
  for (final r in rows)
    if ((r.productId ?? '').isNotEmpty)
      {
        'productCategory': (r.productCategory ?? '').trim(),
        'productSubCategory': (r.productSubCategory ?? '').trim(),
        'product': r.productId!,
        'productName': r.productName,
      },
];

List<Json> crmSampleProductsPayload(List<CrmProductEntry> rows) => [
  for (final r in rows)
    if ((r.productId ?? '').isNotEmpty && (num.tryParse(r.quantity.trim()) ?? 0) > 0)
      {
        'productCategory': (r.productCategory ?? '').trim(),
        'productSubCategory': (r.productSubCategory ?? '').trim(),
        'product': r.productId!,
        'productName': r.productName,
        'quantity': num.parse(r.quantity.trim()),
        'sampleStatus': r.sampleStatus == 'Given' ? 'Given' : 'Not Given',
      },
];

/// Interactive 1-5 star picker matching Web `Rate` (`customerRating`, `buildingRating`).
class CrmStarRatingField extends StatelessWidget {
  const CrmStarRatingField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.requiredMessage,
    this.enabled = true,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final String? requiredMessage;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormField<int>(
      key: ValueKey('rate-$label-$value'),
      initialValue: value,
      validator: (v) => requiredMessage != null && (v ?? 0) < 1 ? requiredMessage : null,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 2,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(label, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary)),
              ),
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: enabled
                      ? () {
                          state.didChange(i);
                          onChanged(i);
                        }
                      : null,
                  icon: Icon(
                    i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 24,
                    color: i <= value ? const Color(0xFFFADB14) : c.textSubtle,
                  ),
                ),
            ],
          ),
          if (state.hasError)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
              child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
            ),
        ],
      ),
    );
  }
}

/// Customer Live Marketing section: Project Status (`Upcoming` / `Ongoing`),
/// Upcoming Reminder Date or dynamic Construction Stage, Customer Rating *,
/// Building Rating *, and required Site Photo *.
class CrmCustomerLiveMarketingFields extends StatelessWidget {
  const CrmCustomerLiveMarketingFields({
    super.key,
    required this.projectStatus,
    required this.onProjectStatus,
    required this.upcomingDate,
    required this.onUpcomingDate,
    required this.stage,
    required this.stages,
    required this.onStage,
    required this.customerRating,
    required this.onCustomerRating,
    required this.buildingRating,
    required this.onBuildingRating,
    required this.photoUrl,
    required this.onPhoto,
    required this.onRemovePhoto,
    this.uploading = false,
    this.enabled = true,
  });

  final String? projectStatus;
  final ValueChanged<String?> onProjectStatus;
  final DateTime? upcomingDate;
  final ValueChanged<DateTime?> onUpcomingDate;
  final String? stage;
  final List<String> stages;
  final ValueChanged<String?> onStage;
  final int customerRating;
  final ValueChanged<int> onCustomerRating;
  final int buildingRating;
  final ValueChanged<int> onBuildingRating;
  final String photoUrl;
  final ValueChanged<PickedUpload> onPhoto;
  final VoidCallback onRemovePhoto;
  final bool uploading;
  final bool enabled;

  Future<void> _pickDateTime(BuildContext context) async {
    final now = DateTime.now();
    final initial = upcomingDate != null && !upcomingDate!.isBefore(now) ? upcomingDate! : now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !context.mounted) return;
    final tod = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (tod == null) return;
    onUpcomingDate(DateTime(date.year, date.month, date.day, tod.hour, tod.minute));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final stageItems = stages.isEmpty ? crmConstructionStages : stages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelDropdown<String>(
          key: ValueKey('project-status-$projectStatus'),
          label: 'Project Status',
          value: projectStatus,
          items: crmProjectStatuses,
          hint: 'Select project status',
          icon: Icons.work_outline_rounded,
          itemLabel: crmOptionLabel,
          onChanged: onProjectStatus,
        ),
        if (projectStatus == 'upcoming') ...[
          const SizedBox(height: 12),
          FormField<DateTime>(
            key: ValueKey('upcoming-${upcomingDate?.millisecondsSinceEpoch}'),
            initialValue: upcomingDate,
            validator: (v) {
              if (v == null) return 'Please select upcoming project date & time';
              if (v.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
                return 'Upcoming project date & time cannot be in the past';
              }
              return null;
            },
            builder: (state) => InkWell(
              onTap: enabled ? () => _pickDateTime(context) : null,
              borderRadius: BorderRadius.circular(10),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Upcoming Project Reminder Date *',
                  hintText: 'Select upcoming date & time',
                  prefixIcon: const Icon(Icons.event_outlined, size: 20),
                  errorText: state.errorText,
                ),
                child: Text(
                  upcomingDate == null ? 'Select upcoming date & time' : Fmt.dateTime(upcomingDate),
                  style: AppFonts.panel(
                    size: 13.5,
                    color: upcomingDate == null ? c.textMuted : c.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
        if (projectStatus == 'ongoing') ...[
          const SizedBox(height: 12),
          PanelDropdown<String>(
            key: ValueKey('construction-stage-$stage-${stageItems.length}'),
            label: 'Construction Stage',
            value: stage != null && stageItems.contains(stage) ? stage : null,
            items: stageItems,
            required: true,
            requiredMessage: 'Please select construction stage',
            hint: 'Select construction stage',
            icon: Icons.construction_rounded,
            onChanged: onStage,
          ),
        ],
        const SizedBox(height: 12),
        CrmStarRatingField(
          label: 'Customer Rating *',
          value: customerRating,
          requiredMessage: 'Please provide customer rating',
          onChanged: onCustomerRating,
          enabled: enabled,
        ),
        const SizedBox(height: 6),
        CrmStarRatingField(
          label: 'Building Rating *',
          value: buildingRating,
          requiredMessage: 'Please provide building rating',
          onChanged: onBuildingRating,
          enabled: enabled,
        ),
        const SizedBox(height: 10),
        FormField<String>(
          key: ValueKey('site-photo-$photoUrl'),
          initialValue: photoUrl,
          validator: (_) => photoUrl.isEmpty ? 'Site photo is required for Live Marketing' : null,
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilePickField(
                label: 'Site Photo *',
                picked: const [],
                imagesOnly: true,
                multiple: false,
                existingUrls: [if (photoUrl.isNotEmpty) photoUrl],
                onRemoveExisting: enabled ? (_) => onRemovePhoto() : null,
                onPicked: (files) {
                  if (files.isNotEmpty && enabled && !uploading) {
                    onPhoto(files.first);
                  }
                },
              ),
              if (uploading)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('Uploading site photo...', style: AppFonts.panel(size: 12, color: c.textMuted)),
                    ],
                  ),
                ),
              if (state.hasError && photoUrl.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared card section for both Web `CurrentUsageProductsSection`
/// ([isSample] = false) and `SampleProductsSection` ([isSample] = true).
class CrmProductRowsSection extends StatelessWidget {
  const CrmProductRowsSection({
    super.key,
    required this.title,
    required this.badge,
    required this.badgeColor,
    required this.emptyText,
    required this.addButtonLabel,
    required this.rows,
    required this.catalog,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
    this.isSample = false,
    this.enabled = true,
  });

  final String title;
  final String badge;
  final Color badgeColor;
  final String emptyText;
  final String addButtonLabel;
  final List<CrmProductEntry> rows;
  final List<CrmCatalogProduct> catalog;
  final VoidCallback onAdd;
  final ValueChanged<CrmProductEntry> onRemove;
  final VoidCallback onChanged;
  final bool isSample;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pickedCount = rows.where((r) => (r.productId ?? '').isNotEmpty).length;
    final limitReached = catalog.isNotEmpty && pickedCount >= catalog.length;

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
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.science_outlined, size: 17, color: c.action),
              Text(title, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: c.isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(badge, style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: c.bgCard,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Text(
                emptyText,
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            )
          else
            for (var i = 0; i < rows.length; i++)
              _buildRow(context, c, rows[i], i),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: enabled && !limitReached ? onAdd : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: c.action,
              side: BorderSide(color: c.action.withValues(alpha: 0.45)),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(addButtonLabel),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, PanelColors c, CrmProductEntry row, int index) {
    final usedElsewhere = <String>{
      for (var i = 0; i < rows.length; i++)
        if (i != index && (rows[i].productId ?? '').isNotEmpty) rows[i].productId!,
    };
    final available = catalog.where((p) => !usedElsewhere.contains(p.id)).toList();
    final cascade = crmProductCascade(
      available,
      category: row.productCategory,
      subCategory: row.productSubCategory,
    );
    final prodIds = [for (final p in cascade.items) p.id];
    final prodNameById = {for (final p in available) p.id: p};

    return Container(
      key: ObjectKey(row),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${index + 1}. ${row.productName.isEmpty ? 'Select product' : row.productName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                ),
              ),
              IconButton(
                tooltip: 'Remove product',
                visualDensity: VisualDensity.compact,
                onPressed: enabled ? () => onRemove(row) : null,
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PanelDropdown<String>(
            key: ValueKey('cat-${identityHashCode(row)}-${row.productCategory}-${cascade.categories.length}'),
            label: 'Product Category',
            required: true,
            requiredMessage: 'Select category',
            value: row.productCategory != null && cascade.categories.contains(row.productCategory)
                ? row.productCategory
                : null,
            items: cascade.categories,
            hint: 'Select category',
            onChanged: (v) {
              row.productCategory = v;
              row.productSubCategory = null;
              row.productId = null;
              row.productName = '';
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          PanelDropdown<String>(
            key: ValueKey(
              'sub-${identityHashCode(row)}-${row.productCategory}-${row.productSubCategory}-${cascade.subCategories.length}',
            ),
            label: 'Product Subcategory',
            required: cascade.subCategories.isNotEmpty,
            requiredMessage: 'Select subcategory',
            value: row.productSubCategory != null && cascade.subCategories.contains(row.productSubCategory)
                ? row.productSubCategory
                : null,
            items: cascade.subCategories,
            hint: row.productCategory == null
                ? 'Select category first'
                : (cascade.subCategories.isEmpty ? 'No subcategories' : 'Select subcategory'),
            onChanged: row.productCategory == null || cascade.subCategories.isEmpty
                ? null
                : (v) {
                    row.productSubCategory = v;
                    row.productId = null;
                    row.productName = '';
                    onChanged();
                  },
          ),
          const SizedBox(height: 8),
          PanelDropdown<String>(
            key: ValueKey('prod-${identityHashCode(row)}-${row.productId}-${prodIds.length}'),
            label: 'Product Name',
            required: true,
            requiredMessage: 'Select a product',
            value: row.productId != null && prodIds.contains(row.productId) ? row.productId : null,
            items: prodIds,
            itemLabel: (id) => prodNameById[id]?.productName ?? id,
            hint: row.productCategory == null ? 'Select category first' : 'Select product',
            onChanged: row.productCategory == null
                ? null
                : (v) {
                    final matched = v == null ? null : prodNameById[v];
                    row.productId = v;
                    row.productName = matched?.productName ?? '';
                    if (matched != null) {
                      if (matched.productCategory.isNotEmpty) row.productCategory = matched.productCategory;
                      if (matched.productSubCategory.isNotEmpty) row.productSubCategory = matched.productSubCategory;
                    }
                    onChanged();
                  },
          ),
          if (isSample) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: row.quantity,
                    enabled: enabled,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
                    onChanged: (v) => row.quantity = v,
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return 'Enter qty';
                      final n = num.tryParse(t);
                      return n != null && n > 0 ? null : 'Must be > 0';
                    },
                    decoration: const InputDecoration(labelText: 'Quantity *', hintText: 'Qty', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PanelDropdown<String>(
                    key: ValueKey('status-${identityHashCode(row)}-${row.sampleStatus}'),
                    label: 'Sample Status',
                    required: true,
                    value: crmSampleStatuses.contains(row.sampleStatus) ? row.sampleStatus : 'Not Given',
                    items: crmSampleStatuses,
                    onChanged: (v) {
                      row.sampleStatus = v ?? 'Not Given';
                      onChanged();
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
