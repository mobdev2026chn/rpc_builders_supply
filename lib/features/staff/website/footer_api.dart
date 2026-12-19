import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';

// Website footer — the live panel's Footer Management page (footerApi:
// GET /footer, PUT /footer, quick-links / office-locations / social-links CRUD,
// POST /footer/reset).

/// Social platforms of the web's platform select (value → label).
const footerPlatforms = <String, String>{
  'instagram': 'Instagram',
  'facebook': 'Facebook',
  'twitter': 'Twitter / X',
  'linkedin': 'LinkedIn',
  'youtube': 'YouTube',
  'whatsapp': 'WhatsApp',
  'custom': 'Custom',
};

/// The web's fallbacks when the footer document has no value.
const kFooterDefaultCompany = 'RPC Builders';
const kFooterDefaultCopyright = '© {year} RPC Builders. All rights reserved.';
const kFooterDefaultTruckAlt = 'RPC Delivery Truck';
const kFooterDefaultGstin = 'GSTIN: 33GDHPS2804C1ZT';

/// Rows sorted like the web table: `(a.order || 0) - (b.order || 0)`, keeping
/// the stored order for ties (JS sort is stable).
List<Json> footerSorted(dynamic list) {
  final rows = asJsonList(list);
  final indexed = [for (var i = 0; i < rows.length; i++) (i, rows[i])];
  indexed.sort((a, b) {
    final c = numOr(a.$2, const ['order']).compareTo(numOr(b.$2, const ['order']));
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final r in indexed) r.$2];
}

/// Google Maps link of an office: a direct http(s) URL as is, otherwise a
/// maps search for the query.
String footerMapsUrl(String query) => query.startsWith('http://') || query.startsWith('https://')
    ? query
    : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}';

/// Text of a JS string value (`e.x || ''`): untrimmed, '' when missing.
String _raw(Json m, String key) {
  final v = m[key];
  if (v == null) return '';
  return v is String ? v : v.toString();
}

/// Sort-order number shown in the tables (`order ?? 0`).
num _order(Json m) => numOr(m, const ['order']);

/// `order ?? 0` for the edit forms (null when the stored order is missing).
num? _orderOrNull(Json m) => m['order'] == null ? null : numOrNull(m, const ['order']);

class FooterQuickLink {
  FooterQuickLink(this.raw);
  final Json raw;
  String get id => idOf(raw['_id'] ?? raw['id']);
  String get label => _raw(raw, 'label');
  String get url => _raw(raw, 'url');
  bool get openInNewTab => _truthy(raw['openInNewTab']);
  bool get isActive => raw['isActive'] != false;
  num get order => _order(raw);
  num get formOrder => _orderOrNull(raw) ?? 0;
}

class FooterOffice {
  FooterOffice(this.raw);
  final Json raw;
  String get id => idOf(raw['_id'] ?? raw['id']);
  String get label => _raw(raw, 'label');
  String get address => _raw(raw, 'address');
  String get query => _raw(raw, 'query');
  bool get isHeadOffice => _truthy(raw['isHeadOffice']);
  bool get isActive => raw['isActive'] != false;
  num get order => _order(raw);
  num get formOrder => _orderOrNull(raw) ?? 0;

  /// The edit form's maps field: `query || address || ''`.
  String get formQuery => query.isNotEmpty ? query : address;

  /// Live-preview link: `query || address`, as a maps URL.
  String get previewMapsUrl => footerMapsUrl(query.isNotEmpty ? query : address);
}

class FooterSocial {
  FooterSocial(this.raw);
  final Json raw;
  String get id => idOf(raw['_id'] ?? raw['id']);

  /// Stored platform; the edit form falls back to `instagram`.
  String get platform => _raw(raw, 'platform');
  String get formPlatform => platform.isEmpty ? 'instagram' : platform;
  String get label => _raw(raw, 'label');
  String get url => _raw(raw, 'url');
  bool get isActive => raw['isActive'] != false;
  num get order => _order(raw);
  num get formOrder => _orderOrNull(raw) ?? 0;

  /// The preview's round icon text: first two letters of the platform.
  String get initials => (platform.length > 2 ? platform.substring(0, 2) : platform).toUpperCase();
}

bool _truthy(dynamic v) => v != null && v != false && v != 0 && v != '';

/// The footer singleton (GET /footer).
class FooterData {
  FooterData(this.raw);
  final Json raw;

  Json get _brand => asJson(raw['brand']);
  Json get _truck => asJson(raw['truckGraphic']);
  Json get _bar => asJson(raw['bottomBar']);

  // Form values, with the web's `x || default` fallbacks.
  String get companyName => _or(_brand, 'companyName', kFooterDefaultCompany);
  String get tagline => _raw(_brand, 'tagline');
  String get copyrightText => _or(_brand, 'copyrightText', kFooterDefaultCopyright);
  String get logoUrl => _raw(_brand, 'logoUrl');

  /// `truckGraphic.isEnabled ?? true`.
  bool get truckEnabled => _truck['isEnabled'] != false;
  String get truckImageUrl => _raw(_truck, 'imageUrl');
  String get truckAltText => _or(_truck, 'altText', kFooterDefaultTruckAlt);

  /// `bottomBar.isEnabled ?? true`.
  bool get bottomBarEnabled => _bar['isEnabled'] != false;
  String get gstin => _or(_bar, 'gstin', kFooterDefaultGstin);
  String get extraText => _raw(_bar, 'extraText');

