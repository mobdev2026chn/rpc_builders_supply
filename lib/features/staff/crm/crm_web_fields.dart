import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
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

/// The Add Lead "Products" options: the names (productName || name || title,
/// trimmed) of the [type] products, without duplicates.
List<String> crmProductNamesOfType(List<Json> products, String? type) {
  if (type == null || type.isEmpty) return const [];
  final names = <String>{};
  for (final p in products) {
    if (!crmProductIsType(p, type)) continue;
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
