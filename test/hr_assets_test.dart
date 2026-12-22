import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_widgets.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';

// Pure logic of the Asset Management port (web: hrmanagement/Assets.jsx).

HrAsset _asset(
  String id, {
  String name = 'Laptop',
  String status = 'Available',
  String condition = 'Good',
  Map<String, dynamic> extra = const {},
}) => HrAsset({
  '_id': 'mongo-$id',
  'assetId': id,
  'assetName': name,
  'assetCategory': 'Laptop',
  'brand': 'Dell',
  'model': 'Latitude',
  'serialNumber': 'SN-$id',
  'assetStatus': status,
  'assetCondition': condition,
  'purchaseCost': 50000,
  ...extra,
});

DamageFineRow _fine(Map<String, dynamic> raw) => DamageFineRow({'_id': 'f-${raw['damageId']}', ...raw});

void main() {
  group('codes', () {
    test('nextPrefixedCode takes max digits + 1, padded to 3', () {
      expect(nextPrefixedCode(['AST-001', 'AST-009', 'AST-004'], 'AST'), 'AST-010');
      expect(nextPrefixedCode(const [], 'DMG'), 'DMG-001');
      expect(nextPrefixedCode(['FIN-120', 'x'], 'FIN'), 'FIN-121');
    });

    test('monthKey is YYYY-MM', () {
      expect(monthKey(DateTime(2026, 3, 9)), '2026-03');
      expect(monthKey(DateTime(2026, 12)), '2026-12');
    });
  });

  group('filters', () {
    final fields = assetFilterFields(
      employeeOptions: const [('A B (EMP-1)', 'EMP-1')],
      categoryOptions: const ['Laptop', 'Mobile'],
    );
    final assets = [
      _asset('AST-001', name: 'Dell Latitude'),
      _asset('AST-002', name: 'iPhone', status: 'Allocated', extra: {'assetCategory': 'Mobile', 'employeeId': 'EMP-1'}),
      _asset('AST-003', name: 'Router', status: 'Lost'),
      _asset('AST-004', name: 'Monitor', condition: 'Not Working'),
    ];

    test('search matches id, name, brand, model and serial', () {
      expect(filterAssets(assets, search: 'iphone', conditions: const [], fields: fields).map((a) => a.assetId), [
        'AST-002',
      ]);
      expect(filterAssets(assets, search: 'sn-ast-003', conditions: const [], fields: fields).map((a) => a.assetId), [
        'AST-003',
      ]);
      expect(filterAssets(assets, search: '  ', conditions: const [], fields: fields), hasLength(4));
    });

    test('select conditions match exactly, text conditions by contains', () {
      final byCategory = filterAssets(
        assets,
        search: '',
        conditions: const [FilterCondition('assetCategory', 'mobile')],
        fields: fields,
      );
      expect(byCategory.map((a) => a.assetId), ['AST-002']);
      final byName = filterAssets(
        assets,
        search: '',
        conditions: const [FilterCondition('assetName', 'o')],
        fields: fields,
      );
      expect(byName.map((a) => a.assetId), ['AST-002', 'AST-003', 'AST-004']);
      final byEmployee = filterAssets(
        assets,
        search: '',
        conditions: const [FilterCondition('employeeId', 'EMP-1')],
        fields: fields,
      );
      expect(byEmployee.map((a) => a.assetId), ['AST-002']);
    });

    test('damage status: Damaged / Not Working condition or Lost status', () {
      List<String> ids(String v) => filterAssets(
        assets,
        search: '',
        conditions: [FilterCondition('damageStatus', v)],
        fields: fields,
      ).map((a) => a.assetId).toList();
      expect(ids('Damaged'), ['AST-003', 'AST-004']);
      expect(ids('No Damage'), ['AST-001', 'AST-002']);
    });

    test('empty conditions are ignored; all conditions must hold', () {
      expect(
        filterAssets(assets, search: '', conditions: const [FilterCondition('assetName', '')], fields: fields),
        hasLength(4),
      );
      expect(
        filterAssets(
          assets,
          search: '',
          conditions: const [FilterCondition('assetName', 'lat'), FilterCondition('assetStatus', 'available')],
          fields: fields,
        ).map((a) => a.assetId),
        ['AST-001'],
      );
    });

    test('request / return / damage haystacks', () {
      final requests = [
        AssetRequestRow({'assetRequestId': 'AR-1', 'employeeName': 'Ravi', 'reason': 'New joiner'}),
        AssetRequestRow({'requestId': 'REQ-7', 'employeeName': 'Mala', 'assetName': 'Mouse'}),
      ];
      expect(filterRequests(requests, 'joiner').single.requestCode, 'AR-1');
      expect(filterRequests(requests, 'req-7').single.employeeName, 'Mala');

      final returns = [
        AssetReturnRow({'returnId': 'RET-1', 'allocationId': 'ALC-9', 'serialNumber': 'X1'}),
        AssetReturnRow({'returnId': 'RET-2', 'assetName': 'Phone'}),
      ];
      expect(filterReturns(returns, 'alc-9').single.returnId, 'RET-1');

      final damages = [
        _fine({'damageId': 'DMG-1', 'damageType': 'Screen Damage', 'fineId': 'FIN-1', 'recoveryId': 'REC-1'}),
        _fine({'damageId': 'DMG-2', 'damageType': 'Lost'}),
      ];
      expect(filterDamages(damages, 'screen').single.damageId, 'DMG-1');
      expect(filterDamages(damages, ''), hasLength(2));
      // Fines are the damage records that carry a fine ID.
      expect(filterFines(damages, '').map((f) => f.damageId), ['DMG-1']);
      expect(filterFines(damages, 'rec-1'), hasLength(1));
      expect(filterFines(damages, 'dmg-2'), isEmpty);
    });
  });

  group('history', () {
    final allocations = [
      AssetAllocationRow({
        '_id': 'a1',
        'allocationId': 'ALC-1',
        'assetId': 'AST-001',
        'assetName': 'Laptop',
        'employeeName': 'Ravi',
        'allocationDate': '2026-03-05',
        'status': 'Returned',
        'conditionAtAllocation': 'New',
      }),
      AssetAllocationRow({
        'allocationId': 'ALC-2',
        'assetId': 'AST-002',
        'assetName': 'Phone',
        'employeeName': 'Mala',
        'allocationDate': '2026-04-20',
        'status': 'Active',
      }),
    ];
    final returns = [
      AssetReturnRow({'allocationId': 'ALC-1', 'returnDate': '2026-03-30', 'returnCondition': 'Fair'}),
      AssetReturnRow({'allocationId': 'ALC-1', 'returnDate': '2026-04-01', 'returnCondition': 'Damaged'}),
    ];
    final damages = [
      _fine({
        'damageId': 'DMG-1',
        'assetId': 'AST-001',
        'damageType': 'Physical Damage',
        'approvedRecoveryAmount': 1200,
      }),
      _fine({'damageId': 'DMG-2', 'assetId': 'AST-001', 'damageType': 'Lost'}),
    ];
    final assets = [_asset('AST-001', status: 'Under Maintenance')];
    final rows = buildAssetHistory(allocations: allocations, returns: returns, damages: damages, assets: assets);

    test('joins the last return, first damage and asset status', () {
      final h = rows.first;
      expect(h.id, 'a1');
      expect(h.returnDate, '2026-04-01');
      expect(h.returnCondition, 'Damaged');
      expect(h.previousEmployee, 'Ravi');
      expect(h.currentEmployee, '—');
      expect(h.allocationCondition, 'New');
      expect(h.damageHistory, 'Physical Damage (DMG-1)');
      expect(h.hasDamage, isTrue);
      expect(h.recoveryAmount, 1200);
      expect(h.assetStatus, 'Under Maintenance');
    });

    test('defaults when nothing joins', () {
      final h = rows[1];
      expect(h.id, 'ALC-2');
      expect(h.returnDate, '');
      expect(h.returnCondition, '—');
      expect(h.previousEmployee, '—');
      expect(h.currentEmployee, 'Mala');
      expect(h.allocationCondition, 'Good');
      expect(h.damageHistory, 'None');
      expect(h.hasDamage, isFalse);
      expect(h.recoveryAmount, 0);
      expect(h.assetStatus, 'Active');
    });

    test('allocation-date range and search', () {
      final march = DateTimeRange(start: DateTime(2026, 3, 1), end: DateTime(2026, 3, 31));
      expect(filterHistory(rows, search: '', allocationRange: march).map((h) => h.assetId), ['AST-001']);
      expect(filterHistory(rows, search: 'dmg-1').map((h) => h.assetId), ['AST-001']);
      expect(filterHistory(rows, search: 'none').map((h) => h.assetId), ['AST-002']);
    });

    test('dayInRange compares whole days; unparsable dates pass', () {
      final r = DateTimeRange(start: DateTime(2026, 5, 1), end: DateTime(2026, 5, 31));
      expect(dayInRange('2026-05-31T18:00:00', r), isTrue);
      expect(dayInRange('2026-06-01', r), isFalse);
      expect(dayInRange('not a date', r), isTrue);
    });
  });

  group('KPIs', () {
    test('counts by status; pending recovery sums approved open balances', () {
      final assets = [
        _asset('A1'),
        _asset('A2'),
        _asset('A3', status: 'Allocated'),
        _asset('A4', status: 'Under Maintenance'),
        _asset('A5', status: 'Retired'),
      ];
      final fines = [
        _fine({
          'damageId': 'D1',
          'approvalStatus': 'Approved',
          'recoveryStatus': 'In Progress',
          'remainingBalance': 1500,
        }),
        _fine({
          'damageId': 'D2',
          'approvalStatus': 'Approved',
          'recoveryStatus': 'Fully Recovered',
          'remainingBalance': 900,
        }),
        _fine({'damageId': 'D3', 'approvalStatus': 'Approved', 'recoveryStatus': 'Waived', 'remainingBalance': 700}),
        _fine({'damageId': 'D4', 'approvalStatus': 'Pending', 'recoveryStatus': 'Pending', 'remainingBalance': 400}),
        _fine({'damageId': 'D5', 'approvalStatus': 'Approved', 'recoveryStatus': 'Pending', 'remainingBalance': '250'}),
      ];
      final k = AssetKpis.of(assets, fines);
      expect(k.totalAssets, 5);
      expect(k.availableCount, 2);
      expect(k.allocatedCount, 1);
      expect(k.maintenanceCount, 1);
      expect(k.pendingRecoveryAmount, 1750);
    });
  });

  group('recent activities', () {
    test('first four of each kind, newest first, stable, max ten', () {
      final allocations = [
        for (var i = 1; i <= 5; i++)
          AssetAllocationRow({
            'allocationId': 'ALC-$i',
            'assetName': 'A$i',
            'assetId': 'AST-$i',
            'employeeName': 'E',
            'allocationDate': '2026-01-0$i',
          }),
      ];
      final returns = [
        AssetReturnRow({
          'returnId': 'RET-1',
          'assetName': 'R',
          'employeeName': 'E',
          'verificationStatus': 'Verified',
          'returnDate': '2026-02-01',
        }),
        AssetReturnRow({
          'returnId': 'RET-2',
          'assetName': 'R',
          'employeeName': 'E',
          'verificationStatus': 'Pending Verification',
          'returnDate': '2026-01-04',
        }),
      ];
      final damages = [
        for (var i = 1; i <= 5; i++)
          _fine({
            'damageId': 'DMG-$i',
            'assetName': 'D',
            'damageType': 'Lost',
            'employeeName': 'E',
            'damageDate': '2026-01-1$i',
          }),
      ];
      final items = recentAssetActivities(allocations: allocations, returns: returns, damages: damages);
      expect(items, hasLength(10));
      expect(items.first.key, 'ret-RET-1');
      expect(items.first.color, tagSuccess);
      expect(items.map((e) => e.key), isNot(contains('alc-ALC-5')));
      expect(items.map((e) => e.key), isNot(contains('dmg-DMG-5')));
      // Same date: the allocation comes first (stable sort, allocations listed first).
      final tie = items.indexWhere((e) => e.key == 'alc-ALC-4');
      expect(items[tie + 1].key, 'ret-RET-2');
      expect(items[tie + 1].color, tagOrange);
      expect(items.firstWhere((e) => e.type == 'Damage').text, 'DMG-4: D — Lost (E)');
    });
  });

  group('categories & permissions', () {
    test('merge keeps defaults first, drops "other" and duplicates', () {
      final merged = mergeAssetCategories(
        assets: [
          _asset('A1', extra: {'assetCategory': ' Drone '}),
          _asset('A2', extra: {'assetCategory': 'Other'}),
        ],
        dbCategories: const ['Printer', 'Laptop'],
        sessionCategories: const ['Drone'],
      );
      expect(merged.take(assetCategories.length), assetCategories);
      expect(merged.where((c) => c == 'Laptop'), hasLength(1));
      expect(merged.where((c) => c == 'Drone'), hasLength(1));
      expect(merged, isNot(contains('Other')));
    });

    test('canAddAssetCategory: super admin, HR designation or HR role', () {
      expect(canAddAssetCategory(isSuperAdmin: true, normDesignation: '', roleName: ''), isTrue);
      expect(canAddAssetCategory(isSuperAdmin: false, normDesignation: 'HR', roleName: ''), isTrue);
      expect(canAddAssetCategory(isSuperAdmin: false, normDesignation: '', roleName: ' H-R '), isTrue);
      expect(canAddAssetCategory(isSuperAdmin: false, normDesignation: '', roleName: 'h_r'), isTrue);
      expect(canAddAssetCategory(isSuperAdmin: false, normDesignation: 'Accounts', roleName: 'Staff'), isFalse);
    });

    test('employee labels', () {
      final e = Employee({'firstName': 'Ravi', 'lastName': 'Kumar', 'employeeId': 'EMP-7'});
      expect(assetEmployeeLabel(e), 'Ravi Kumar (EMP-7)');
      expect(assetEmployeeFullName(e), 'Ravi Kumar');
    });
  });

  group('payloads', () {
    test('asset save payload', () {
      final p = assetSavePayload(
        assetId: 'AST-010',
        assetName: 'Dell',
        assetCategory: 'Laptop',
        brand: 'Dell',
        model: 'L5440',
        serialNumber: 'SN',
        purchaseDate: DateTime(2026, 1, 15),
        purchaseCost: '45,000',
        warrantyExpiryDate: null,
        assetCondition: 'New',
        assetStatus: 'Available',
        imageName: 'pic.png',
        description: '',
      );
      expect(p['purchaseDate'], '2026-01-15');
      expect(p['purchaseCost'], 45000);
      expect(p['warrantyExpiryDate'], '');
      expect(p['assetImage'], 'pic.png');
      final noCategory = assetSavePayload(
        assetId: 'A',
        assetName: 'n',
        assetCategory: null,
        brand: '',
        model: '',
        serialNumber: '',
        purchaseDate: null,
        purchaseCost: '',
        warrantyExpiryDate: null,
        assetCondition: null,
        assetStatus: null,
        imageName: '',
        description: '',
      );
      expect(noCategory.containsKey('assetCategory'), isFalse);
      expect(noCategory.containsKey('assetStatus'), isFalse);
      expect(noCategory['purchaseCost'], 0);
    });

    test('request, return and damage payloads', () {
      expect(
        approveAllocatePayload(
          assetId: 'AST-1',
          conditionAtAllocation: 'Good',
          accessoriesProvided: 'Bag',
          remarks: 'ok',
        ),
        {'assetId': 'AST-1', 'conditionAtAllocation': 'Good', 'accessoriesProvided': 'Bag', 'remarks': 'ok'},
      );
      expect(verifyReturnPayload(status: 'Rejected', condition: 'Missing', remarks: ''), {
        'verificationStatus': 'Rejected',
        'returnCondition': 'Missing',
        'verificationRemarks': '',
      });
      final d = damagePayload(
        assetId: 'AST-1',
        employeeId: 'EMP-1',
        damageType: 'Lost',
        damageDate: DateTime(2026, 2, 3),
        assetCondition: 'Damaged',
        description: 'Dropped',
      );
      expect(d['damageDate'], '2026-02-03');
      expect(d['damageDescription'], 'Dropped');
    });

    test('assessment and fine payloads', () {
      final a = assessmentPayload(
        repairCost: '1200',
        replacementCost: '0',
        estimatedRecoveryAmount: '600.5',
        responsibility: 'Partially Responsible',
        remarks: 'r',
      );
      expect(a['repairCost'], 1200);
      expect(a['estimatedRecoveryAmount'], 600.5);
      expect(a['employeeResponsibility'], 'Partially Responsible');

      final withRemarks = finePayload(
        approvedRecoveryAmount: '1000',
        currentMonthDeduction: '250',
        recoveryMethod: 'Salary Deduction',
        remarks: 'Four months',
        fineReason: 'Lost (DMG-1)',
      );
      expect(withRemarks['assessmentRemarks'], 'Four months');
      expect(withRemarks['currentMonthDeduction'], 250);
      final noRemarks = finePayload(
        approvedRecoveryAmount: '1000',
        currentMonthDeduction: '1000',
        recoveryMethod: 'Direct Payment',
        remarks: '',
        fineReason: 'Lost (DMG-1)',
      );
      expect(noRemarks['assessmentRemarks'], 'Lost (DMG-1)');
    });

    test('approve fine payload carries amount and method', () {
      final r = _fine({'damageId': 'D', 'approvedRecoveryAmount': 800, 'recoveryMethod': 'Installment Deduction'});
      expect(approveFinePayload(r), {
        'approvalStatus': 'Approved',
        'approvedRecoveryAmount': 800,
        'recoveryMethod': 'Installment Deduction',
      });
      expect(approveFinePayload(_fine({'damageId': 'D'})).containsKey('recoveryMethod'), isFalse);
    });
  });

  group('recovery installment', () {
    test('default is min(monthly deduction || balance, balance)', () {
      expect(defaultInstallment(_fine({'damageId': 'D', 'currentMonthDeduction': 300, 'remainingBalance': 1000})), 300);
      expect(
        defaultInstallment(_fine({'damageId': 'D', 'currentMonthDeduction': 1500, 'remainingBalance': 1000})),
        1000,
      );
      expect(defaultInstallment(_fine({'damageId': 'D', 'remainingBalance': 450})), 450);
    });

    test('clamped to 1 … balance (999999 without a balance)', () {
      final r = _fine({'damageId': 'D', 'remainingBalance': 1000});
      expect(clampInstallment(0, r), 1);
      expect(clampInstallment(2500, r), 1000);
      expect(clampInstallment(400, r), 400);
      expect(clampInstallment(2000000, _fine({'damageId': 'D'})), 999999);
    });
  });

  group('date presets', () {
    test('FromToDatePicker presets', () {
      final p = fromToPresets(DateTime(2026, 2, 10, 15));
      expect(p.map((e) => e.$1), ['Today', 'Last 7 Days', 'This Month', 'Last 30 Days', 'Last 45 Days']);
      expect(p[0].$2.start, DateTime(2026, 2, 10));
      expect(p[1].$2.start, DateTime(2026, 2, 4));
      expect(p[2].$2.start, DateTime(2026, 2, 1));
      expect(p[2].$2.end, DateTime(2026, 2, 28));
      expect(p[3].$2.start, DateTime(2026, 1, 12));
      expect(p[4].$2.start, DateTime(2025, 12, 28));
    });
  });

  group('tags', () {
    test('status colours', () {
      expect(requestStatusColor('Issued'), tagSuccess);
      expect(requestStatusColor('Rejected'), tagError);
      expect(requestStatusColor('Pending'), tagOrange);
      expect(returnConditionColor('Fair'), tagSuccess);
      expect(returnConditionColor('Missing'), tagError);
    });
  });
}