  String get updatedAt => str(raw, const ['updatedAt']);

  List<FooterQuickLink> get quickLinks => footerSorted(raw['quickLinks']).map(FooterQuickLink.new).toList();
  List<FooterOffice> get officeLocations => footerSorted(raw['officeLocations']).map(FooterOffice.new).toList();
  List<FooterSocial> get socialLinks => footerSorted(raw['socialLinks']).map(FooterSocial.new).toList();

  /// Live preview copyright line: the stored text with the first `{year}`
  /// replaced, or `© <year> <company>. All rights reserved.`.
  String previewCopyright(int year) {
    final text = _raw(_brand, 'copyrightText');
    if (text.isNotEmpty) return text.replaceFirst('{year}', '$year');
    return '© $year ${_or(_brand, 'companyName', kFooterDefaultCompany)}. All rights reserved.';
  }

  /// Live preview bottom bar: GSTIN plus ` • <extra text>` when set.
  String get previewBottomBar {
    final extra = extraText;
    return '$gstin${extra.isNotEmpty ? ' • $extra' : ''}';
  }

  static String _or(Json m, String key, String fallback) {
    final v = _raw(m, key);
    return v.isEmpty ? fallback : v;
  }
}

/// Quick link body of the web's Add / Edit Quick Link modal.
Json footerQuickLinkBody({
  required String label,
  required String url,
  required num? order,
  required bool openInNewTab,
  required bool isActive,
}) => {'label': label, 'url': url, 'order': order, 'openInNewTab': openInNewTab, 'isActive': isActive};

/// Office body of the web's modal: a blank maps query falls back to the address.
Json footerOfficeBody({
  required String label,
  required String address,
  required String query,
  required num? order,
  required bool isHeadOffice,
  required bool isActive,
}) => {
  'label': label,
  'address': address,
  'query': query.isEmpty && address.isNotEmpty ? address : query,
  'order': order,
  'isHeadOffice': isHeadOffice,
  'isActive': isActive,
};

/// Social body of the web's modal: a blank label takes the platform's label.
Json footerSocialBody({
  required String platform,
  required String label,
  required String url,
  required num? order,
  required bool isActive,
}) => {
  'platform': platform,
  'label': label.isEmpty ? (footerPlatforms[platform] ?? platform) : label,
  'url': url,
  'order': order,
  'isActive': isActive,
};

/// The table switch's body: the whole row with the new `isActive`.
Json footerToggleBody(Json row, bool active) => {...row, 'isActive': active};

class FooterRepository {
  FooterRepository(this.api);
  final ApiClient api;

  Future<FooterData> footer() async => FooterData(objectFrom(await api.get('/footer'), const ['footer']));

  /// PUT /footer (multipart): `brand` JSON + optional `logo` file. Like the web,
  /// `logoUrl` is only sent (empty) when a new logo replaces the stored one.
  Future<void> updateBrand({
    required String companyName,
    required String tagline,
    required String copyrightText,
    PickedUpload? logo,
  }) async {
    final form = await buildFormData(
      {
        'brand': {
          'companyName': companyName,
          'tagline': tagline,
          'copyrightText': copyrightText,
          if (logo != null) 'logoUrl': '',
        },
      },
      files: {
        if (logo != null) 'logo': [logo],
      },
    );
    await api.put('/footer', body: form);
  }

  /// PUT /footer (multipart): `truckGraphic` + `bottomBar` JSON and an
  /// optional `truckImage` file (`imageUrl` is sent empty only with a new file).
  Future<void> updateGraphicAndBar({
    required bool truckEnabled,
    required String truckAltText,
    PickedUpload? truckImage,
    required bool bottomBarEnabled,
    required String gstin,
    required String extraText,
  }) async {
    final form = await buildFormData(
      {
        'truckGraphic': {'isEnabled': truckEnabled, 'altText': truckAltText, if (truckImage != null) 'imageUrl': ''},
        'bottomBar': {'isEnabled': bottomBarEnabled, 'gstin': gstin, 'extraText': extraText},
      },
      files: {
        if (truckImage != null) 'truckImage': [truckImage],
      },
    );
    await api.put('/footer', body: form);
  }

  // ── Quick links ──
  Future<void> saveQuickLink(String? id, Json body) => id == null || id.isEmpty
      ? api.post('/footer/quick-links', body: body)
      : api.put('/footer/quick-links/$id', body: body);
  Future<void> deleteQuickLink(String id) => api.delete('/footer/quick-links/$id');

  // ── Office locations ──
  Future<void> saveOfficeLocation(String? id, Json body) => id == null || id.isEmpty
      ? api.post('/footer/office-locations', body: body)
      : api.put('/footer/office-locations/$id', body: body);
  Future<void> deleteOfficeLocation(String id) => api.delete('/footer/office-locations/$id');

  // ── Social links ──
  Future<void> saveSocialLink(String? id, Json body) => id == null || id.isEmpty
      ? api.post('/footer/social-links', body: body)
      : api.put('/footer/social-links/$id', body: body);
  Future<void> deleteSocialLink(String id) => api.delete('/footer/social-links/$id');

  /// POST /footer/reset — restores the default footer.
  Future<void> reset() => api.post('/footer/reset');
}
