import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/quote_cart.dart';
import '../../../widgets/common.dart';
import '../widgets/web_format.dart';
import 'quote_logic.dart';

/// "Your Cart" — the website's cart page (`Aye`): cart lines (`Oye`), "Clear cart"
/// and the Order Summary card. Empty cart → `kye`.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<QuoteCart>();
    final items = cart.items;
    return Scaffold(
      appBar: AppBar(title: Text(items.isEmpty ? 'Your Cart' : 'Your Cart (${items.length})')),
      body: items.isEmpty
          ? MessageView(
              icon: Icons.shopping_bag_outlined,
              title: 'Your cart is empty',
              message: 'Browse our catalog and add materials to get started.',
              actionLabel: 'Continue Shopping',
              onAction: () => context.go('/shop'),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: WebColors.border),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < items.length; i++) _CartLine(item: items[i], last: i == items.length - 1),
                      const Divider(height: 1, color: WebColors.border),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => context.read<QuoteCart>().clear(),
                          child: Text('Clear cart',
                              style: AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.textMuted)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _OrderSummary(items: items),
              ],
            ),
    );
  }
}

class _CartLine extends StatelessWidget {
  const _CartLine({required this.item, required this.last});
  final CartItem item;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final cart = context.read<QuoteCart>();
    final saving = lineSavings(item);
    final specs = quoteSpecsText(item);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: WebColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => context.push('/product/${item.productId.isNotEmpty ? item.productId : item.id}'),
            child: Container(
              width: 84,
              height: 84,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AppNetworkImage(item.image, fit: BoxFit.contain, background: Colors.white),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.category.isNotEmpty)
                  Text(item.category.toUpperCase(),
                      style: AppFonts.body(
                          size: 11, weight: FontWeight.w600, letterSpacing: 0.8, color: WebColors.textBrand)),
                Text(item.name, style: AppFonts.body(size: 14, weight: FontWeight.w700, color: WebColors.textPrimary)),
                if (specs.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: WebColors.brand50,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: WebColors.brand200),
                    ),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: 'Quote Specs: ',
                            style: AppFonts.body(size: 11, weight: FontWeight.w700, color: WebColors.brand800)),
                        TextSpan(text: specs),
                      ]),
                      style: AppFonts.body(size: 11, weight: FontWeight.w500, color: WebColors.brand900),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8,
                  children: [
                    Text(WebFmt.inr(item.price),
                        style: AppFonts.body(size: 15, weight: FontWeight.w700, color: WebColors.textPrimary)),
                    if (item.mrp > item.price)
                      Text(WebFmt.inr(item.mrp),
                          style: AppFonts.body(size: 12, color: WebColors.textSubtle)
                              .copyWith(decoration: TextDecoration.lineThrough)),
                  ],
                ),
                if (saving > 0)
                  Text('You save ${WebFmt.inr(saving)}',
                      style: AppFonts.body(size: 12, weight: FontWeight.w500, color: const Color(0xFF16A34A))),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _Stepper(
                      value: item.quantity,
                      // updateQuantity(id, qty - 1): zero removes the line.
                      onDecrement: () => cart.setQuantity(item.id, item.quantity - 1),
                      onIncrement: () => cart.setQuantity(item.id, item.quantity + 1),
                    ),
                    const SizedBox(width: 12),
                    InkWell(
                      onTap: () => cart.remove(item.id),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.delete_outline_rounded, size: 15, color: WebColors.textMuted),
                          const SizedBox(width: 4),
                          Text('Remove',
                              style: AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.textMuted)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(WebFmt.inr(item.price * item.quantity),
                        style: AppFonts.body(size: 15, weight: FontWeight.w700, color: WebColors.textPrimary)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onDecrement, required this.onIncrement});
  final int value;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: SizedBox(width: 32, height: 32, child: Icon(icon, size: 15, color: WebColors.textSecondary)),
        );
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove_rounded, onDecrement),
          SizedBox(
            width: 32,
            child: Text('$value',
                textAlign: TextAlign.center,
                style: AppFonts.body(size: 14, weight: FontWeight.w600, color: WebColors.textPrimary)),
          ),
          btn(Icons.add_rounded, onIncrement),
        ],
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({required this.items});
  final List<CartItem> items;

  @override
  Widget build(BuildContext context) {
    final totals = cartTotals(items);
    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Text(label, style: AppFonts.body(size: 13.5, color: WebColors.textSecondary)),
              const Spacer(),
              Text(value,
                  style: AppFonts.body(size: 13.5, weight: FontWeight.w600, color: color ?? WebColors.textPrimary)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Order Summary', style: AppFonts.body(size: 16, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 12),
          row('Subtotal', WebFmt.inr(totals.subtotal)),
          if (totals.savings > 0) row('Total savings', '-${WebFmt.inr(totals.savings)}', color: const Color(0xFF16A34A)),
          row('Delivery', 'Calculated at quote'),
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
          ElevatedButton(
            onPressed: () => context.go('/cart/checkout'),
            child: const Text('Proceed to Request Quote (RFQ)'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => context.go('/shop'), child: const Text('Continue Shopping')),
        ],
      ),
    );
  }
}
