// Unit tests for the inventory and reports logic ported from the live web
// panel: the items filter (getInventoryService semantics), the KPI formulas,
// the dashboard figures, the permission rules, the report date presets and
// cell / tag / KPI colour rules, and the export rows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/theme/app_colors.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_models.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_screens.dart';
import 'package:rpc_builders_supply/features/staff/permissions.dart';
import 'package:rpc_builders_supply/features/staff/reports/reports_repository.dart';
import 'package:rpc_builders_supply/features/staff/reports/reports_screen.dart';
import 'package:rpc_builders_supply/features/staff/reports/table_kit.dart';
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';

StockItem item(Map<String, dynamic> raw) => StockItem(raw);
StockMovement move(Map<String, dynamic> raw) => StockMovement(raw);
Permissions perms(Map<String, dynamic> raw) => Permissions.of(AppUser(raw, SessionType.staff));

void main() {
  group('InventoryItemFilter (GET /inventory semantics)', () {
    final cement = item({
      '_id': 'a',
      'name': 'OPC Cement',
      'sku': 'CEM-1',
      'category': 'Cement',
      'inventoryType': 'Inward',
      'stockPoint': 'Main Yard',
      'status': 'Active',
    });
    final mixer = item({
      '_id': 'b',
      'name': 'Mixer',
      'itemId': 'TL-9',
      'category': 'Machinery',
      'inventoryType': 'Outward',
      'location': 'Erode Site',
      'status': 'Low Stock',
      'remarks': 'needs service',
    });
    final all = [cement, mixer];
    List<String> ids(InventoryItemFilter f) => f.apply(all).map((i) => i.id).toList();

    test('search is a case-insensitive regex over the eleven fields', () {
      expect(ids(const InventoryItemFilter(search: 'cem')), ['a']);
      expect(ids(const InventoryItemFilter(search: 'tl-9')), ['b']); // itemId
      expect(ids(const InventoryItemFilter(search: 'SERVICE')), ['b']); // remarks
      expect(ids(const InventoryItemFilter(search: 'erode')), ['b']); // location
      expect(ids(const InventoryItemFilter(search: 'opc|mixer')), ['a', 'b']);
      expect(ids(const InventoryItemFilter(search: '[')), isEmpty); // invalid regex → contains
    });

    test('category, type and status are exact; stock point matches stockPoint or location', () {
      expect(ids(const InventoryItemFilter(category: 'Cement')), ['a']);
      expect(ids(const InventoryItemFilter(category: 'cement')), isEmpty);
      expect(ids(const InventoryItemFilter(type: 'Outward')), ['b']);
      expect(ids(const InventoryItemFilter(status: 'Active')), ['a']);
      expect(ids(const InventoryItemFilter(status: 'active')), isEmpty);
      expect(ids(const InventoryItemFilter(stockPoint: 'erode')), ['b']);
      expect(ids(const InventoryItemFilter(stockPoint: 'main')), ['a']);
    });

    test('clear state and sheet count', () {
      expect(const InventoryItemFilter().isActive, isFalse);
      expect(const InventoryItemFilter(type: 'Inward').isActive, isTrue);
      expect(const InventoryItemFilter(type: 'Inward', category: 'Cement', status: 'Active').sheetCount, 2);
      expect(const InventoryItemFilter(category: 'Cement').copyWith(search: 'x').category, 'Cement');
    });
  });

  group('StockItem fallbacks and stock level', () {
    test('balance / opening fall back to each other only when missing', () {
      final noQty = item({'openingStock': 30});
      expect(noQty.balance, 30);
      expect(noQty.openingDisplay, 30);
      final noOpening = item({'quantity': 12});
      expect(noOpening.openingDisplay, 12);
      final zeroQty = item({'openingStock': 30, 'quantity': 0});
      expect(zeroQty.balance, 0);
    });

    test('valuation is totalCost, else unitPrice × quantity', () {
      expect(item({'totalCost': 900, 'unitPrice': 10, 'quantity': 5}).valuation, 900);
      expect(item({'unitPrice': 10, 'quantity': 5}).valuation, 50);
    });

    test('Low at or below min, else Reorder at or below the reorder level', () {
      expect(item({'quantity': 50, 'minStockLevel': 50, 'reorderLevel': 80}).stockLevel, 'Low');
      expect(item({'quantity': 70, 'minStockLevel': 50, 'reorderLevel': 80}).stockLevel, 'Reorder');
      expect(item({'quantity': 90, 'minStockLevel': 50, 'reorderLevel': 80}).stockLevel, '');
      expect(item({'quantity': 0}).stockLevel, ''); // no levels set
    });

    test('field fallbacks', () {
      final i = item({'itemId': 'X-1', 'itemName': 'Bolt', 'location': 'Shed', 'notes': 'n'});
      expect(i.sku, 'X-1');
      expect(i.name, 'Bolt');
      expect(i.stockPoint, 'Shed');
      expect(i.remarks, 'n');
      expect(i.inventoryType, 'Inward');
      expect(i.status, 'Active');
      expect(item({}).stockPoint, 'Main Yard');
      expect(item({'status': 'Available'}).isActive, isTrue);
      expect(item({'status': 'Low Stock'}).isActive, isFalse);
      expect(item({'gstRate': 18}).gstLabel, '18% GST');
    });
  });

  test('InventoryStats: /inventory/stats formulas', () {
    final s = InventoryStats.of([
      item({'inventoryType': 'Inward', 'quantity': 40, 'minStockLevel': 50, 'reorderLevel': 80, 'openingStock': 100}),
      item({'inventoryType': 'Outward', 'quantity': 70, 'minStockLevel': 50, 'reorderLevel': 80, 'openingStock': 5}),
      item({'quantity': 0}), // no type stored: counted as neither
    ]);
    expect(s.totalItems, 3);
    expect(s.inwardItems, 1);
    expect(s.outwardItems, 1);
    expect(s.lowStockCount, 1);
    expect(s.reorderCount, 2);
    expect(s.attention, 3);
    expect(s.totalOpeningStock, 105);
  });

  test('MovementStats and movement direction', () {
    final rows = [
      for (final t in movementTypes.where((t) => t != 'Stock Adjustment')) move({'movementType': t}),
      move({'movementType': 'Stock Adjustment'}),
    ];
    final s = MovementStats.of(rows);
    expect(s.total, rows.length);
    expect(s.inward, 2);
    expect(s.dispatches, 1);
    expect(s.maintenance, 2);
    expect(move({'movementType': 'Return from Site'}).sign, '+');
    expect(move({'movementType': 'Scrap / Disposal'}).sign, '−');
  });

  group('InventoryDashboardStats (k8)', () {
    final range = DatePresetValue(
      DatePreset.custom,
      DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 10)),
    );
    final stats = InventoryDashboardStats(
      range: range,
      items: [
        item({
          '_id': 'A',
          'createdAt': '2026-12-05T10:00:00',
          'category': 'Cement',
          'quantity': 10,
          'unitPrice': 100,
          'status': 'In Use',
          'location': 'Yard 1',
        }),
        item({'_id': 'B', 'createdAt': '2026-12-06T10:00:00', 'quantity': 0, 'totalCost': 3000, 'status': 'Available'}),
        item({
          '_id': 'C',
          'updatedAt': '2026-12-07T10:00:00',
          'category': 'Cement',
          'quantity': 5,
          'status': 'Low Stock',
          'location': 'Yard 1',
        }),
        item({'_id': 'D', 'createdAt': '2026-11-01T10:00:00', 'quantity': 99, 'unitPrice': 1000}),
        item({
          '_id': 'E',
          'createdAt': '2026-12-02T10:00:00',
          'category': 'Tools',
          'quantity': 2,
          'reorderLevel': 5,
          'unitPrice': 400,
          'status': 'Available',
          'condition': 'Needs Repair',
          'location': 'Yard 1',
        }),
      ],
      movements: [
        move({'_id': 'm1', 'date': '2026-12-03T09:00:00'}),
        move({'_id': 'm2', 'createdAt': '2026-12-04T09:00:00'}),
        move({'_id': 'm3', 'date': '2026-11-15T09:00:00'}),
      ],
    );

    test('filters by createdAt (else updatedAt) and date (else createdAt)', () {
      expect(stats.items.map((i) => i.id), ['A', 'B', 'C', 'E']);
      expect(stats.movements.map((m) => m.id), ['m1', 'm2']);
    });

    test('KPI figures', () {
      expect(stats.totalUnits, 17);
      expect(stats.totalValue, 4800);
      expect(stats.inUse, 1);
      expect(stats.available, 2);
      expect(stats.maintenance, 1);
      expect(stats.lowStock, 2); // C by status, E by reorder level
      expect(stats.utilization, 25);
      expect(stats.alerts, 3);
      expect(stats.healthSlices.length, 4);
    });

    test('categories by valuation with rounded shares', () {
      expect(stats.categories.map((c) => c.name), ['General Supplies', 'Cement', 'Tools']);
      expect(stats.categories.map((c) => c.percentage), [63, 21, 17]);
      expect(stats.categories[1].count, 2);
      expect(stats.categories[1].quantity, 15);
      expect(stats.categories.map((c) => c.color), dashboardPalette.take(3));
      // The web's chip filters on the raw category, so "General Supplies" lists nothing.
      expect(stats.catalog('General Supplies'), isEmpty);
      expect(stats.catalog('Cement').map((i) => i.id), ['A', 'C']);
    });

    test('locations count quantity, or 1 for an item without one', () {
      expect(stats.locations.map((l) => l.name), ['Central Yard / Unassigned', 'Yard 1']);
      expect(stats.locations.map((l) => l.count), [1, 17]);
      expect(stats.topAssets.map((i) => i.id), ['B', 'A', 'E', 'C']);
    });
  });

  group('InventoryAccess', () {
    test('super admin can do everything', () {
      final a = InventoryAccess(perms({'roleName': 'SuperAdmin'}));
      expect([
        a.canCreate,
        a.canUpdate,
        a.canDelete,
        a.canDeleteMovement,
        a.canAddMasters,
        a.canReadStats,
      ], everyElement(isTrue));
    });

    test('active staff may create / edit, but not delete, without rights', () {
      final a = InventoryAccess(perms({'_id': 'u'}));
      expect(a.canCreate, isTrue);
      expect(a.canUpdate, isTrue);
      expect(a.canDelete, isFalse);
      expect(a.canDeleteMovement, isFalse);
      expect(a.canAddMasters, isFalse);
      expect(a.canReadStats, isFalse);
      expect(InventoryAccess(perms({'isActive': false})).canCreate, isFalse);
    });

    test('submodule rights', () {
      Map<String, bool> acts({bool view = false, bool delete = false}) => {
        'view': view,
        'create': false,
        'update': false,
        'delete': delete,
      };
      final a = InventoryAccess(
        perms({
          'permissions': [
            {
              'module': 'inventory-management',
              'actions': acts(),
              'submodules': [
                {'key': 'inventory-items', 'actions': acts(delete: true)},
                {'key': 'inventory-dashboard', 'actions': acts(view: true)},
              ],
            },
          ],
        }),
      );
      expect(a.canDelete, isTrue);
      expect(a.canReadStats, isTrue);
      expect(a.canDeleteMovement, isFalse);
    });
  });

  group('reports (T6e)', () {
    String ymdOf(DateTime d) => '${d.year}-${d.month}-${d.day}';
    List<String> span(String preset, DateTime now) {
      final r = reportPresetRange(preset, now);
      return [ymdOf(r.start), ymdOf(r.end)];
    }

    test('date presets follow dayjs (weeks start on Sunday)', () {
      final mon = DateTime(2026, 12, 14, 15, 30);
      expect(span('Today', mon), ['2026-12-14', '2026-12-14']);
      expect(span('This Week', mon), ['2026-12-13', '2026-12-19']);
      expect(span('This Week', DateTime(2026, 12, 13)), ['2026-12-13', '2026-12-19']);
      expect(span('This Week', DateTime(2026, 12, 19)), ['2026-12-13', '2026-12-19']);
      expect(span('This Month', mon), ['2026-12-1', '2026-12-31']);
      expect(span('Last 30 Days', mon), ['2026-11-14', '2026-12-14']);
      expect(span('Last 6 Months', mon), ['2026-6-14', '2026-12-14']);
      expect(span('Last 6 Months', DateTime(2026, 8, 31)), ['2026-2-28', '2026-8-31']);
      expect(span('This Year', mon), ['2026-1-1', '2026-12-31']);
    });

    test('tag colours in the web order', () {
      const c = PanelColors.light;
      expect(reportTagColor(c, 'Inactive'), c.success); // "active" is checked first
      expect(reportTagColor(c, 'Delivered'), c.success);
      expect(reportTagColor(c, 'Pending'), const Color(0xFFEA580C));
      expect(reportTagColor(c, 'On Hold'), const Color(0xFFEA580C));
      expect(reportTagColor(c, 'Cancelled'), c.danger);
      expect(reportTagColor(c, 'In Transit'), c.info);
      expect(reportTagColor(c, 'Draft'), c.textMuted);
    });

    test('tag / money columns and cells', () {
      expect(reportIsTag('isActive'), isTrue);
      expect(reportIsTag('paymentStatus'), isTrue);
      expect(reportIsTag('name'), isFalse);
      expect(reportIsMoney('totalAmount'), isTrue);
      expect(reportIsMoney('unitPrice'), isTrue);
      expect(reportIsMoney('qty'), isFalse);
      expect(reportCell(null), '—');
      expect(reportCell(''), '—');
      expect(reportCell(0), '0');
      expect(reportCell(12.0), '12');
      expect(reportCell(false), 'false');
    });

    test('KPI colour map, else the next fallback colour', () {
      expect(reportKpiColor('#10B981', 3), const Color(0xFF16A34A));
      expect(reportKpiColor('#123456', 2), const Color(0xFFEA580C));
      expect(reportKpiColor('', 7), const Color(0xFF16A34A));
      expect(reportKpiIcon('Truck'), Icons.local_shipping_outlined);
      expect(reportKpiIcon('Nope'), Icons.pie_chart_outline_rounded);
      expect(ReportKpi({'value': 12.0}).value, '12');
    });

    test('the charts query leaves the search out', () {
      final q = ReportQuery(module: 'crm', reportType: 't', startDate: DateTime(2026, 12, 1), search: 'abc');
      expect(q.toQuery()['search'], 'abc');
      expect(q.toQuery(withSearch: false).containsKey('search'), isFalse);
      expect(q.toQuery()['startDate'], '2026-12-01');
    });
  });

  group('exports', () {
    test('jsString follows String(v)', () {
      expect(jsString(null), '');
      expect(jsString(3.0), '3');
      expect(jsString(2.5), '2.5');
      expect(jsString(true), 'true');
      expect(jsString({'name': 'X'}), 'X');
      expect(jsString({'fullName': 'Y'}), 'Y');
      expect(jsString(['a', 1]), 'a,1');
    });

    test('CSV cells are quoted only when needed', () {
      expect(csvCell('plain'), 'plain');
      expect(csvCell('a,b'), '"a,b"');
      expect(csvCell('say "hi"'), '"say ""hi"""');
      expect(csvCell('line\nbreak'), '"line\nbreak"');
      expect(
        csvText(
          ['A', 'B'],
          [
            [1, 'x,y'],
          ],
        ),
        'A,B\n1,"x,y"',
      );
    });

    test('inventory export row', () {
      final row = inventoryExportRow(
        item({'itemId': 'X-1', 'name': 'Bolt', 'location': 'Shed', 'quantity': 40, 'gstRate': 18, 'notes': 'n'}),
      );
      expect(row.length, inventoryExportHeaders.length);
      expect(row[0], 'X-1');
      expect(row[2], 'Inward');
      expect(row[8], 'Nos');
      expect(row[9], 'Shed');
      expect(row[10], 40); // opening falls back to the quantity
      expect(row[12], 0);
      expect(row[15], '18%');
      expect(row[16], 'n');
      expect(row[17], 'Active');
      expect(inventoryExportRow(item({'openingStock': 0, 'quantity': 4}))[10], 0);
      expect(inventoryExportRow(item({'gstLabel': 'GST 5%'}))[15], 'GST 5%');
    });

    test('movement export row', () {
      final row = movementExportRow(
        move({'date': '2026-12-01T10:00:00', 'material': 'Sand', 'movementType': 'Purchase Inward', 'quantity': 3}),
      );
      expect(row.length, movementExportHeaders.length);
      expect(row[0], '01 Dec 2026');
      expect(row.sublist(1, 6), ['Sand', '', 'Purchase Inward', 3, '']);
    });
  });

  test('company sourcing labels', () {
    expect(SourceCompany({'name': 'Acme', 'companyId': 'C-1'}).label, 'Acme (C-1)');
    expect(
      CompanyProduct({'name': 'Cement', 'brand': 'Ramco', 'rate': 380, 'unit': 'Bags', 'quantityAvailable': 20}).label,
      'Cement [Ramco] — ₹380/Bags (20 available)',
    );
  });
}
