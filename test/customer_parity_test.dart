import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/models/catalog.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/data/repositories/catalog_repository.dart';
import 'package:rpc_builders_supply/data/repositories/customer_repository.dart';
import 'package:rpc_builders_supply/features/customer/calculator/material_calc_logic.dart';
import 'package:rpc_builders_supply/features/customer/calculator/material_calc_screen.dart';
import 'package:rpc_builders_supply/features/customer/calculator/material_calculator_screen.dart';
import 'package:rpc_builders_supply/features/customer/cart/quote_logic.dart';
import 'package:rpc_builders_supply/features/customer/catalog/catalog_web.dart';
import 'package:rpc_builders_supply/features/customer/catalog/product_detail_screen.dart';
import 'package:rpc_builders_supply/features/customer/catalog/product_web.dart';
import 'package:rpc_builders_supply/features/customer/catalog/products_page.dart';
import 'package:rpc_builders_supply/features/customer/home/home_data.dart';
import 'package:rpc_builders_supply/features/customer/orders/customer_orders.dart';
import 'package:rpc_builders_supply/features/customer/orders/my_orders_screen.dart';
import 'package:rpc_builders_supply/features/customer/orders/order_detail_screen.dart';
import 'package:rpc_builders_supply/features/customer/profile/customer_profile_screen.dart';
import 'package:rpc_builders_supply/features/customer/widgets/web_format.dart';
import 'package:rpc_builders_supply/state/quote_cart.dart';
import 'package:rpc_builders_supply/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Parity of the customer app with the public website (live bundle ports).
void main() {
  group('orders (Rbe)', _ordersTests);
  group('product page (Fw)', _productTests);
  group('material calculator (HC / ow)', _calculatorTests);
  group('cart, RFQ, home, catalogue, profile', _quoteHomeCatalogProfileTests);

  test('cart lines keep the web\'s specs / specsSummary / quoteSpecs apart', () {
    CartItem line({Map<String, String> selection = const {}, Map<String, String>? specs, String summary = ''}) =>
        CartItem(
          id: 'p1',
          productId: 'p1',
          name: 'OPC Cement',
          price: 400,
          mrp: 450,
          unit: 'Bag',
          quantity: 1,
          selection: selection,
          specs: specs,
          specsSummary: summary,
        );

    // Listing quick-add: only `specs`, so no "Quote Specs" line, but the RFQ sends them.
    final listing = line(specs: {'Grade': '53', 'Brand': 'Ramco'});
    expect(quoteSpecsText(listing), '');
    expect(rfqItemSpecs(listing), 'Grade: 53 | Brand: Ramco');
    expect(rfqItemQuoteSpecs(listing), {'Grade': '53', 'Brand': 'Ramco'});

    // Product page: the summary shows; the RFQ sends the product specs.
    final detail = line(selection: {'Pack': '25 kg'}, specs: {'Grade': '53'}, summary: 'Pack: 25 kg');
    expect(quoteSpecsText(detail), 'Pack: 25 kg');
    expect(rfqItemSpecs(detail), 'Grade: 53');
    expect(rfqItemQuoteSpecs(detail), {'Grade': '53'});

    // No specs object: the RFQ falls back to the summary and the picked options.
    final bare = line(selection: {'Pack': '25 kg', 'Colour': ''}, summary: 'Pack: 25 kg');
    expect(rfqItemSpecs(bare), 'Pack: 25 kg');
    expect(rfqItemQuoteSpecs(bare), {'Pack': '25 kg', 'Colour': ''});
    expect(quoteSpecsText(line(selection: {'Pack': '25 kg', 'Colour': ''})), 'Pack: 25 kg');

    // Persisted and restored unchanged.
    final restored = CartItem.fromJson(detail.toJson());
    expect(restored.specs, {'Grade': '53'});
    expect(restored.specsSummary, 'Pack: 25 kg');
    expect(restored.selection, {'Pack': '25 kg'});
    expect(CartItem.fromJson(listing.toJson()).selection, isEmpty);
  });
}

// ── orders ────────────────────────────────────────────────────────────

class _FakeCustomerRepo extends CustomerRepository {
  _FakeCustomerRepo(this.orders) : super(ApiClient());
  final List<Order> orders;

  @override
  Future<List<Order>> myOrders() async => orders;
}

