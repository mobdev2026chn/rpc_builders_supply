import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'inventory_models.dart';

/// /api/inventory endpoints (the web's inventoryApi) plus the unit / GST
/// masters the item form reads from /api/rfqs/masters and the company sales
/// products it can source an item from.
class InventoryRepository {
  InventoryRepository(this.api);
  final ApiClient api;

  /// The provided repository (tests) or one built on the app's [ApiClient].
  static InventoryRepository of(BuildContext context) =>
      context.read<InventoryRepository?>() ?? InventoryRepository(context.read<ApiClient>());

  // ── Items ──────────────────────────────────────────────────────────────────

  Future<List<StockItem>> items() async =>
      listFrom(await api.get('/inventory'), const ['items']).map(StockItem.new).toList();

  Future<InventoryStats> stats() async =>
      InventoryStats.fromJson(objectFrom(await api.get('/inventory/stats'), const ['stats']));

  Future<StockItem> item(String id) async =>
      StockItem(objectFrom(await api.get('/inventory/$id'), const ['item']));

  /// POST /inventory or PUT /inventory/:id as multipart (field `image`), like
  /// the web `saveInventory` mutation.
  Future<StockItem> saveItem(Json fields, {String? id, PickedUpload? image}) async {
    final form = await buildFormData(
      fields,
      files: {
        if (image != null) 'image': [image],
      },
    );
    final res = id == null || id.isEmpty
        ? await api.post('/inventory', body: form)
        : await api.put('/inventory/$id', body: form);
    return StockItem(objectFrom(res, const ['item']));
  }

  Future<void> setStatus(String id, String status) =>
      api.patch('/inventory/$id/status', body: {'status': status});

  Future<void> deleteItem(String id) => api.delete('/inventory/$id');

  // ── Movements ──────────────────────────────────────────────────────────────

  Future<List<StockMovement>> movements({String? inventoryId, String? movementType}) async {
    final res = await api.get(
      '/inventory/movements/all',
      query: {'inventoryId': inventoryId, 'movementType': movementType},
    );
    return listFrom(res, const ['movements']).map(StockMovement.new).toList();
  }

  Future<void> recordMovement(Json body) => api.post('/inventory/movements', body: body);

  Future<void> deleteMovement(String id) => api.delete('/inventory/movements/$id');

  // ── Masters ────────────────────────────────────────────────────────────────

  Future<List<InventoryCategory>> categories() async =>
      listFrom(await api.get('/inventory/masters/categories')).map(InventoryCategory.new).toList();

  Future<String> createCategory(String name) async => _savedName(
    await api.post('/inventory/masters/categories', body: {'name': name, 'description': ''}),
    name,
  );

  Future<void> addSubcategory(String categoryId, String name) =>
      api.post('/inventory/masters/subcategories', body: {'categoryId': categoryId, 'name': name});

  Future<List<String>> stockPoints() async => _names(await api.get('/inventory/masters/stock-points'));

  Future<String> createStockPoint(String name) async => _savedName(
    await api.post('/inventory/masters/stock-points', body: {'name': name, 'warehouseType': 'Main Yard'}),
    name,
  );

  Future<List<String>> brands() async => _names(await api.get('/inventory/masters/brands'));

  Future<String> createBrand(String name) async =>
      _savedName(await api.post('/inventory/masters/brands', body: {'name': name}), name);

  Future<List<String>> units() async => _names(await api.get('/rfqs/masters/uom'));

  Future<String> createUnit(String name) async =>
      _savedName(await api.post('/rfqs/masters/uom', body: {'name': name}), name);

  Future<List<(num, String)>> gstRates() async {
    final rows = listFrom(await api.get('/rfqs/masters/gst-rates'), const ['rates']);
    return [
      for (final g in rows)
        if (numOrNull(g, const ['rate']) != null)
          (numOrNull(g, const ['rate'])!, str(g, const ['label'], '${numOrNull(g, const ['rate'])}% GST')),
    ];
  }

  Future<void> createGstRate(num rate) =>
      api.post('/rfqs/masters/gst-rates', body: {'rate': rate, 'label': '$rate% GST'});

  // ── Company sales products (the item form's optional source) ─────────────

  /// GET /companies?limit=100 (the server scopes them to the user).
  Future<List<SourceCompany>> companies() async => listFrom(
    await api.get('/companies', query: {'limit': 100}),
    const ['companies'],
  ).map(SourceCompany.new).where((c) => c.id.isNotEmpty).toList();

  /// GET /companies/:id/products.
  Future<List<CompanyProduct>> companyProducts(String companyId) async => listFrom(
    await api.get('/companies/$companyId/products'),
    const ['products'],
  ).map(CompanyProduct.new).where((p) => p.id.isNotEmpty).toList();

  static List<String> _names(dynamic res) => {
    for (final r in listFrom(res))
      if (str(r, const ['name']).isNotEmpty) str(r, const ['name']),
  }.toList();

  static String _savedName(dynamic res, String fallback) => str(objectFrom(res), const ['name'], fallback);
}
