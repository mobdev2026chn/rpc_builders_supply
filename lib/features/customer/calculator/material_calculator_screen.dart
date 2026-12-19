import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/catalog.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import 'material_calc_logic.dart';
import 'material_calc_screen.dart';

/// Route names for the calculator pages (pushed imperatively, see
/// [openMaterialCalculator]).
const materialCalculatorRoute = '/material-calculator';
const materialCalcRoute = '/material-calculator/calc';

/// Opens the Material Calculator: the category list, or straight into the
/// calculator for [category] (and [productId]) like the website's
/// `/material-calculator/calc?category=…&productId=…` links.
Future<void> openMaterialCalculator(BuildContext context, {String? category, String? productId}) {
  final navigator = Navigator.of(context);
  if (category == null && productId == null) {
    return navigator.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: materialCalculatorRoute),
        builder: (_) => const MaterialCalculatorScreen(),
      ),
    );
  }
  return navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: materialCalcRoute),
      builder: (_) => MaterialCalcScreen(category: category, productId: productId),
    ),
  );
}

/// Closes the calculator pages and goes to [location] in the app router.
void leaveMaterialCalculator(BuildContext context, String location) {
  final router = GoRouter.of(context);
  Navigator.of(context).popUntil((route) => !(route.settings.name ?? '').startsWith(materialCalculatorRoute));
  router.go(location);
}

/// Material Calculators (`HC`): one card per product category.
class MaterialCalculatorScreen extends StatelessWidget {
  const MaterialCalculatorScreen({super.key});

  Future<List<CalcCategory>> _load(CatalogRepository repo) async {
    final results = await Future.wait([repo.categories(), repo.products()]);
    final cats = [for (final c in results[0] as List<ProductCategory>) c.raw];
    final prods = [for (final p in results[1] as List<Product>) p.raw];
    return calculatorCategories(cats, prods);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CatalogRepository>();
    return Scaffold(
      appBar: AppBar(title: const Text('Material Calculators')),
      body: AsyncBuilder<List<CalcCategory>>(
        load: () => _load(repo),
        loading: const _Header(
          subtitle: 'Choose a category and get instant estimates for your construction materials.',
          child: Padding(
            padding: EdgeInsets.only(top: 48),
            child: LoadingView(message: 'Loading categories…'),
          ),
        ),
        builder: (context, cards, reload) {
          if (cards.isEmpty) {
            return const _Header(
              subtitle: 'Choose a category and get instant estimates for your construction materials.',
              child: Padding(
                padding: EdgeInsets.only(top: 32),
                child: MessageView(
                  icon: Icons.inventory_2_outlined,
                  title: 'No categories found',
                  message: 'Product categories will appear here once products are added to the catalogue.',
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              repo.clear();
              await reload();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
              children: [
                const _Intro(
                  subtitle:
                      'Choose a category and get instant estimates for your construction materials. '
                      'Live prices from real Indian catalogues, ready for WhatsApp quote.',
                ),
                const SizedBox(height: 16),
                for (final c in cards) ...[_CategoryCard(card: c), const SizedBox(height: 14)],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.subtitle, required this.child});
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
    children: [
      _Intro(subtitle: subtitle),
      child,
    ],
  );
}

class _Intro extends StatelessWidget {
  const _Intro({required this.subtitle});
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Material Calculators',
        style: AppFonts.display(size: 26, weight: FontWeight.w700, color: WebColors.textPrimary, height: 1.15),
      ),
      const SizedBox(height: 6),
      Text(subtitle, style: AppFonts.body(size: 13.5, color: WebColors.textMuted, height: 1.5)),
    ],
  );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.card});
  final CalcCategory card;

  @override
  Widget build(BuildContext context) {
    final n = card.productCount;
    Widget chip(Widget child, Color bg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: child,
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 150,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AppNetworkImage(card.image, background: WebColors.bgSurfaceMuted),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0x66000000), Color(0x00000000)],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Row(
                    children: [
                      chip(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.calculate_outlined, size: 14, color: Colors.white),
                            const SizedBox(width: 5),
                            Text(
                              'Calculator',
                              style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: Colors.white),
                            ),
                          ],
                        ),
                        const Color(0x33FFFFFF),
                      ),
                      const Spacer(),
                      if (n > 0)
                        chip(
                          Text(
                            '$n product${n == 1 ? '' : 's'}',
                            style: AppFonts.body(size: 10.5, weight: FontWeight.w600, color: Colors.white),
                          ),
                          const Color(0x4D000000),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  card.name,
                  style: AppFonts.display(size: 20, weight: FontWeight.w700, color: WebColors.textPrimary, height: 1.2),
                ),
                const SizedBox(height: 6),
                Text(
                  calculatorDescription(card.name),
                  style: AppFonts.body(size: 13, color: WebColors.textMuted, height: 1.5),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(name: materialCalcRoute),
                      builder: (_) => MaterialCalcScreen(category: card.name, fromList: true),
                    ),
                  ),
                  icon: const Icon(Icons.calculate_outlined, size: 18),
                  label: const Text('Open Calculator'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
