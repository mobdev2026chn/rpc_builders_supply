import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_screen.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/assets_widgets.dart';
import 'package:rpc_builders_supply/features/staff/hr/assets/employee_id_cards_tab.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/settings/settings_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
        stockCount: 5,
        imageName: 'pic.png',
        description: '',
      );
      expect(p['purchaseDate'], '2026-01-15');
      expect(p['purchaseCost'], 45000);
      expect(p['warrantyExpiryDate'], '');
      expect(p['stockCount'], 5);
      expect(p['assetImage'], 'pic.png');

      final allocatedAsset = HrAsset({'assetId': 'AST-008', 'assetStatus': 'Allocated'});
      expect(allocatedAsset.stockCount, 1);
      expect(allocatedAsset.allocatedCount, 1);
      expect(allocatedAsset.availableCount, 0);
      expect(allocatedAsset.isAllocatable, isFalse);

      final multiAsset = HrAsset({'assetId': 'AST-009', 'assetStatus': 'Allocated', 'stockCount': 5, 'allocatedCount': 2});
      expect(multiAsset.availableCount, 3);
      expect(multiAsset.isAllocatable, isTrue);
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

  group('employee id cards models and payloads', () {
    test('parses EmployeeIdCardRow, populated refs, QR payload, and status colors', () {
      final card = EmployeeIdCardRow({
        '_id': 'cid1',
        'cardNumber': 'RPC-IDC-0001',
        'employeeRef': {'_id': 'emp1', 'employeeId': 'EMP-1001', 'name': 'SHARMILI.N'},
        'employeeId': 'EMP-1001',
        'employeeName': 'SHARMILI.N',
        'designation': 'E-COMMERCE EXECUTIVE',
        'department': 'E-COMMERCE',
        'branch': 'Head Office',
        'issueDate': '2026-12-30',
        'cardStatus': 'Active',
        'issueType': 'First Issue',
        'history': [
          {'action': 'Allocated', 'date': '2026-12-30', 'performedByName': 'Super Admin', 'remarks': 'Initial card'},
        ],
      });

      expect(card.id, 'cid1');
      expect(card.cardNumber, 'RPC-IDC-0001');
      expect(card.employeeRefId, 'emp1');
      expect(card.employeeName, 'SHARMILI.N');
      expect(card.qrPayloadJson, contains('"cardNumber":"RPC-IDC-0001"'));
      expect(card.history.single.action, 'Allocated');
      expect(idCardStatusColor('Active'), tagSuccess);
      expect(idCardStatusColor('Returned'), tagProcessing);
      expect(idCardStatusColor('Damaged'), tagWarning);
      expect(idCardStatusColor('Lost'), tagError);
      expect(idCardStatusColor('Deactivated'), tagDefault);
    });

    test('filters ID cards by search and status', () {
      final rows = [
        EmployeeIdCardRow({
          '_id': 'c1',
          'cardNumber': 'RPC-IDC-0001',
          'employeeId': 'EMP-1001',
          'employeeName': 'SHARMILI.N',
          'branch': 'Madurai',
          'cardStatus': 'Active',
        }),
        EmployeeIdCardRow({
          '_id': 'c2',
          'cardNumber': 'RPC-IDC-0002',
          'employeeId': 'EMP-1002',
          'employeeName': 'Arun Kumar',
          'branch': 'Chennai',
          'cardStatus': 'Returned',
        }),
      ];

      expect(filterEmployeeIdCards(rows).length, 2);
      expect(filterEmployeeIdCards(rows, search: 'rpc-idc-0001').single.id, 'c1');
      expect(filterEmployeeIdCards(rows, search: 'chennai').single.id, 'c2');
      expect(filterEmployeeIdCards(rows, status: 'Returned').single.id, 'c2');
      expect(filterEmployeeIdCards(rows, search: 'sharmili', status: 'Returned'), isEmpty);
    });

    test('parses company branding with fallbacks', () {
      final brand = parseCompanyBrandInfo({
        'settings': {
          'companyName': 'RPC BUILDERS PVT LTD',
          'companyTagline': 'Quality Aggregates',
          'addressLine1': '12 Main Rd',
          'city': 'Madurai',
          'pincode': '625001',
          'phone': '9876543210',
        },
      });
      expect(brand.companyName, 'RPC BUILDERS PVT LTD');
      expect(brand.tagline, 'Quality Aggregates');
      expect(brand.address, '12 Main Rd, Madurai, 625001');
      expect(brand.phone, '9876543210');

      final fallback = parseCompanyBrandInfo({});
      expect(fallback.companyName, 'RPC BUILDER SUPPLY');
      expect(fallback.tagline, 'Build Your Constructions');
    });

    test('builds Allocate, Update, Return and Reissue payloads', () {
      final alloc = allocateIdCardPayload(
        employeeRefId: 'e1',
        issueDate: DateTime(2026, 12, 30),
        expiryDate: DateTime(2027, 12, 30),
        remarks: 'New joiner',
      );
      expect(alloc, {
        'employeeRefId': 'e1',
        'issueDate': '2026-12-30',
        'expiryDate': '2027-12-30',
        'remarks': 'New joiner',
      });

      final upd = updateIdCardPayload(expiryDate: null, remarks: 'Extended');
      expect(upd, {'expiryDate': null, 'remarks': 'Extended'});

      final retGood = returnIdCardPayload(
        returnDate: DateTime(2026, 12, 31),
        cardCondition: 'Good',
        returnReason: 'Resignation',
      );
      expect(retGood.containsKey('fineAmount'), isFalse);

      final retLost = returnIdCardPayload(
        returnDate: DateTime(2026, 12, 31),
        cardCondition: 'Lost',
        returnReason: 'Misplaced',
        fineAmount: 250,
        recoveryMethod: 'Salary Deduction',
      );
      expect(retLost['fineAmount'], 250);
      expect(retLost['recoveryMethod'], 'Salary Deduction');

      final reissueRep = reissueIdCardPayload(
        reissueReason: 'Replacement',
        reissueDate: DateTime(2026, 12, 31),
      );
      expect(reissueRep.containsKey('fineAmount'), isFalse);

      final reissueDamaged = reissueIdCardPayload(
        reissueReason: 'Damaged',
        reissueDate: DateTime(2026, 12, 31),
        fineAmount: 150,
        recoveryMethod: 'Direct Payment',
      );
      expect(reissueDamaged['fineAmount'], 150);
      expect(reissueDamaged['recoveryMethod'], 'Direct Payment');
    });
  });

  group('EmployeeIdCardsTab & AssetsScreen 6th tab', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('AssetsScreen displays Stock (Avail / Total), Stock Count in Add New Asset, and 6th ID Cards tab', (tester) async {
      final repo = _FakeIdCardHrRepository();
      await _pumpAssetsApp(tester, const AssetsScreen(), repo: repo, width: 1080);

      // Asset Master shows Stock (Avail / Total) pills like web.
      expect(find.text('Stock (Avail / Total)'), findsNWidgets(2));
      expect(find.text('0/1 (1 out)'), findsOneWidget);
      expect(find.text('3/3'), findsOneWidget);

      // Open Add New Asset form -> shows Stock Count field defaulting to 1.
      await tester.tap(find.text('Add Asset'));
      await tester.pumpAndSettle();
      expect(find.text('Stock Count *'), findsOneWidget);
      expect(find.text('Digits only (0-9)'), findsOneWidget);
      Navigator.of(tester.element(find.text('Stock Count *'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('Employee ID Cards'), findsOneWidget);
      await tester.ensureVisible(find.text('Employee ID Cards'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Employee ID Cards'));
      await tester.pumpAndSettle();

      expect(find.text('RPC-IDC-0001'), findsOneWidget);
      expect(find.text('SHARMILI.N'), findsOneWidget);
      expect(find.text('Allocate ID Card'), findsOneWidget);
    });

    testWidgets('EmployeeIdCardsTab renders cleanly on 320px width and supports search/preview/return/reissue/allocate', (
      tester,
    ) async {
      final repo = _FakeIdCardHrRepository();
      var reloaded = 0;

      await _pumpAssetsApp(
        tester,
        Scaffold(
          body: EmployeeIdCardsTab(
            cards: repo.cards.map(EmployeeIdCardRow.new).toList(),
            employees: repo.empList,
            companyInfo: const CompanyBrandInfo(),
            repo: repo,
            canCreate: true,
            canUpdate: true,
            onReload: () async => reloaded++,
            onRefresh: () async {},
          ),
        ),
        repo: repo,
        width: 832, // 832 / 2.6 = 320 logical dp
      );

      expect(find.text('RPC-IDC-0001'), findsOneWidget);
      expect(find.text('Preview'), findsOneWidget);

      // Search filtering
      await tester.enterText(find.byType(TextField), 'NO-MATCH-XYZ');
      await tester.pump();
      expect(find.text('No Employee ID Cards found'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.text('RPC-IDC-0001'), findsOneWidget);

      // Open CR80 Preview sheet
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(find.text('FRONT SIDE (PVC CR80 — 85.6 × 54 mm)'), findsOneWidget);
      expect(find.text('BACK SIDE (VERIFICATION & DETAILS)'), findsOneWidget);
      expect(find.text('EMPLOYEE ID'), findsOneWidget);
      expect(find.text('CARD NO: RPC-IDC-0001'), findsOneWidget);
      expect(find.text('Company Address'), findsOneWidget);
      expect(find.text('Scan to Verify'), findsOneWidget);
      expect(find.text('Save PNG'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Open History sheet via menu
      await tester.tap(find.byTooltip('ID Card actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Employee Card History'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cards Issued'), findsOneWidget);
      expect(find.textContaining('Audit Timeline'), findsOneWidget);
      Navigator.of(tester.element(find.textContaining('Audit Timeline'))).pop();
      await tester.pumpAndSettle();

      // Return card as Lost with fine
      await tester.tap(find.byTooltip('ID Card actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Return ID Card'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lost').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Return Reason *'), 'Lost in transit');
      await tester.enterText(find.widgetWithText(TextFormField, 'Fine Amount (₹)'), '300');
      await tester.tap(find.text('Confirm Return'));
      await tester.pumpAndSettle();
      expect(repo.lastReturnBody?['cardCondition'], 'Lost');
      expect(repo.lastReturnBody?['fineAmount'], 300);
      expect(reloaded, 1);

      // Allocate a new card for second employee and verify preview auto-opens
      await tester.tap(find.text('Allocate ID Card'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose active employee...').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Arun Kumar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Allocate ID Card').last);
      await tester.pumpAndSettle();
      expect(repo.lastAllocateBody?['employeeRefId'], 'emp2');
      expect(reloaded, 2);
      expect(find.text('CARD NO: RPC-IDC-0002'), findsOneWidget);
    });
  });
}

class _FakeAuthController extends AuthController {
  _FakeAuthController() : super(ApiClient(), SessionStore());
}

class _FakeSettingsRepository extends SettingsRepository {
  _FakeSettingsRepository() : super(ApiClient());

  @override
  Future<Json> invoice() async => {'companyName': 'RPC BUILDER SUPPLY', 'tagline': 'Build Your Constructions'};
}

class _FakeIdCardHrRepository extends HrRepository {
  _FakeIdCardHrRepository() : super(ApiClient());

  Json? lastAllocateBody;
  Json? lastUpdateBody;
  Json? lastReturnBody;
  Json? lastReissueBody;

  final List<Json> cards = [
    {
      '_id': 'cid1',
      'cardNumber': 'RPC-IDC-0001',
      'employeeRef': 'emp1',
      'employeeId': 'EMP-1001',
      'employeeName': 'SHARMILI.N',
      'designation': 'E-COMMERCE EXECUTIVE',
      'department': 'E-COMMERCE',
      'branch': 'E-COMMERCE',
      'issueDate': '2026-12-30',
      'cardStatus': 'Active',
      'issueType': 'First Issue',
      'history': [
        {'action': 'Allocated', 'date': '2026-12-30', 'performedByName': 'Super Admin', 'remarks': 'Initial card'},
      ],
    },
  ];

  final List<Employee> empList = [
    Employee({'_id': 'emp1', 'employeeId': 'EMP-1001', 'name': 'SHARMILI.N', 'designation': 'E-COMMERCE EXECUTIVE', 'employmentStatus': 'Active'}),
    Employee({'_id': 'emp2', 'employeeId': 'EMP-1002', 'name': 'Arun Kumar', 'designation': 'Sales Executive', 'employmentStatus': 'Active'}),
  ];

  @override
  Future<List<Json>> hrAssets([Map<String, dynamic>? params]) async => const [
    {
      '_id': 'a8',
      'assetId': 'AST-008',
      'assetName': 'Lenovo PC',
      'assetCategory': 'Desktop',
      'brand': 'Lenovo',
      'model': 'PC',
      'serialNumber': 'vd33r',
      'purchaseDate': '2026-12-20',
      'purchaseCost': 50000,
      'assetCondition': 'New',
      'assetStatus': 'Allocated',
      'stockCount': 1,
      'allocatedCount': 1,
      'availableCount': 0,
    },
    {
      '_id': 'a9',
      'assetId': 'AST-009',
      'assetName': 'Dell Latitude 5440',
      'assetCategory': 'Laptop',
      'brand': 'Dell',
      'model': 'Latitude',
      'serialNumber': 'DL-1',
      'purchaseDate': '2026-12-22',
      'purchaseCost': 68500,
      'assetCondition': 'New',
      'assetStatus': 'Available',
      'stockCount': 3,
      'allocatedCount': 0,
      'availableCount': 3,
    },
  ];

  @override
  Future<List<Json>> hrAssetRequests([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> assetAllocations([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> assetReturns([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Json>> assetDamagesFines([Map<String, dynamic>? params]) async => const [];

  @override
  Future<List<Employee>> employees([Map<String, dynamic>? params]) async => empList;

  @override
  Future<Json> hrCustomOptions() async => const {'customAssetCategories': []};

  @override
  Future<List<Json>> employeeIdCards([Map<String, dynamic>? params]) async => cards;

  @override
  Future<Json> employeeIdCardById(String id) async => {
    'idCard': cards.first,
    'employeeHistory': cards,
  };

  @override
  Future<Json> allocateEmployeeIdCard(Json body) async {
    lastAllocateBody = body;
    return {
      'idCard': {
        '_id': 'cid2',
        'cardNumber': 'RPC-IDC-0002',
        'employeeRef': body['employeeRefId'],
        'employeeId': 'EMP-1002',
        'employeeName': 'Arun Kumar',
        'designation': 'Sales Executive',
        'issueDate': body['issueDate'],
        'cardStatus': 'Active',
        'issueType': 'First Issue',
      },
    };
  }

  @override
  Future<Json> updateEmployeeIdCard(String id, Json body) async {
    lastUpdateBody = body;
    return {'idCard': cards.first};
  }

  @override
  Future<Json> returnEmployeeIdCard(String id, Json body) async {
    lastReturnBody = body;
    return {'idCard': cards.first};
  }

  @override
  Future<Json> reissueEmployeeIdCard(String id, Json body) async {
    lastReissueBody = body;
    return {
      'idCard': {
        '_id': 'cid3',
        'cardNumber': 'RPC-IDC-0003',
        'employeeRef': 'emp1',
        'employeeId': 'EMP-1001',
        'employeeName': 'SHARMILI.N',
        'cardStatus': 'Active',
        'issueType': 'Reissue',
      },
    };
  }
}

Future<void> _pumpAssetsApp(
  WidgetTester tester,
  Widget home, {
  required HrRepository repo,
  double width = 1080,
}) async {
  tester.view.physicalSize = Size(width, 2800);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuthController();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<HrRepository>.value(value: repo),
        Provider<SettingsRepository>.value(value: _FakeSettingsRepository()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pumpAndSettle();
}
