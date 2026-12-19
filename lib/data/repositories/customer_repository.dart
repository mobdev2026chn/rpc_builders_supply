import '../../core/network/api_client.dart';
import '../../core/utils/json.dart';
import '../../state/quote_cart.dart';
import '../models/order.dart';

class HeroBanner {
  HeroBanner(this.raw);
  final Json raw;

  String? get image => str(raw, const ['heroBannerImage', 'image']).isEmpty
      ? null
      : str(raw, const ['heroBannerImage', 'image']);
  String get eyebrow => str(raw, const ['EyebrowLabel', 'eyebrow']);
  String get title => str(raw, const ['title']);
  String get subtitle => str(raw, const ['subtitle']);
  String get buttonLabel => str(raw, const ['buttonLabel']);
  String get buttonLink => str(raw, const ['buttonLink', 'ctaHref', 'link']);

  /// "Brand(Orange)" → the orange ("safety") theme; anything else is blue.
  bool get isSafety => str(raw, const ['Theme', 'theme']).toLowerCase().contains('orange');
}

class Review {
  Review(this.raw);
  final Json raw;

  String get name => str(raw, const ['customerName', 'name'], 'Customer');
  String get text => str(raw, const ['reviewText', 'quote']);
  num get rating => numOr(raw, const ['rating'], 5);
  String get role => str(raw, const ['roleorlocation', 'role', 'location']);
}

class VideoTestimonial {
  VideoTestimonial(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['customerName', 'name'], 'Customer');
  String get role => str(raw, const ['roleorlocation', 'role', 'location'], 'Builder / Contractor');
  String get quote => str(raw, const ['quote', 'reviewText', 'description']);
  String get videoUrl => str(raw, const ['videoUrl', 'testimonialVideo', 'video']);
}

/// Customer-facing endpoints (website side).
class CustomerRepository {
  CustomerRepository(this._api);

  final ApiClient _api;

  Future<List<HeroBanner>> heroBanners() async {
    final list = listFrom(await _api.get('/hero-banners')).map(HeroBanner.new).toList();
    return list.where((b) => b.image != null).toList();
  }

  Future<List<Review>> reviews() async {
    final list = listFrom(await _api.get('/reviews')).map(Review.new).toList();
    return list.where((r) => r.text.isNotEmpty).toList();
  }

  Future<List<VideoTestimonial>> videoTestimonials() async {
    final list = listFrom(await _api.get('/testimonial-videos')).map(VideoTestimonial.new).toList();
    final seen = <String>{};
    return [
      for (final v in list)
        if (v.videoUrl.isNotEmpty && (v.id.isEmpty || seen.add(v.id))) v,
    ];
  }

  /// POST /quest-number — callback request from Home.jsx FAQ/Newsletter card.
  Future<void> submitQuestNumber(String mobile) => _api.post('/quest-number', body: {
        'name': 'Newsletter Subscriber',
        'phone': mobile,
        'mobileNumber': mobile,
        'email': '',
        'requirement': 'Newsletter / Callback Request',
        'quantity': '',
        'message': 'User requested a callback via the FAQ newsletter form on the home page.',
        'status': 'new',
        'source': 'home_faq_newsletter',
      });

  /// GET /orders/my-orders → `{orders: [...]}` newest first.
  Future<List<Order>> myOrders() async {
    final res = await _api.get('/orders/my-orders');
    final list = listFrom(res, const ['orders']).map(Order.new).toList();
    list.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return list;
  }

  /// PATCH /orders/:id/cancel — only allowed while the order is pending.
  /// (The backend validator keeps `cancelReason` while the controller reads
  /// `reason`; both are sent.)
  Future<void> cancelOrder(String id, {required String reason, required String cancelledBy}) =>
      _api.patch('/orders/$id/cancel', body: {
        'reason': reason,
        'cancelReason': reason,
        'cancelledBy': cancelledBy,
      });

  /// PATCH /orders/:id/rate — ratings are 1–5.
  Future<void> rateOrder(
    String id, {
    required int productQuality,
    required int deliveryTime,
    required int overall,
    required String comment,
    required String customerName,
  }) =>
      _api.patch('/orders/$id/rate', body: {
        'productQuality': productQuality,
        'deliveryTime': deliveryTime,
        'overall': overall,
        'comment': comment,
        'customerName': customerName,
        'isComplaint': false,
      });

  /// POST /rfqs — submits the quote cart. Returns the RFQ number
  /// (`RFQ-<year>-<seq>`). Staff later accept it into sales orders.
  Future<String> submitRfq({
    required List<CartItem> items,
    required String customerName,
    required String phone,
    required String email,
    required String district,
    required String deliveryAddress,
    required String pincode,
    required String notes,
    required num subtotal,
  }) async {
    final res = asJson(await _api.post('/rfqs', body: {
      'customerName': customerName,
      'phone': phone,
      'email': email,
      'location': district,
      'district': district,
      'deliveryDistrict': district,
      'deliveryAddress': deliveryAddress,
      if (pincode.isNotEmpty) 'deliveryPincode': pincode,
      'notes': notes,
      'paymentMode': 'Pending',
      'paymentStatus': 'Pending',
      'quotationType': 'single',
      'subtotal': subtotal,
      'items': [
        for (final i in items)
          {
            'productId': i.productId,
            'name': i.name,
            'price': i.price,
            'quantity': i.quantity,
            'unit': i.unit,
            'specs': i.selection.entries.map((e) => '${e.key}: ${e.value}').join(' | '),
            'quoteSpecs': i.selection,
            if (i.image != null) 'image': i.image,
            if (i.category.isNotEmpty) 'category': i.category,
          },
      ],
    }));
    return str(asJson(res['rfq']), const ['rfqNumber'], 'your request');
  }

  /// Bulk quotation (BulkQuotationModal on the website): selected product +
  /// variant/grade/type rate or custom requirement with `quotationType: "bulk"`.
  Future<String> submitBulkRfq({
    required String customerName,
    required String phone,
    required String email,
    required String district,
    required String deliveryAddress,
    required String category,
    String? subCategory,
    String? productId,
    required String requirement,
    String? specs,
    required num quantity,
    required String unit,
    num price = 0,
    num? subtotal,
    required String notes,
  }) async {
    final cleanNotes = notes.trim();
    final calcSubtotal = subtotal ?? (price * quantity);
    final res = asJson(await _api.post('/rfqs', body: {
      'customerName': customerName,
      'phone': phone,
      'email': email,
      'location': district,
      'district': district,
      'deliveryDistrict': district,
      'deliveryAddress': deliveryAddress,
      'notes': cleanNotes.isEmpty ? '[Bulk Quotation Request]' : '[Bulk Quotation Request] $cleanNotes',
      'paymentMode': 'Pending',
      'paymentStatus': 'Pending',
      'quotationType': 'bulk',
      'subtotal': calcSubtotal,
      'items': [
        {
          'name': requirement,
          'category': category,
          if (subCategory != null && subCategory.isNotEmpty) 'subCategory': subCategory,
          if (productId != null && productId.isNotEmpty) 'productId': productId,
          'specs': (specs != null && specs.isNotEmpty) ? specs : requirement,
          'quantity': quantity,
          'unit': unit,
          'price': price,
        },
      ],
    }));
    return str(asJson(res['rfq']), const ['rfqNumber'], 'your request');
  }
}