/// My Orders (website `/my-orders`, component `Rbe`): amounts, statuses and
/// tabs computed as the live site does.
void _ordersTests() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('order amounts', () {
    test('an item\'s price follows the web: price > 0, else negotiated || vendor || target', () {
      num price(Map<String, dynamic> m) => OrderItem(m).price;
      expect(price({'price': 120, 'negotiatedPrice': 100}), 120);
      expect(price({'price': 0, 'negotiatedPrice': 100, 'vendorPrice': 90}), 100);
      expect(price({'negotiatedPrice': 0, 'vendorPrice': 90, 'targetPrice': 80}), 90);
      expect(price({'targetPrice': 80}), 80);
      expect(price({}), 0);
      expect(OrderItem({}).gstPercent, 18);
    });

    test('items drive the totals: GST 18% by default, quantity parsed like parseFloat', () {
      final o = CustomerOrderView(Order({
        'items': [
          {'quantity': '10 bags', 'price': 400}, // 4000 + 720 GST
          {'quantity': 2, 'price': 0, 'negotiatedPrice': 1000, 'gstPercent': 5}, // 2000 + 100
          {'quantity': 0, 'price': 50, 'itemTotal': 99}, // qty 0 → 1; itemTotal wins
        ],
        'totalAmount': 1, // ignored when an item is priced
        'paidAmount': 1000,
      }));
      expect(o.subtotal, 6050);
      expect(o.totalGst, 720 + 100 + 9);
      expect(o.total, 4720 + 2100 + 99);
      expect(o.paid, 1000);
      expect(o.balance, 6919 - 1000);
      expect(o.payStatus, 'partial');
    });

    test('unpriced orders fall back to totalAmount || sellingPrice; paid from payments', () {
      final o = CustomerOrderView(Order({
        'items': [
          {'name': 'Cement', 'quantity': 5},
        ],
        'totalAmount': 0,
        'sellingPrice': 5000,
        'payments': [
          {'amount': 2000},
          {'amount': '3000'},
        ],
      }));
      expect(o.total, 5000);
      expect(o.paid, 5000);
      expect(o.balance, 0);
      expect(o.payStatus, 'paid');
    });

    test('balanceAmount from the server wins; paymentStatus "paid" only counts when nothing is known', () {
      final a = CustomerOrderView(Order({'totalAmount': 900, 'advanceAmount': 100, 'balanceAmount': 50}));
      expect(a.paid, 100);
      expect(a.balance, 50);
      expect(a.payStatus, 'partial');
      final b = CustomerOrderView(Order({'paymentStatus': 'Paid'}));
      expect(b.payStatus, 'paid');
      final c = CustomerOrderView(Order({'totalAmount': 900}));
      expect(c.payStatus, 'pending');
      expect(c.balance, 900);
    });

    test('payment mode labels (oT)', () {
      expect(webPaymentMode('cash'), 'Cash');
      expect(webPaymentMode('UPI'), 'UPI');
      expect(webPaymentMode('check'), 'Cheque');
      expect(webPaymentMode(''), 'Online Payment');
      expect(webPaymentMode('gpay'), 'Online Payment');
      expect(webPaymentMode('neft', 'credit'), 'Credit');
      expect(webPaymentMode('net banking'), 'Net Banking');
      final o = CustomerOrderView(Order({
        'payments': [
          {'paymentMode': 'cash', 'amount': 10},
        ],
      }));
      expect(o.paymentMode, 'Cash');
    });

    test('payment history rows: entries, or one row built from the order', () {
      final withEntries = CustomerOrderView(Order({
        'paymentMode': 'upi',
        'payments': [
          {'amount': 500, 'paymentDate': '2026-03-05T10:00:00Z', 'billImage': 'https://x/r.png'},
          {'amount': 200, 'paymentMode': 'cash', 'collectedBy': 'Ravi'},
        ],
      }));
      final rows = withEntries.paymentRows;
      expect(rows.length, 2);
      expect(rows[0].mode, 'UPI');
      expect(rows[0].collectedBy, 'Sivasai');
      expect(rows[0].receipt, 'https://x/r.png');
      expect(rows[1].mode, 'Cash');
      expect(rows[1].collectedBy, 'Ravi');
      expect(withEntries.paymentHistoryCount, 2);
      expect(withEntries.receipt, 'https://x/r.png');

      final fallback = CustomerOrderView(Order({'totalAmount': 900, 'paidAmount': 300}));
      expect(fallback.paymentHistoryCount, 1);
      expect(fallback.paymentRows.single.collectedBy, 'RPC Accounts');
      expect(fallback.paymentRows.single.amount, 300);
      expect(CustomerOrderView(Order({'totalAmount': 900})).paymentRows, isEmpty);
    });
  });

  group('statuses', () {
    test('badge config is looked up by the exact status string', () {
      expect(orderStatusConfig('pending').label, 'Pending Confirmation');
      expect(orderStatusConfig('').label, 'Pending Confirmation');
      expect(orderStatusConfig('Moved to Dispatch').label, 'Moved to Dispatch');
      expect(orderStatusConfig('move to dispatch').tone, Tone.purple);
      expect(orderStatusConfig('Delivery').label, 'Delivered');
      expect(orderStatusConfig('Cancelled').desc, 'Order was cancelled');
      // Not in the website's map → its Pending fallback.
      expect(orderStatusConfig('Despatch the Order').label, 'Pending Confirmation');
    });

    test('progress stage (lT / cT)', () {
      expect(orderProgressIndex('Pending'), 0);
      expect(orderProgressIndex('Despatch the Order'), 2);
      expect(orderProgressIndex('moved to dispatch'), 2);
      expect(orderProgressIndex('Delivery'), 5);
      expect(orderProgressIndex('weird'), -1);
      expect(orderStageText('Dispatched'), 'Stage 4 of 6: Dispatched');
      expect(orderStageText('weird'), 'Stage 1 of 6: Pending Confirmation');
      expect(orderStepState(1, 'dispatched'), OrderStepState.done);
      expect(orderStepState(3, 'dispatched'), OrderStepState.current);
      expect(orderStepState(4, 'dispatched'), OrderStepState.upcoming);
      expect(orderStepState(5, 'delivered'), OrderStepState.done);
      expect(orderProgressFraction('out for delivery'), 0.8);
    });

    test('Current vs Past tabs', () {
      final split = splitOrders([
        Order({'_id': '1', 'status': 'Pending'}),
        Order({'_id': '2', 'status': 'Delivered'}),
        Order({'_id': '3', 'status': 'Delivery'}),
        Order({'_id': '4', 'status': 'Cancelled'}),
        Order({'_id': '5', 'status': 'Out for Delivery'}),
      ]);
      expect(split.current.map((o) => o.id), ['1', '5']);
      expect(split.past.map((o) => o.id), ['2', '3', '4']);
      expect(isPendingStatus(' Pending '), isTrue);
      expect(isDeliveredStatus('Delivery'), isTrue);
    });

    test('dates', () {
      expect(webShortDate(DateTime(2026, 1, 5)), '5/1/2026');
      expect(webOrderDate(DateTime(2026, 1, 5)), '05 Jan 2026');
      expect(webOrderDate(null), '—');
      expect(webDayMonth(DateTime(2026, 12, 14)), '14 Dec');
    });
  });

  group('rating', () {
    final order = CustomerOrderView(Order({
      '_id': 'o1',
      'soNumber': 'SO-2026-000123',
      'deliveryVendor': 'Sri Murugan Traders',
      'items': [
        {'productName': 'OPC Cement'},
        {'name': 'TMT 12mm'},
      ],
    }));
    const review = OrderReview(
      overall: 4,
      productQuality: 5,
      deliveryService: 3,
      behaviour: 2,
      comment: 'Good',
      isComplaint: false,
      complaintType: defaultComplaintType,
      complaintText: 'ignored',
    );

    test('PATCH /orders/:id/rate body', () {
      expect(rateOrderBody(review, 'Kumar'), {
        'productQuality': 5,
        'deliveryTime': 3,
        'overall': 4,
        'comment': 'Good',
        'customerName': 'Kumar',
        'isComplaint': false,
        'complaintText': '',
        'complaintType': '',
      });
    });

    test('POST /vendors/:id/rate body and vendor lookup', () {
      final body = rateVendorBody(review, order, 'Kumar');
      expect(body['orderId'], 'SO-2026-000123');
      expect(body['productDetails'], 'OPC Cement, TMT 12mm');
      expect(body['ratings'], {'productQuality': 5, 'deliveryService': 3, 'behaviour': 2, 'overall': 4});
      final vendors = [
        {'_id': 'v1', 'companyName': 'Other'},
        {'_id': 'v2', 'companyName': ' sri murugan traders '},
      ];
      expect(findOrderVendor(vendors, order)?['_id'], 'v2');
      expect(overallRatingText(4), '★★★★☆ Very Good');
    });
  });

  testWidgets('My Orders shows tabs with counts and the web card data', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final repo = _FakeCustomerRepo([
      Order({
        '_id': 'a',
        'orderNumber': 'SO-2026-000201',
        'rfqNumber': 'RFQ-2026-0009',
        'status': 'Pending',
        'orderDate': '2026-03-05T06:00:00Z',
        'product': 'OPC 53 Grade Cement',
        'quantity': '100 Bags',
        'totalAmount': 42000,
        'paidAmount': 2000,
      }),
      Order({'_id': 'b', 'orderNumber': 'SO-2026-000150', 'status': 'Delivered', 'totalAmount': 1000}),
    ]);
    await tester.pumpWidget(
      Provider<CustomerRepository>.value(
        value: repo,
        child: MaterialApp(theme: AppTheme.customer(), home: const MyOrdersScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Current Orders (1)'), findsOneWidget);
    expect(find.text('Past Orders (1)'), findsOneWidget);
    expect(find.text('SO-2026-000201'), findsOneWidget);
    expect(find.text('RFQ: RFQ-2026-0009'), findsOneWidget);
    expect(find.text('Pending Confirmation'), findsOneWidget);
    expect(find.text('Payment: Partial'), findsOneWidget);
    expect(find.text('OPC 53 GRADE CEMENT'), findsOneWidget);
    expect(find.text('Qty: 100 Bags'), findsOneWidget);
    expect(find.text('₹42,000'), findsOneWidget);
    expect(find.text('₹40,000'), findsOneWidget);
    expect(find.text('Order placed, awaiting RPC team verification'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order detail: actions, payment history and the review form', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final order = Order({
      '_id': 'a',
      'soNumber': 'SO-2026-000201',
      'status': 'Delivered',
      'product': 'TMT Bars',
      'deliveryVendor': 'Sri Murugan Traders',
      'deliveryPersonName': 'Mani',
      'deliveryPersonPhone': '9876543210',
      'totalAmount': 1000,
      'paymentMode': 'cash',
      'payments': [
        {'amount': 1000, 'paymentDate': '2026-03-05T06:00:00Z'},
      ],
    });
    await tester.pumpWidget(
      Provider<CustomerRepository>.value(
        value: _FakeCustomerRepo([order]),
        child: MaterialApp(theme: AppTheme.customer(), home: OrderDetailScreen(orderId: 'a', initial: order)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delivered • Standard No-Return Policy'), findsOneWidget);
    expect(find.text('Rate Vendor & Delivery'), findsOneWidget);
    expect(find.text('Cancel Order'), findsNothing);
    expect(find.text('Payment: Paid'), findsOneWidget);

    await tester.tap(find.text('Payment Status & Receipts'));
    await tester.pumpAndSettle();
    expect(find.text('Payment History (1)'), findsOneWidget);
    expect(find.text('Total Paid: ₹1,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rate & Review'));
    await tester.pumpAndSettle();
    expect(find.text('ORDER RATING & REVIEW'), findsOneWidget);
    expect(find.text('★★★★★ Excellent'), findsOneWidget);
    await tester.tap(find.text('I want to register a Complaint against this order / vendor'));
    await tester.pumpAndSettle();
    expect(find.text('FILE COMPLAINT & REVIEW'), findsOneWidget);
    expect(find.text('Submit Complaint & Review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

// ── product ────────────────────────────────────────────────────────────

/// Ports of the website's product page (`Fw`, /products/:id).
void _productTests() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('quote specification chips', () {
    test('object form keeps option lists; array values give no chips (as on the site)', () {
      final p = WebProduct({
        'quoteSpecifications': {
          'Size': {'options': ['8mm', '12mm'], 'value': '8mm, 12mm', 'rates': {}},
          'Finish': 'Matt, Gloss',
          'Ignored': ['a', 'b'],
          'Empty': '',
        },
      });
      final groups = p.quoteSpecGroups;
      expect(groups.map((g) => g.name), ['Size', 'Finish']);
      expect(groups.first.options, ['8mm', '12mm']);
      expect(groups[1].options, ['Matt', 'Gloss']);
      expect(p.defaultSelection, {'Size': '8mm', 'Finish': 'Matt'});
    });

    test('array form reads name/key with value or options', () {
      final p = WebProduct({
        'quoteSpecs': [
          {'name': 'Grade', 'options': ['OPC 43', 'OPC 53']},
          {'key': 'Brand', 'value': 'Ramco/Dalmia'},
        ],
      });
      expect(p.quoteSpecGroups.map((g) => '${g.name}=${g.options.join('|')}'), [
        'Grade=OPC 43|OPC 53',
        'Brand=Ramco|Dalmia',
      ]);
    });
  });

  group('pricing', () {
    test('a quote option rate wins and labels the active rate', () {
      final p = WebProduct({
        'originalRate': 400,
        'mrpRate': 450,
        'optionRates': {
          '_quoteOptionRates': {
            'Size': {
              '12mm': {'price': 520, 'mrp': 600},
            },
          },
        },
      });
      final rate = p.effectivePrice({'Size': '12mm'});
      expect(rate.price, 520);
      expect(rate.mrp, 600);
      expect(rate.label, 'Size: 12mm');
      final base = p.effectivePrice({'Size': '8mm'});
      expect(base.price, 400);
      expect(base.mrp, 450);
      expect(base.label, isNull);
    });

    test('quoteSpecifications rates and spec::option keys are used', () {
      final p = WebProduct({
        'price': 100,
        'quoteSpecifications': {
          'Size': {
            'options': ['A', 'B'],
            'rates': {
              'A': {'price': 150},
            },
          },
        },
        'optionRates': {'Size::B': 170, 'Size::B::mrp': 200},
      });
      expect(p.effectivePrice({'Size': 'A'}).price, 150);
      expect(p.effectivePrice({'Size': 'A'}).mrp, 150);
      final b = p.effectivePrice({'Size': 'B'});
      expect([b.price, b.mrp], [170, 200]);
    });

    test('brand + grade picked in the chips use the combination rate', () {
      final p = WebProduct({
        'originalRate': 380,
        'optionRates': {
          'UltraTech::OPC 53': {'price': 420, 'mrp': 450, 'images': ['u53.jpg']},
          '_deletedCombinations': ['ramco::opc 53'],
        },
      });
      final rate = p.effectivePrice({'Brand': 'UltraTech', 'Grade': 'OPC 53'});
      expect([rate.price, rate.mrp, rate.label], [420, 450, 'UltraTech + OPC 53']);
      expect(p.comboRate('Ramco', 'OPC 53'), isNull);
      expect(p.effectivePrice({'Brand': 'Ramco', 'Grade': 'OPC 53'}).price, 380);
      expect(p.gallery(combo: p.comboRate('UltraTech', 'OPC 53')).first.src, 'u53.jpg');
    });

    test('GST is added only to tax-exclusive rates with a GST percentage', () {
      expect(WebProduct({'isTaxInclusive': false, 'gstPercentage': 18}).displayPrice(500), 590);
      expect(WebProduct({'isTaxInclusive': false}).displayPrice(500), 500);
      expect(WebProduct({'gstPercentage': 18}).displayPrice(500), 500);
      expect(WebProduct({'isTaxInclusive': null, 'gstPercentage': '18'}).displayPrice(100), 118);
      final p = WebProduct({'isTaxInclusive': false, 'gstPercentage': 18.0, 'cgstPercentage': 9, 'sgstPercentage': 9});
      expect(p.gstNote, 'Base Rate (GST 18% Included Above)');
      expect(p.gstSplit, 'GST 18% (CGST 9% + SGST 9%)');
      expect(WebProduct({'gstPercentage': 5}).gstNote, 'Inclusive of all taxes');
    });

    test('discount badge falls back to offerPercentage', () {
      final p = WebProduct({'offerPercentage': 7});
      expect(p.discountPercent(const WebPrice(900, 1000, null)), 10);
      expect(p.discountPercent(const WebPrice(900, 900, null)), 7);
      expect(WebProduct({}).discountPercent(const WebPrice(900, 0, null)), isNull);
    });
  });

  group('stock, cart line and specs', () {
    test('quantity cap follows stockQuantity', () {
      expect(WebProduct({'stock': 5}).maxQuantity, 5);
      expect(WebProduct({}).maxQuantity, 999999);
      expect(WebProduct({}).inStock, isTrue);
      expect(WebProduct({}).stockQuantity, isNull);
      final out = WebProduct({'stockQuantity': 0});
      expect([out.inStock, out.maxQuantity], [false, 999999]);
    });

    test('cart line id and quote specs match the site', () {
      final p = WebProduct({
        '_id': 'p1',
        'specificationFields': [
          {'name': 'Weight', 'value': '50 kg'},
          {'name': 'Type', 'value': ''},
          {'name': 'Grade', 'value': '', 'options': ['43', '53']},
        ],
      });
      expect(p.cartLineId({}), 'p1::combo_std::quote_std::img_0::std::std');
      expect(
        p.cartLineId({'Size': '12mm', 'Finish': ''}, rateLabel: 'Size: 12mm', imageIndex: 2),
        'p1::combo_Size: 12mm::quote_Size_12mm::img_2::std::std',
      );
      expect(p.specRows.map((e) => '${e.key}=${e.value}'), ['Weight=50 kg', 'Type=', 'Grade=43, 53']);
      expect(p.cartSpecs({}), {'Weight': '50 kg', 'Type': '', 'Grade': '43, 53'});
      expect(p.cartSpecs({'Size': '12mm'}), {'Size': '12mm'});
    });

    test('gallery prefers productImages over images and falls back to the category picture', () {
      final p = WebProduct({
        'productImages': [
          {'url': 'a.jpg', 'name': 'Front'},
          {'url': 'b.jpg'},
        ],
        'images': ['c.jpg'],
        'image': 'a.jpg',
      });
      expect(p.gallery().map((g) => '${g.view}:${g.src}'), ['Front:a.jpg', 'View 2:b.jpg']);
      final bare = WebProduct({'productCategory': 'Cement'});
      expect(bare.gallery(categoryImage: 'cat.png').single.view, 'Cement Image');
      expect(bare.gallery(), isEmpty);
      expect(
        categoryImageFor('Steel & Rebar', [
          {'name': 'Steel Rebar', 'categoryImage': {'url': 's.png'}},
        ]),
        's.png',
      );
    });
  });

  group('documents, reviews, FAQ, recommended', () {
    test('brochure and test report titles', () {
      final p = WebProduct({
        'productName': 'TMT Bar',
        'brochureImage': {'url': 'b.pdf'},
        'testReport': 't.pdf',
      });
      final docs = p.documents(null, null);
      expect(docs.map((d) => '${d.title}|${d.caption}'), [
        'TMT Bar Official Brochure|Official Brochure',
        'TMT Bar Technical Test Report|Technical Sheet',
      ]);
      const combo = WebComboRate(price: 1, brochure: 'cb.pdf');
      expect(p.brochureUrl(combo), 'cb.pdf');
      expect(p.brochureTitle(combo, 'Tata + Fe 550'), 'TMT Bar (Tata + Fe 550) Brochure');
    });

    test('reviews linked to the product, with the site defaults', () {
      final p = WebProduct({'_id': 'p1'});
      final reviews = p.reviews([
        {'productId': 'p1', 'reviewText': 'Good'},
        {'product': {'_id': 'p1'}, 'comment': 'Fast', 'customerName': 'Ravi', 'rating': 4},
        {'productId': 'p2', 'reviewText': 'Other'},
        {'productId': 'p1'},
      ]);
      expect(reviews.map((r) => '${r.name}|${r.role}|${r.quote}|${r.rating}'), [
        'RPC Customer|Verified customer|Good|5',
        'Ravi|Verified customer|Fast|4',
      ]);
    });

    test('FAQ adds the GST question when GST is set', () {
      expect(WebProduct({'productName': 'Sand'}).faqs(hasDocuments: false).length, 3);
      final faqs = WebProduct({'gstPercentage': 18, 'isTaxInclusive': false}).faqs(hasDocuments: true);
      expect(faqs.length, 4);
      expect(faqs.last.value, startsWith('GST is added as applicable.'));
    });

    test('recommended products: same brand + grade, then category or brand, then the rest', () {
      Product prod(String id, String cat, String brand, String grade) =>
          Product({'_id': id, 'productCategory': cat, 'brand': brand, 'grade': grade});
      final self = WebProduct({'_id': 'me', 'productCategory': 'Cement', 'brand': 'Ramco', 'grade': '53'});
      final all = [
        prod('x', 'Steel', 'Tata', ''),
        prod('c', 'Cement', 'Dalmia', '43'),
        prod('me', 'Cement', 'Ramco', '53'),
        prod('b', 'Steel', 'Ramco', ''),
        prod('a', 'Cement', 'Ramco', '53'),
      ];
      expect(self.related(all).map((p) => p.id), ['a', 'c', 'b', 'x']);
      expect(WebProduct.relatedTitle('Ramco', '53'), 'Products matching Ramco • 53');
      expect(WebProduct.relatedTitle('Ramco', ''), 'More Products from Ramco');
      expect(WebProduct.relatedTitle('', ''), 'Related Products & Building Materials');
    });
  });

  testWidgets('product page shows the GST rate and adds the web cart line', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final product = Product({
      '_id': 'p1',
      'productName': 'OPC Cement',
      'productCategory': 'Cement',
      'originalRate': 400,
      'mrpRate': 450,
      'isTaxInclusive': false,
      'gstPercentage': 18,
      'unit': 'Bag',
      'stock': 20,
      'quoteSpecifications': {
        'Pack': {'options': ['50 kg', '25 kg']},
      },
      'optionRates': {
        '_quoteOptionRates': {
          'Pack': {
            '25 kg': {'price': 220},
          },
        },
      },
    });
    final api = _ProductFakeApi();
    final cart = QuoteCart();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          Provider<CatalogRepository>.value(value: _ProductFakeCatalog(api, product)),
          ChangeNotifierProvider<QuoteCart>.value(value: cart),
        ],
        child: MaterialApp(theme: AppTheme.customer(), home: const ProductDetailScreen(productId: 'p1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('₹472'), findsOneWidget);
    expect(find.text('(Base: ₹400 + 18% GST)'), findsOneWidget);
    expect(find.text('M.R.P: ₹450'), findsOneWidget);
    expect(find.text('In Stock (20 available)'), findsOneWidget);

    await tester.tap(find.text('25 kg'));
    await tester.pumpAndSettle();
    expect(find.text('₹260'), findsOneWidget);
    expect(find.text('Active Rate for Pack: 25 kg'), findsOneWidget);

    await tester.tap(find.text('Add to Quote Cart'));
    await tester.pump();
    expect(cart.items.single.id, 'p1::combo_Pack: 25 kg::quote_Pack_25 kg::img_0::std::std');
    expect(cart.items.single.price, 260);
    expect(cart.items.single.selection, {'Pack': '25 kg'});
    expect(find.text('Added 1 × OPC Cement to Quote Cart!'), findsOneWidget);
  });
}

class _ProductFakeApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => <dynamic>[];
}

class _ProductFakeCatalog extends CatalogRepository {
  _ProductFakeCatalog(super.api, this._product);
  final Product _product;

  @override
  Future<Product> product(String id) async => _product;

  @override
  Future<List<Product>> products({bool force = false}) async => [_product];

  @override
  Future<List<ProductCategory>> categories({bool force = false}) async => const [];
}

// ── calculator ────────────────────────────────────────────────────────────

/// Material Calculator (web `HC` + `ow`). Expected numbers were produced by
/// running the live bundle's formulas in Node with the same inputs.
CalcProduct product(String category, num price, String unit, [Map<String, dynamic> extra = const {}]) =>
    CalcProduct.fromRaw({
      '_id': 'p-$category-$unit',
      'productName': '$category product',
      'productCategory': category,
      'originalRate': price,
      'unit': unit,
      ...extra,
    });

CalcResult estimate(String category, num price, String unit, [CalcInputs? inputs]) =>
    computeEstimate(category, product(category, price, unit), inputs ?? CalcInputs());

class _CalcFakeCatalog extends CatalogRepository {
  _CalcFakeCatalog() : super(ApiClient());

  @override
  Future<List<ProductCategory>> categories({bool force = false}) async => [
    ProductCategory({'name': 'Cement'}),
    ProductCategory({'name': 'Bricks'}),
  ];

  @override
  Future<List<Product>> products({bool force = false}) async => [
    Product({
      '_id': 'c1',
      'productName': 'OPC 53 Grade',
      'productCategory': 'Cement',
      'subCategory': 'OPC',
      'originalRate': 380,
      'unit': 'Bag',
    }),
    Product({'_id': 'b1', 'productName': 'Chamber Brick', 'productCategory': 'Bricks', 'originalRate': 8}),
  ];
}

void _calculatorTests() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('category list (HC)', () {
    test('keeps catalogue categories that have products, with counts and descriptions', () {
      final cards = calculatorCategories(
        [
          {
            'name': 'Cement',
            'categoryImage': {'url': 'https://x/cement.jpg'},
          },
          {'Title': 'Steel & Rebar'},
          {'name': 'Paints'},
        ],
        [
          {'productCategory': 'Cement'},
          {'productCategory': 'White Cement'}, // loose match counts it too
          {
            'productCategory': 'Steel and Rebar',
            'images': ['https://x/tmt.jpg'],
          },
        ],
      );
      expect(cards.map((c) => c.name), ['Cement', 'Steel & Rebar']);
      expect(cards.map((c) => c.productCount), [2, 1]);
      expect(cards[0].image, 'https://x/cement.jpg');
      expect(cards[1].image, 'https://x/tmt.jpg');
      expect(calculatorDescription('Steel & Rebar'), 'Compute TMT steel weight using the D2/162 formula for your BOM.');
      expect(calculatorDescription('Tiles'), 'Calculate quantities for this category.');
    });

    test('falls back to product categories, then to the six defaults', () {
      expect(
        calculatorCategories(const [], [
          {'category': 'Bricks'},
        ]).map((c) => c.name),
        ['Bricks'],
      );
      final defaults = calculatorCategories(const [], const []);
      expect(defaults.map((c) => c.name), [
        'Cement',
        'Steel & Rebar',
        'Blue Metal',
        'Bricks',
        'Blocks',
        'Construction Chemicals',
      ]);
      expect(defaults.first.image, calculatorStockImages['Cement']);
      expect(stockImageFor('Tiles'), calculatorStockImages['Blue Metal']);
    });
  });

  group('product mapping and selection (ow)', () {
    test('maps rates, unit, brand and coverage like the web', () {
      final p = CalcProduct.fromRaw({'_id': 'x', 'name': 'Paint', 'price': 250, 'mrp': 0});
      expect(p.price, 250);
      expect(p.mrp, 250);
      expect(p.unit, 'Piece');
      expect(p.brand, 'RPC Standard');
      expect(p.category, 'General');
      expect(p.coverage, 100);
      expect(CalcProduct.fromRaw({'coverage': '120'}).coverage, isNull);
      expect(CalcProduct.fromRaw({'originalRate': null, 'price': 99}).price, 0); // Number(null) || 0
    });

    test('sub-categories and product filtering', () {
      final list = [
        product('Cement', 380, 'Bag', {'subCategory': 'PPC', '_id': 'a'}),
        product('Cement', 390, 'Bag', {'subCategory': 'OPC', '_id': 'b'}),
        product('Bricks', 8, 'Piece', {'_id': 'c'}),
      ];
      expect(subCategoriesFor('cement', list), ['OPC', 'PPC']);
      expect(productsFor('Cement', 'OPC', list).map((p) => p.id), ['b']);
      expect(productsFor('Cement', 'All', list).map((p) => p.id), ['a', 'b']);
      expect(productsFor('Cement', 'Missing', list).map((p) => p.id), ['a', 'b']);
      expect(productsFor('Tiles', '', list), isEmpty);
    });

    test('calculator kind: Cement any case, others exact', () {
      expect(calcKindFor('cement'), CalcKind.cement);
      expect(calcKindFor('Steel & Rebar'), CalcKind.steel);
      expect(calcKindFor('steel & rebar'), CalcKind.generic);
      expect(calcKindFor('Blue Metal'), CalcKind.blueMetal);
      expect(calcKindFor('Paints'), CalcKind.generic);
    });

    test('validation messages', () {
      final i = CalcInputs()..concreteLength = '0';
      expect(validateCalc(category: 'Cement', subCategory: '', subCategoryCount: 2, hasProduct: false, i: i), {
        'subCategory': 'Select a sub‑category',
        'product': 'Select a product',
        'concreteLength': 'Enter valid length',
      });
      final agg = CalcInputs()
        ..aggDepthFt = ''
        ..aggDepthIn = '0';
      expect(validateCalc(category: 'Blue Metal', subCategory: '', subCategoryCount: 0, hasProduct: true, i: agg), {
        'aggDepth': 'Enter valid depth (feet and/or inches)',
      });
      expect(validateCalc(category: '', subCategory: '', subCategoryCount: 0, hasProduct: true, i: CalcInputs()), {
        'category': 'Select a category',
      });
    });
  });

  group('formulas (default inputs)', () {
    test('cement concrete: bags, tons, kg', () {
      final bag = estimate('Cement', 380, 'Bag');
      expect(bag.displayQuantity, '8 Bags (400 kg)');
      expect([bag.orderQuantity, bag.orderUnit, bag.totalCost], [8, 'Bag', 3040]);
      expect(bag.coMaterials.map((m) => '${m.name} ${m.qtyText}'), [
        'Sand (River / M-Sand) ~14.0 cft (0.64 Tonnes)',
        'Aggregates (20mm Blue Metal) ~28.0 cft (1.40 Tonnes)',
      ]);
      final ton = estimate('Cement', 7600, 'Ton');
      expect([ton.orderQuantity, ton.totalCost], [0.4, 3040]);
      final kg = estimate('Cement', 8, 'Kg');
      expect([kg.orderQuantity, kg.totalCost], [400, 3200]);
    });

    test('cement plaster', () {
      final r = estimate('Cement', 380, 'Bag', CalcInputs()..componentType = 'plaster');
      expect(r.displayQuantity, '1 Bag (50 kg)');
      expect([r.orderQuantity, r.totalCost], [1, 380]);
      expect(r.coMaterials.single.qtyText, '~4.2 cft (0.19 Tonnes)');
    });

    test('steel by kg, ton and piece', () {
      final kg = estimate('Steel & Rebar', 65, 'Kg');
      expect(kg.displayQuantity, '10 Bars • 108.4 kg (0.108 Tonnes)');
      expect([kg.orderQuantity, kg.totalCost], [108.4, 7046]);
      final ton = estimate('Steel & Rebar', 62000, 'Ton');
      expect([ton.orderQuantity, ton.totalCost], [0.109, 6758]);
      final pc = estimate('Steel & Rebar', 700, 'Piece');
      expect([pc.orderQuantity, pc.totalCost], [10, 7000]);
    });

    test('bricks per piece and per 1000', () {
      final r = estimate('Bricks', 8, 'Piece');
      expect(r.displayQuantity, '819 Bricks (incl. 5% wastage)');
      expect([r.orderQuantity, r.totalCost], [819, 6552]);
      expect(r.coMaterials.map((m) => m.qtyText), ['~4 Bags', '~22.4 cft']);
      final k = estimate('Bricks', 7500, '1000 Nos');
      expect([k.orderQuantity, k.totalCost], [0.9, 6143]);
    });

    test('blocks by count and m3', () {
      final r = estimate('Blocks', 55, 'Nos');
      expect(r.displayQuantity, '82 Blocks (incl. 5% wastage)');
      expect([r.orderQuantity, r.totalCost], [82, 4510]);
      final m3 = estimate('Blocks', 4200, 'm3');
      expect([m3.orderQuantity, m3.totalCost], [1.49, 6258]);
    });

    test('blue metal by ton, cft, unit and load', () {
      final t = estimate('Blue Metal', 1200, 'Ton');
      expect(t.displayQuantity, '2 Tonnes (~34 cft / 0.4 Brass)');
      expect([t.orderQuantity, t.totalCost], [2, 2400]);
      final cft = estimate('Blue Metal', 45, 'cft');
      expect([cft.orderQuantity, cft.totalCost], [34, 1530]);
      final unit = estimate('Blue Metal', 4500, 'Unit'); // ≥ ₹1000 → priced per ton
      expect([unit.orderQuantity, unit.totalCost], [2, 9000]);
      final load = estimate('Blue Metal', 900, 'Load');
      expect([load.orderQuantity, load.totalCost], [0.7, 630]);
    });

    test('coverage calculator, default and manual coverage', () {
      final r = estimate('Paints', 300, 'Litre');
      expect(r.displayQuantity, '10 Litre (1,000 sq ft total coverage)');
      expect([r.orderQuantity, r.totalCost], [10, 3000]);
      final manual = computeEstimate(
        'Paints',
        product('Paints', 300, 'Litre', {'coverage': 'n/a'}),
        CalcInputs()..manualCoverage = '120',
      );
      expect([manual.orderQuantity, manual.totalCost], [9, 2700]);
    });
  });

  group('texts and payloads', () {
    test('details text, WhatsApp text, cart specs and bulk quote body', () {
      final p = product('Cement', 380, 'Bag');
      final i = CalcInputs();
      final r = computeEstimate('Cement', p, i);
      final details = estimateDetailsText('Cement', i, r, p);
      expect(
        details,
        'Component: Concrete Structure\nMix: M20 (1:1.5:3)\nDimensions: 10 × 10 ft, Thickness: 4″\n'
        'Estimated volume: 33.3 cft (Dry: 51.3 cft)\nPrimary Cement: 8 Bags (400 kg)\nOrder: 8 Bag @ ₹380/Bag\n'
        'Co-Materials: Sand ~14.0 cft, Aggregates ~28.0 cft',
      );
      final wa = whatsappEstimateText(category: 'Cement', subCategory: '', product: p, result: r, detailsText: details);
      expect(wa, startsWith('*RPC Builders Supply — Verified Material Estimate*\n'));
      expect(wa, contains('*Subcategory:* Standard\n'));
      expect(wa, contains('*Estimated Cost:* ₹3,040\n'));
      expect(calculatedSpecs(p, r, details, withCost: true).keys, [
        'CalculatedRequirement',
        'CalculatedCost',
        'FormulaSpecs',
      ]);
      expect(calculatedSpecs(p, r, details).containsKey('CalculatedCost'), isFalse);

      final body = calculatorBulkQuoteBody(
        name: 'Ravi',
        phone: '9876543210',
        email: '',
        location: '',
        projectType: '',
        notes: 'Urgent',
        category: 'Cement',
        subCategory: '',
        product: p,
        result: r,
        detailsText: details,
      );
      expect(body['location'], 'Tamil Nadu');
      expect(body['quotationType'], 'Material Calculator Bulk Quote');
      expect(body['subtotal'], 3040);
      expect(
        body['notes'],
        '[Material Calculator Estimate]\nProject Type: General\nCustomer Notes: Urgent\n\nSpecification Breakdown:\n$details',
      );
      final item = (body['items'] as List).single as Map;
      expect([item['quantity'], item['unit'], (item['specs'] as Map)['CalculatedCost']], [8, 'Bag', '₹3,040']);
    });
  });

  testWidgets('Material Calculators list shows one card per category', (tester) async {
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<CatalogRepository>.value(
        value: _CalcFakeCatalog(),
        child: MaterialApp(theme: AppTheme.customer(), home: const MaterialCalculatorScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('Open Calculator'), findsNWidgets(2));
    expect(find.text('1 product'), findsNWidgets(2));
    expect(find.text('Number of bricks and mortar needed for walls of any thickness.'), findsOneWidget);
  });

  testWidgets('calculator screen estimates and adds to the quote cart', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 7000);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final cart = QuoteCart();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<CatalogRepository>.value(value: _CalcFakeCatalog()),
          ChangeNotifierProvider<QuoteCart>.value(value: cart),
        ],
        child: MaterialApp(
          theme: AppTheme.customer(),
          home: const MaterialCalcScreen(category: 'cement'),
        ),
      ),
    );
    // Product images keep a loading spinner running, so pump instead of settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('Estimate Summary'), findsOneWidget);
    expect(find.text('8 Bags (400 kg)'), findsOneWidget);
    expect(find.text('₹3,040'), findsOneWidget);
    expect(find.text('OPC'), findsWidgets); // first sub-category is pre-selected

    final addToCart = find.text('Add to Cart (8 Bag)');
    await tester.ensureVisible(addToCart);
    await tester.pump();
    await tester.tap(addToCart);
    await tester.pump();
    expect(cart.items.single.quantity, 8);
    expect(cart.items.single.specs!['CalculatedRequirement'], '8 Bags (400 kg)');
    expect(cart.items.single.specsSummary, 'Calculated: 8 Bags (400 kg)');
    expect(find.text('Added to Cart!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Added to Cart!'), findsNothing);
  });
}

// ── cart, RFQ, home, catalogue, profile ────────────────────────────────────────

class _BrowseCatalog extends CatalogRepository {
  _BrowseCatalog() : super(ApiClient());

  @override
  Future<List<ProductCategory>> categories({bool force = false}) async => [
    ProductCategory({'_id': 'c1', 'name': 'Cement'}),
    ProductCategory({'_id': 'c2', 'name': 'Bricks'}),
  ];

  @override
  Future<List<Product>> products({bool force = false}) async => [
    Product({'_id': 'p1', 'productName': 'OPC 53 Grade', 'productCategory': 'Cement', 'originalRate': 380}),
    Product({'_id': 'p2', 'productName': 'PPC Cement', 'productCategory': 'Cement', 'originalRate': 1200}),
    Product({'_id': 'p3', 'productName': 'Chamber Brick', 'productCategory': 'Bricks', 'originalRate': 0}),
  ];
}

CartItem _line(String id, num price, num mrp, int qty, [Map<String, String> selection = const {}, Map<String, String>? specs]) =>
    CartItem(
      id: id,
      productId: id,
      name: 'Item $id',
      price: price,
      mrp: mrp,
      unit: id == 'b' ? '' : 'Bag',
      quantity: qty,
      category: 'Cement',
      selection: selection,
      specs: specs,
    );

/// Cart, RFQ, bulk quote, home, catalogue and profile ports of the public site.
void _quoteHomeCatalogProfileTests() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('cart (Aye / Oye)', () {
    test('subtotal and savings use price, MRP and quantity', () {
      final t = cartTotals([_line('a', 100, 120, 2), _line('b', 50, 0, 3)]);
      expect(t.subtotal, 350);
      expect(t.savings, 40);
      expect(WebFmt.inr(123456.7), '₹1,23,457');
    });

    test('quote specs text joins the selection', () {
      expect(quoteSpecsText(_line('a', 1, 1, 1, {'Grade': '53', 'Pack': '50 kg'})), 'Grade: 53 • Pack: 50 kg');
    });
  });

  group('RFQ (Ibe)', () {
    test('form rules and messages', () {
      expect(validateRfqForm(name: '', phone: '', location: '', doorNo: ''), {
        'name': 'This field is required',
        'phone': 'This field is required',
        'locationMapping': 'Please select your location',
        'doorNo': 'Delivery address / site location is required',
      });
      expect(validateRfqForm(name: 'A', phone: '12345', location: 'Erode', doorNo: '1')['phone'],
          'Enter a valid phone number');
      expect(validateRfqForm(name: 'A', phone: '+91 98765 43210', location: 'Erode', doorNo: '1'), isEmpty);
    });

    test('locations map to districts', () {
      expect(normalizeRfqLocation('trichy'), 'Tiruchirappalli');
      expect(normalizeRfqLocation('Madras city'), 'Chennai');
      expect(normalizeRfqLocation('Erode, TN'), 'Erode');
      expect(initialRfqLocation('Some Town'), 'Some Town');
    });

    test('request body matches the website', () {
      final body = singleRfqBody(
        items: [_line('a', 100, 120, 2, const {}, {'Grade': '53', 'Pack': '50kg'}), _line('b', 50, 0, 1)],
        name: 'Ravi',
        phone: '9876543210',
        email: '',
        location: 'Erode',
        doorNo: '12 Main Rd',
        notes: '',
      );
      final items = body['items'] as List;
      expect(body['quotationType'], 'single');
      expect(body['subtotal'], 250);
      expect(body['paymentStatus'], 'Pending');
      expect(items.first['specs'], 'Grade: 53 | Pack: 50kg');
      expect(items.last['unit'], 'unit');
      expect(items.first['productId'], 'a');
    });
  });

  group('bulk quotation (qS)', () {
    test('form rules and messages', () {
      final e = validateBulkForm(
        category: '',
        productId: '',
        quantity: '0',
        name: ' ',
        phone: '1234567890',
        location: '',
        doorNo: '',
      );
      expect(e['selectedCategory'], 'Please select a product category');
      expect(e['selectedProductId'], 'Please select a product');
      expect(e['quantity'], 'Please enter a valid bulk quantity');
      expect(e['customerName'], 'Full name is required');
      expect(e['phone'], 'Please enter a valid 10-digit mobile number');
      expect(e['locationMapping'], 'Please select your location / city');
      expect(e['doorNo'], 'Delivery address or site location is required');
      expect(
        validateBulkForm(
          category: 'Cement',
          productId: 'p1',
          quantity: '50',
          name: 'Ravi',
          phone: '+91 9876543210',
          location: 'Erode',
          doorNo: 'Site 4',
        ),
        isEmpty,
      );
    });

    test('body without a product', () {
      final body = bulkRfqBody(
        product: null,
        category: 'Cement',
        subCategory: '',
        type: '',
        custom: '',
        quantity: 50,
        unit: 'Bags',
        name: 'Ravi',
        phone: '9876543210',
        email: '',
        location: 'Erode',
        doorNo: 'Site 4',
        notes: '',
      );
      final item = (body['items'] as List).single as Map;
      expect(body['notes'], '[Bulk Quotation Request]');
      expect(body['quotationType'], 'bulk');
      expect(body['district'], 'Erode');
      expect(body['subtotal'], 0);
      expect(item['name'], 'Bulk Order Material');
      expect(item['specs'], 'Standard Bulk Specification');
    });
  });

  group('home (pye)', () {
    test('deals keep truthy isDeal and fall back to MRP x 1.15', () {
      final deals = homeDeals([
        {'_id': 'd1', 'productName': 'OPC', 'price': 100, 'isDeal': true, 'productCategory': 'Cement'},
        {'_id': 'd2', 'productName': 'PPC', 'price': 100, 'isDeal': false},
      ]);
      expect(deals, hasLength(1));
      expect(deals.single.mrp, 115);
      expect(deals.single.discount, 13);
      expect(deals.single.category, 'Cement');
    });

    test('reviews fall back to the built-in list', () {
      final fallback = homeReviews(const []);
      expect(fallback, hasLength(10));
      expect(fallback.first.name, 'Aravinth Samynathan');
      final rows = homeReviews([
        {'customerName': 'Anu', 'rating': 4, 'reviewText': 'Good'},
      ]);
      expect(rows.single.role, 'Contractor');
      expect(rows.single.rating, 4);
    });

    test('deal countdown runs to midnight', () {
      expect(untilMidnight(DateTime(2026, 1, 1, 23, 0, 0)), '01:00:00');
    });
  });

  group('catalogue (Dye / Vw / zw)', () {
    test('slugs', () {
      expect(ncSlug('Steel & Rebar'), 'steel-rebar');
      expect(iwSlug('Steel & Rebar'), 'steel-rebar');
      expect(titleFromSlug('blue-metal'), 'Blue Metal');
    });

    test('category card price labels', () {
      BrowseCategory c(num min, num max, int count) =>
          BrowseCategory(name: 'C', slug: 'c', image: null, count: count, min: min, max: max);
      expect(c(1200, 1500, 2).priceLabel, 'From ₹1,200');
      expect(c(250000, 250000, 1).priceLabel, '₹2,50,000');
      expect(c(0, 0, 1).priceLabel, '1 Product available');
    });

    test('product cards print a raw price range', () {
      final p = Product({
        '_id': 'p1',
        'productName': 'OPC 53',
        'productCategory': 'Cement',
        'originalRate': 380,
        'optionRates': {'UltraTech::53': 420, 'UltraTech::53::mrp': 500},
      });
      final card = searchCards([p], const {}).single;
      expect(card.priceLabel(WebFmt.inr), '₹380 – ₹420');
      expect(card.showCalculate, isTrue);
      expect(card.label, 'Cement');
    });

    test('sub-categories: configured order first, then product ones', () {
      final record = ProductCategory({
        'name': 'Cement',
        'subcategories': [
          {'name': 'OPC', 'order': 2},
          {'name': 'PPC', 'order': 1},
        ],
      });
      final products = [
        Product({'_id': 'a', 'productName': 'A', 'productCategory': 'Cement', 'subCategory': 'OPC'}),
        Product({'_id': 'b', 'productName': 'B', 'productCategory': 'Cement', 'subCategory': 'PSC'}),
      ];
      final entries = subCategoryEntries(record, products);
      expect(entries.map((e) => e.name), ['PPC', 'OPC', 'PSC']);
      expect(entries.map((e) => e.count), [0, 1, 1]);
    });

    test('sub-category page filters and sorts on the raw price', () {
      final products = [
        Product({'_id': 'a', 'productName': 'Zeta', 'brand': 'Dalmia', 'price': 300, 'grade': '53'}),
        Product({'_id': 'b', 'productName': 'Alpha', 'brand': 'UltraTech', 'price': 200, 'grade': '43'}),
      ];
      expect(brandOptions(products), ['Dalmia', 'UltraTech']);
      expect(gradeOptions(products), ['43', '53']);
      expect(filterSubCategoryProducts(products, sort: 'price-asc').map((p) => p.id), ['b', 'a']);
      expect(filterSubCategoryProducts(products, grade: '53').map((p) => p.id), ['a']);
      expect(filterSubCategoryProducts(products, search: 'alp').map((p) => p.id), ['b']);
    });

    testWidgets('products page lists categories with counts', (tester) async {
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [Provider<CatalogRepository>.value(value: _BrowseCatalog())],
          child: MaterialApp(theme: AppTheme.customer(), home: const Scaffold(body: ProductsPage())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('All Products'), findsOneWidget);
      expect(find.text('3 products available'), findsOneWidget);
      expect(find.text('Browse Product Categories'), findsOneWidget);
      expect(find.text('From ₹380'), findsOneWidget);
      expect(find.text('1 Product available'), findsOneWidget);
      expect(find.text('2 items'), findsOneWidget);
    });
  });

  group('profile (zbe)', () {
    test('form rules and messages', () {
      expect(validateProfileForm(fullName: ' ', phone: ''), 'Please enter your full name.');
      expect(validateProfileForm(fullName: 'Ravi', phone: '12345'), 'Please enter a valid 10-digit mobile number.');
      expect(validateProfileForm(fullName: 'Ravi', phone: ''), isNull);
      expect(validatePasswordForm(newPassword: '', confirmPassword: ''), 'Please enter a new password.');
      expect(validatePasswordForm(newPassword: 'abc', confirmPassword: 'abc'),
          'New password must be at least 6 characters.');
      expect(validatePasswordForm(newPassword: 'abcdef', confirmPassword: 'abcdeg'), 'New passwords do not match.');
      expect(profileAvatarText('ramesh'), 'RA');
    });
  });
}
