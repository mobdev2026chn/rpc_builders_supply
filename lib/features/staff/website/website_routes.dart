import 'package:go_router/go_router.dart';

import 'about_screens.dart';
import 'blog_screens.dart';
import 'deals_screens.dart';
import 'footer_screens.dart';
import 'home_screens.dart';
import 'product_form_screen.dart';
import 'products_screens.dart';
import 'services_screens.dart';
import 'stages_screen.dart';
import 'website_dashboard_screen.dart';

/// Routes under /staff owned by this module (Website Management).
///
///   /staff/website                     dashboard
///   /staff/website/home                hero banners, testimonial videos, reviews, stats
///   /staff/website/about               overview, milestones, divisions, directors, employees, projects
///   /staff/website/services            service categories & items
///   /staff/website/products            categories / products tabs (?tab=products)
///   /staff/website/products/new        create product
///   /staff/website/products/:id        product details
///   /staff/website/products/:id/edit   edit product
///   /staff/website/deals               deals of the day
///   /staff/website/blogs               banner / category / blogs tabs (?tab=banner|category|blogs)
///   /staff/website/blogs/new           create blog
///   /staff/website/blogs/:id           edit blog
///   /staff/website/footer              footer settings, links, offices, social
final List<RouteBase> websiteRoutes = [
  GoRoute(
    path: 'website',
    builder: (_, _) => const WebsiteDashboardScreen(),
    routes: [
      GoRoute(path: 'home', builder: (_, _) => const WebsiteHomeScreen()),
      GoRoute(path: 'about', builder: (_, _) => const WebsiteAboutScreen()),
      GoRoute(path: 'services', builder: (_, _) => const WebsiteServicesScreen()),
      GoRoute(
        path: 'products',
        builder: (_, state) =>
            WebsiteProductsScreen(initialTab: state.uri.queryParameters['tab'] == 'products' ? 1 : 0),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const ProductFormScreen()),
          GoRoute(
            path: ':id',
            builder: (_, state) => ProductDetailScreen(productId: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, state) => ProductFormScreen(productId: state.pathParameters['id']!),
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: 'deals', builder: (_, _) => const WebsiteDealsScreen()),
      GoRoute(path: 'stages', builder: (_, _) => const WebsiteStagesScreen()),
      GoRoute(
        path: 'blogs',
        builder: (_, state) => WebsiteBlogsScreen(
          initialTab: switch (state.uri.queryParameters['tab']) {
            'category' => 1,
            'blogs' => 2,
            _ => 0,
          },
        ),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const BlogFormScreen()),
          GoRoute(
            path: ':id',
            builder: (_, state) => BlogFormScreen(blogId: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(path: 'footer', builder: (_, _) => const WebsiteFooterScreen()),
    ],
  ),
];
