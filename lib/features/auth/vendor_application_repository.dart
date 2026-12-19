import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../core/network/api_client.dart';
import '../../core/utils/json.dart';
import '../../core/utils/uploads.dart';

/// The public endpoints behind the website's "Become a Vendor" page
/// (VendorRegistration.jsx). None of them needs a signed-in user.
class VendorApplicationRepository {
  VendorApplicationRepository(this._api);
  final ApiClient _api;

  /// The provided repository (tests inject a fake), else one over [ApiClient].
  static VendorApplicationRepository of(BuildContext context) {
    try {
      return Provider.of<VendorApplicationRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return VendorApplicationRepository(context.read<ApiClient>());
    }
  }

  /// GET /vendors/categories: active vendor categories, by name.
  Future<List<String>> vendorCategories() async =>
      _activeNames(listFrom(await _api.get('/vendors/categories'), const ['categories']), const ['name']);

  /// GET /vendors/types: active vendor types, by name.
  Future<List<String>> vendorTypes() async =>
      _activeNames(listFrom(await _api.get('/vendors/types'), const ['types']), const ['vendorType', 'name']);

  /// GET /vendors/referrals: staff and agents a vendor can name as reference.
  Future<List<Json>> referrals() async => listFrom(await _api.get('/vendors/referrals'), const ['referrals']);

  /// GET /vendors/taluks: taluk names saved on the server, with their district.
  Future<List<Json>> taluks() async {
    final list = listFrom(await _api.get('/vendors/taluks'), const ['taluks']);
    return [
      for (final t in list)
        if (str(t, const ['name']).isNotEmpty) t,
    ];
  }

  /// GET /product-categories: active categories with their subcategories.
  Future<List<Json>> productCategories() async => [
    for (final c in listFrom(await _api.get('/product-categories')))
      if (c['isActive'] != false) c,
  ];

  /// POST /vendors/upload-document: stores one file and returns
  /// `{name, url, key, size, fileType, uploadedAt}`.
  Future<Json> upload(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'file': [file],
      },
    );
    final res = asJson(await _api.post('/vendors/upload-document', body: form));
    final data = res['data'] is Map ? asJson(res['data']) : res;
    final url = str(data, const ['url'], str(res, const ['url']));
    if (url.isEmpty) throw ApiException('The file could not be uploaded. Please try again.');
    return {
      'name': str(data, const ['name'], file.name),
      'url': url,
      'key': str(data, const ['key'], str(res, const ['key'])),
      'size': numOrNull(data, const ['size']) ?? await file.length(),
      'fileType': str(data, const ['fileType'], file.extension == 'pdf' ? 'pdf' : 'image'),
      'uploadedAt': str(data, const ['uploadedAt'], DateTime.now().toUtc().toIso8601String()),
    };
  }

  /// POST /vendors/register: sends the application as multipart form data,
  /// lists and objects as JSON text, exactly as the website does.
  Future<void> register(Json application) async {
    await _api.post('/vendors/register', body: await buildFormData(application));
  }

  static List<String> _activeNames(List<Json> list, List<String> keys) => [
    for (final e in list)
      if (e['status'] == null || e['status'] == 'active')
        if (str(e, keys).isNotEmpty) str(e, keys),
  ];
}
