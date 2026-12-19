import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/json.dart';

/// One line in the quote cart — same shape as the web's quoteCartSlice item.
class CartItem {
  CartItem({
    required this.id,
    required this.productId,
    required this.name,
    required this.price,
    required this.mrp,
    required this.unit,
    required this.quantity,
    this.image,
    this.category = '',
    this.subCategory = '',
    this.selection = const {},
    this.specs,
    this.specsSummary = '',
  });

  /// Unique line id: product id + selected options, so the same product with
  /// different Brand / Grade choices stays on separate lines.
  final String id;
  final String productId;
  final String name;
  final num price;
  final num mrp;
  final String unit;
  final String? image;
  final String category;
  final String subCategory;

  /// The web line's `quoteSpecs`: the quote options picked on the product page.
  final Map<String, String> selection;

  /// The web line's `specs`: the product's specifications (a calculator line
  /// adds its estimate). Sent with the RFQ, never shown in the cart. Null
  /// when the product has none.
  final Map<String, String>? specs;

  /// The web line's `specsSummary`: the "Quote Specs" text the cart shows
  /// (else the picked [selection]).
  final String specsSummary;
  int quantity;

  num get lineTotal => price * quantity;
  num get lineSavings => mrp > price ? (mrp - price) * quantity : 0;

  Json toJson() => {
        'id': id,
        'productId': productId,
        'name': name,
        'price': price,
        'mrp': mrp,
        'unit': unit,
        'image': image,
        'category': category,
        'subCategory': subCategory,
        'specs': selection,
        'productSpecs': specs,
        'specsSummary': specsSummary,
        'quantity': quantity,
      };

  static CartItem fromJson(Json j) => CartItem(
        id: str(j, const ['id']),
        productId: str(j, const ['productId', 'id']),
        name: str(j, const ['name']),
        price: numOr(j, const ['price']),
        mrp: numOr(j, const ['mrp', 'price']),
        unit: str(j, const ['unit'], 'unit'),
        image: str(j, const ['image']).isEmpty ? null : str(j, const ['image']),
        category: str(j, const ['category']),
        subCategory: str(j, const ['subCategory']),
        selection: asJson(j['specs']).map((k, v) => MapEntry(k, v.toString())),
        specs: j['productSpecs'] is Map ? asJson(j['productSpecs']).map((k, v) => MapEntry(k, v.toString())) : null,
        specsSummary: str(j, const ['specsSummary']),
        quantity: numOr(j, const ['quantity'], 1).toInt(),
      );
}

/// Client-side quote cart (the web keeps it in localStorage "quoteCart";
/// there is no cart API). Submitted as an RFQ via POST /rfqs.
class QuoteCart extends ChangeNotifier {
  static const _key = 'quoteCart';

  final List<CartItem> _items = [];

  List<CartItem> get items => List.unmodifiable(_items);
  int get count => _items.fold(0, (sum, i) => sum + i.quantity);
  int get lines => _items.length;
  bool get isEmpty => _items.isEmpty;
  num get subtotal => _items.fold<num>(0, (sum, i) => sum + i.lineTotal);
  num get savings => _items.fold<num>(0, (sum, i) => sum + i.lineSavings);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      _items
        ..clear()
        ..addAll(asJsonList(jsonDecode(raw)).map(CartItem.fromJson).where((i) => i.quantity > 0));
      notifyListeners();
    } catch (_) {}
  }

  /// Adds an item; an existing line with the same id just gains quantity.
  void add(CartItem item) {
    final existing = _items.where((i) => i.id == item.id).firstOrNull;
    if (existing != null) {
      existing.quantity += item.quantity;
    } else {
      _items.add(item);
    }
    _changed();
  }

  void setQuantity(String id, int quantity) {
    if (quantity <= 0) {
      _items.removeWhere((i) => i.id == id);
    } else {
      final item = _items.where((i) => i.id == id).firstOrNull;
      if (item == null) return;
      item.quantity = quantity;
    }
    _changed();
  }

  void remove(String id) {
    _items.removeWhere((i) => i.id == id);
    _changed();
  }

  void clear() {
    _items.clear();
    _changed();
  }

  void _changed() {
    notifyListeners();
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setString(_key, jsonEncode(_items.map((i) => i.toJson()).toList())),
    );
  }
}
