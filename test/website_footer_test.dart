// Web-parity checks for Website Management → Footer Management (/admin/footer).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/website/footer_api.dart';
import 'package:rpc_builders_supply/features/staff/website/footer_screens.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// GET /footer as footer.service.js returns it.
Json _footer() => {
  '_id': 'f1',
  'updatedAt': '2026-12-01T10:00:00.000Z',
  'brand': {
    'companyName': 'RPC Builders',
    'tagline': '',
    'copyrightText': '© {year} RPC. {year} rights.',
    'logoUrl': '',
  },
  'truckGraphic': {'isEnabled': false, 'altText': '', 'imageUrl': ''},
  'bottomBar': {'isEnabled': true, 'gstin': '', 'extraText': 'IS 383:2016'},
  'quickLinks': [
    {'_id': 'q2', 'label': 'Careers', 'url': '/careers', 'order': 2, 'isActive': true, 'openInNewTab': true},
    {'_id': 'q0', 'label': 'About Us', 'url': '/about', 'order': 0, 'isActive': true},
    {'_id': 'q1', 'label': 'Old Page', 'url': '/old', 'order': 1, 'isActive': false},
  ],
  'officeLocations': [
    {
      '_id': 'o1',
      'label': 'Erode',
      'address': 'Ashokapuram, Erode',
      'query': 'Erode TN',
      'isHeadOffice': true,
      'order': 0,
    },
    {
      '_id': 'o2',
      'label': 'Coimbatore',
      'address': '',
      'query': '',
      'isHeadOffice': false,
      'order': 1,
      'isActive': true,
    },
  ],
  'socialLinks': [
    {
      '_id': 's1',
      'platform': 'youtube',
      'label': 'Official YouTube',
      'url': 'https://youtube.com/rpc',
      'order': 0,
      'isActive': true,
    },
  ],
};

