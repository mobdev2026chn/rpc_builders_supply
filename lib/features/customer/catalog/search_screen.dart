import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/customer_widgets.dart';
import 'products_page.dart';

/// The website's products page (`Dye`) opened with a search (`?q=`) or with
/// Today's Deals (`?deals=true`).
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, this.initialQuery = '', this.dealsOnly = false});

  final String initialQuery;
  final bool dealsOnly;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(dealsOnly ? "Today's Deals" : 'Products'),
        actions: [IconButton(onPressed: () => context.go('/cart'), icon: const CartBadgeIcon())],
      ),
      body: ProductsPage(initialQuery: initialQuery, deals: dealsOnly),
    );
  }
}
