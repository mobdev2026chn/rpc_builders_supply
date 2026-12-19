import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/models/catalog.dart';
import 'package:rpc_builders_supply/features/customer/widgets/customer_widgets.dart';

/// Long prices with a struck-through MRP used to wrap onto a second line and
/// push the card past its fixed-height cell ("RenderFlex overflowed").
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final products = [
    for (var i = 0; i < 4; i++)
      Product({
        '_id': 'p$i',
        'productName': 'Premium Interlocking Paver Block Heavy Duty $i',
        'productCategory': 'Paver Blocks & Kerb Stones',
        'originalRate': 125000 + i,
        'mrpRate': 189999,
        'unit': 'Per Square Feet',
      }),
  ];

  Future<void> pumpPhone(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.8125; // 384 x 832, the test phone
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.customer(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.3, // larger system text
          maxScaleFactor: 1.3,
          child: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Deals row cards fit their cells', (tester) async {
    await pumpPhone(
      tester,
      SizedBox(
        height: 270,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: products.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => ProductCard(product: products[i], width: 150),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(ProductCard), findsWidgets);
  });

  testWidgets('product grid cards fit their cells', (tester) async {
    await pumpPhone(tester, CustomScrollView(slivers: [ProductGrid(products: products)]));
    expect(tester.takeException(), isNull);
    expect(find.byType(ProductCard), findsNWidgets(4));
  });
}