class _FooterApi extends ApiClient {
  final calls = <(String, String, Object?)>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/footer');
    return {'success': true, 'data': _footer()};
  }

  @override
  Future<dynamic> put(String path, {Object? body}) async {
    calls.add(('PUT', path, body));
    return {'success': true};
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) async {
    calls.add(('POST', path, body));
    return {'success': true};
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

const _superAdmin = <String, dynamic>{
  '_id': 'u1',
  'fullName': 'Super Admin',
  'email': 'superadmin@rpcbuilders.com',
  'roleName': 'SuperAdmin',
};

/// A Website user who may only view the footer.
const _viewer = <String, dynamic>{
  '_id': 'u2',
  'fullName': 'Footer Viewer',
  'email': 'viewer@rpcbuilders.com',
  'designation': 'Website',
  'role': {
    'name': 'Footer Viewer',
    'isActive': true,
    'permissions': [
      {
        'module': 'website-management',
        'submodules': [
          {
            'key': 'website-footer',
            'actions': {'view': true, 'create': false, 'update': false, 'delete': false},
          },
        ],
      },
    ],
  },
};

Future<_FooterApi> _pump(WidgetTester tester, {Json user = _superAdmin}) async {
  tester.view.physicalSize = const Size(1080, 5000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final api = _FooterApi();
  final auth = _FakeAuth();
  await auth.debugSignInForTest(user);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: api),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: const WebsiteFooterScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return api;
}

/// Scrolls the tab strip to [label] and opens that tab.
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('footer data', () {
    test('rows sort by order || 0 and keep stored order for ties', () {
      final rows = footerSorted([
        {'id': 'a', 'order': 3},
        {'id': 'b'},
        {'id': 'c', 'order': 0},
        {'id': 'd', 'order': 1},
      ]);
      expect(rows.map((r) => r['id']), ['b', 'c', 'd', 'a']);
    });

    test('maps link keeps direct URLs and encodes search queries', () {
      expect(footerMapsUrl('https://maps.app/x'), 'https://maps.app/x');
      expect(
        footerMapsUrl('Erode, Tamil Nadu'),
        'https://www.google.com/maps/search/?api=1&query=Erode%2C%20Tamil%20Nadu',
      );
    });

    test('defaults and live-preview texts follow the web', () {
      final d = FooterData(_footer());
      expect(d.gstin, kFooterDefaultGstin);
      expect(d.truckEnabled, isFalse);
      expect(d.truckAltText, kFooterDefaultTruckAlt);
      expect(d.previewCopyright(2026), '© 2026 RPC. {year} rights.'); // first {year} only
      expect(d.previewBottomBar, 'GSTIN: 33GDHPS2804C1ZT • IS 383:2016');
      expect(d.quickLinks.map((l) => l.label), ['About Us', 'Old Page', 'Careers']);
      expect(d.socialLinks.single.initials, 'YO');

      final empty = FooterData({
        'brand': {'companyName': 'Acme'},
      });
      expect(empty.previewCopyright(2026), '© 2026 Acme. All rights reserved.');
      expect(empty.copyrightText, kFooterDefaultCopyright);
      expect(empty.bottomBarEnabled, isTrue);
    });

    test('form bodies match the web modals', () {
      expect(
        footerOfficeBody(label: 'X', address: 'Addr', query: '', order: null, isHeadOffice: false, isActive: true),
        {'label': 'X', 'address': 'Addr', 'query': 'Addr', 'order': null, 'isHeadOffice': false, 'isActive': true},
      );
      expect(
        footerSocialBody(platform: 'twitter', label: '', url: 'u', order: 2, isActive: true)['label'],
        'Twitter / X',
      );
      final row = {'_id': 'q1', 'label': 'L', 'url': '/l', 'isActive': true};
      expect(footerToggleBody(row, false), {'_id': 'q1', 'label': 'L', 'url': '/l', 'isActive': false});
      final office = FooterOffice({'address': 'Addr', 'query': ''});
      expect(office.formQuery, 'Addr');
      expect(office.previewMapsUrl, footerMapsUrl('Addr'));
    });
  });

  group('footer screen', () {
    testWidgets('lists tabs, sorted quick links and toggles with the whole row', (tester) async {
      final api = await _pump(tester);

      expect(find.text('Footer Management'), findsOneWidget);
      expect(find.text('Quick Links · 3'), findsOneWidget);
      expect(find.text('Navigation & Information Links'), findsOneWidget);
      expect(find.text('Add Quick Link'), findsOneWidget);
      expect(find.byTooltip('Reset to Default'), findsOneWidget);
      expect(find.text('New Tab'), findsOneWidget);
      expect(find.text('Hidden'), findsOneWidget);
      final about = tester.getTopLeft(find.text('About Us')).dy;
      final careers = tester.getTopLeft(find.text('Careers')).dy;
      expect(about, lessThan(careers));

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      final (method, path, body) = api.calls.single;
      expect(method, 'PUT');
      expect(path, '/footer/quick-links/q0');
      expect(body, {'_id': 'q0', 'label': 'About Us', 'url': '/about', 'order': 0, 'isActive': false});
      expect(find.text('Quick link marked as inactive'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offices show head office / branch tags and the maps link', (tester) async {
      await _pump(tester);
      await _openTab(tester, 'Office Locations (Reach Us) · 2');

      expect(find.text('Branches & Reach Us Contacts'), findsOneWidget);
      expect(find.text('Head Office'), findsOneWidget);
      expect(find.text('Branch'), findsOneWidget);
      expect(find.text('No address specified'), findsOneWidget);
      expect(find.text('Test Google Maps Link'), findsOneWidget); // only Erode has a query
      expect(tester.takeException(), isNull);
    });

    testWidgets('live preview shows active rows and the bottom bar', (tester) async {
      await _pump(tester);
      await _openTab(tester, 'Live Preview');

      expect(find.text('Interactive Footer Preview'), findsOneWidget);
      expect(find.text('QUICK LINKS'), findsOneWidget);
      expect(find.text('About Us'), findsOneWidget);
      expect(find.text('Old Page'), findsNothing); // hidden link
      expect(find.text('YO'), findsOneWidget);
      expect(find.text('GSTIN: 33GDHPS2804C1ZT • IS 383:2016'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('view-only users get no add, reset or switch actions', (tester) async {
      await _pump(tester, user: _viewer);

      expect(find.text('About Us'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byTooltip('Reset to Default'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch).first).onChanged, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
