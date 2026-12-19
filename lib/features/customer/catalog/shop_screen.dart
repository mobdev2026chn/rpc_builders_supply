import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/customer_widgets.dart';
import 'products_page.dart';

/// Products tab: the website's products page (`Dye`) without filters, which
/// lists the product categories.
class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Products'),
        actions: [IconButton(onPressed: () => context.go('/cart'), icon: const CartBadgeIcon())],
      ),
      body: const ProductsPage(),
    );
  }
}
