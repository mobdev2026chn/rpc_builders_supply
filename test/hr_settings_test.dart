import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';
import 'package:rpc_builders_supply/features/staff/hr/settings/hr_settings_models.dart';
import 'package:rpc_builders_supply/features/staff/hr/settings/hr_settings_screen.dart';
import 'package:rpc_builders_supply/features/staff/settings/invoice_settings_tab.dart';
import 'package:rpc_builders_supply/features/staff/settings/settings_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// HR Settings logic ported from HrSettings.jsx, AddShiftTemplate.jsx and
// data/hrsettingsdata.js.

HrHoliday holiday(String key, String branchId, String start, [String? end, String? status]) => HrHoliday({
  'id': key,
  'holidayId': key,
  'holidayName': 'H $key',
  'branchId': branchId,
  'holidayDate': start,
  'holidayEndDate': ?end,
  'status': ?status,
});

void main() {
  group('computeShiftHours', () {
    test('day shift', () {
      final h = computeShiftHours(const TimeOfDay(hour: 9, minute: 0), const TimeOfDay(hour: 18, minute: 0));
      expect(h.standard, 9);
      expect(h.halfDay, 4.5);
    });

    test('overnight shift wraps past midnight', () {
      final h = computeShiftHours(const TimeOfDay(hour: 22, minute: 0), const TimeOfDay(hour: 6, minute: 30));
      expect(h.standard, 8.5);
      expect(h.halfDay, 4.25);
    });

    test('equal times count a full day; missing time gives 9 / 4.5', () {
      expect(computeShiftHours(const TimeOfDay(hour: 9, minute: 0), const TimeOfDay(hour: 9, minute: 0)).standard, 24);
      final h = computeShiftHours(null, const TimeOfDay(hour: 9, minute: 0));
      expect((h.standard, h.halfDay), (9, 4.5));
    });

    test('two-decimal rounding', () {
      final h = computeShiftHours(const TimeOfDay(hour: 9, minute: 0), const TimeOfDay(hour: 17, minute: 20));
      expect(h.standard, 8.33);
      expect(h.halfDay, 4.17);
    });

    test('hhmm / parseHhmm', () {
      expect(hhmm(const TimeOfDay(hour: 7, minute: 5)), '07:05');
      expect(parseHhmm('18:30'), const TimeOfDay(hour: 18, minute: 30));
      expect(parseHhmm('25:00'), isNull);
      expect(parseHhmm(''), isNull);
    });
  });

  group('nextPrefixedId', () {
    test('highest trailing number + 1, padded to three digits', () {
      expect(nextPrefixedId([], 'branchId', 'BRN'), 'BRN-001');
      expect(
        nextPrefixedId(
          [
            {'branchId': 'BRN-002'},
            {'branchId': 'BRN-010'},
            {'id': 'x7'},
          ],
          'branchId',
          'BRN',
        ),
        'BRN-011',
      );
      expect(
        nextPrefixedId(
          [
            {'templateId': 'TPL-1234'},
          ],
          'templateId',
          'TPL',
        ),
        'TPL-1235',
      );
    });
  });

  group('HrSettingsData.from (hydrateHrSettingsFromApi)', () {
    final first = HrSettingsData.from({
      'activeTemplateId': 'TPL-002',
      'shiftTemplates': [
        {'id': 'TPL-001', 'templateId': 'TPL-001', 'templateName': 'Day'},
        {'id': 'TPL-002', 'templateId': 'TPL-002', 'templateName': 'Night'},
      ],
      'branches': [
        {'id': 'BRN-001', 'branchId': 'BRN-001', 'branchName': 'Chennai', 'status': 'Active'},
        {'id': 'BRN-002', 'branchId': 'BRN-002', 'branchName': 'Madurai', 'status': 'Inactive'},
        {'id': 'BRN-003', 'branchId': 'BRN-003', 'branchName': 'Salem'},
      ],
      'holidays': [
        {'holidayId': 'HOL-001', 'status': 'Active'},
        {'holidayId': 'HOL-002', 'status': 'Inactive'},
        {'holidayId': 'HOL-003'},
      ],
      'holidayTypes': ['National Holiday', 'Company Holiday'],
    });

    test('lists, active template and option fallbacks', () {
      expect(first.templates.length, 2);
      expect(first.activeTemplate!.templateName, 'Night');
      expect(first.commonHolidayCount, 2);
      expect([for (final b in first.activeBranches) b.branchName], ['Chennai', 'Salem']);
      expect(first.holidayTypes, ['National Holiday', 'Company Holiday']);
      expect(first.calculationMethods, defaultCalculationMethods);
      expect(first.missingPunchRules, defaultMissingPunchRules);
    });

    test('an empty activeTemplateId keeps the previous one; missing arrays keep the old lists', () {
      final next = HrSettingsData.from({
        'activeTemplateId': '',
        'shiftTemplates': [
          {'id': 'TPL-002', 'templateId': 'TPL-002', 'templateName': 'Night 2'},
        ],
      }, first);
      expect(next.activeTemplateId, 'TPL-002');
      expect(next.activeTemplate!.templateName, 'Night 2');
      expect(next.branches.length, 3);
      expect(next.holidayTypes, ['National Holiday', 'Company Holiday']);
    });

    test('no applied match falls back to the first template', () {
      final d = HrSettingsData.from({
        'activeTemplateId': 'TPL-999',
        'shiftTemplates': [
          {'id': 'A', 'templateName': 'First'},
          {'id': 'B', 'templateName': 'Second'},
        ],
      });
      expect(d.activeTemplate!.templateName, 'First');
      expect(d.templates.first.isApplied('TPL-999'), isFalse);
    });

    test('templateFor / branchFor match id or business id', () {
      expect(first.templateFor('TPL-001')!.templateName, 'Day');
      expect(first.branchFor('BRN-003')!.branchName, 'Salem');
      expect(first.branchFor('nope'), isNull);
    });
  });

  group('row display', () {
    test('ShiftTemplate fallbacks', () {
      final t = ShiftTemplate({
        'templateId': 'TPL-001',
        'leavePolicies': [
          {'leaveCode': 'CL', 'annualQuota': 12},
          {'leaveCode': 'SL', 'annualQuota': 10},
        ],
        'permissionPolicy': {'maxHoursPerPermission': 0},
      });
      expect(t.key, 'TPL-001');
      expect(t.leaveTags, ['CL: 12d', 'SL: 10d']);
      expect(t.maxHoursPerPermission, '2');
      expect(t.maxHoursPerMonth, '6');
      expect(t.maxRequestsPerMonth, '3');
      expect(t.lateArrivalDeductionMode, 'Slab / Fixed Fine');
      expect((t.allowGeolocation, t.allowSelfie), (true, false));
      final custom = ShiftTemplate({'allowGeolocation': false, 'allowSelfie': true});
      expect((custom.allowGeolocation, custom.allowSelfie), (false, true));
    });

    test('HrBranch coordinates, radius and option', () {
      final b = HrBranch({'branchId': 'BRN-001', 'branchName': 'Chennai', 'latitude': 13.0445, 'longitude': 80.2496});
      expect(b.coordinatesText, '13.0445, 80.2496');
      expect(b.radiusText, '250 m');
      expect(b.optionLabel, 'Chennai');
      expect(b.optionValue, 'BRN-001');
      expect(HrBranch({'latitude': 'x'}).coordinatesText, 'NaN, 0.0000');
    });

    test('HrHoliday date cell', () {
      expect(holiday('1', 'B', '2027-01-14').dateCell, (text: '14 Jan 2027', days: null));
      expect(holiday('1', 'B', '2027-01-14', '2027-01-16').dateCell, (text: '14 Jan – 16 Jan 2027', days: 3));
      expect(HrHoliday({}).dateCell.text, '—');
      expect(HrHoliday({'district': '', 'branchName': ''}).branchLabel, '—');
    });
  });

  group('filters', () {
    final templates = [
      ShiftTemplate({'templateName': 'Day Shift', 'shiftCode': 'DAY', 'status': 'Active', 'createdAt': '2027-01-10'}),
      ShiftTemplate({'templateName': 'Night Shift', 'shiftCode': 'NGT', 'status': 'Inactive'}),
    ];

    test('search and conditions', () {
      expect(filterTemplates(templates, search: 'ngt').length, 1);
      expect(filterTemplates(templates, conditions: const [SettingsCondition('status', 'active')]).length, 1);
      expect(filterTemplates(templates, conditions: const [SettingsCondition('templateName', 'shift')]).length, 2);
      expect(filterTemplates(templates, conditions: const [SettingsCondition('status', '  ')]).length, 2);
    });

    test('date range: undated templates pass, undated holidays drop', () {
      final range = DateTimeRange(start: DateTime(2027, 1, 1), end: DateTime(2027, 1, 5));
      expect(filterTemplates(templates, range: range).map((t) => t.templateName), ['Night Shift']);
      final holidays = [
        holiday('1', 'B', '2027-01-03'),
        HrHoliday({'holidayName': 'x'}),
      ];
      expect(filterHolidays(holidays, range: range).length, 1);
    });

    test('branches search address and id', () {
      final branches = [
        HrBranch({'branchId': 'BRN-001', 'branchName': 'A', 'fullAddress': 'Anna Nagar'}),
        HrBranch({'branchId': 'BRN-002', 'branchName': 'B'}),
      ];
      expect(filterBranches(branches, search: 'anna').length, 1);
      expect(filterBranches(branches, search: 'brn-002').length, 1);
    });
  });

  group('branch form', () {
    test('extractMapsCoordinates', () {
      expect(extractMapsCoordinates('https://www.google.com/maps/@13.0445,80.2496,15z'), (lat: 13.0445, lng: 80.2496));
      expect(extractMapsCoordinates('https://www.google.com/maps?q=13.0445,80.2496'), (lat: 13.0445, lng: 80.2496));
      expect(extractMapsCoordinates('https://maps.google.com/?ll=-12.5,45.25'), (lat: -12.5, lng: 45.25));
      expect(extractMapsCoordinates('https://maps.app.goo.gl/abc'), (lat: null, lng: null));
    });

    test('validators', () {
      expect(validateMapsUrl(''), isNull);
      expect(validateMapsUrl('https://maps.google.com/x'), isNull);
      expect(validateMapsUrl('not a url'), 'Enter a valid Google Maps URL');
      expect(validateLatitude('91'), 'Latitude must be between -90 and 90');
      expect(validateLatitude('-90'), isNull);
      expect(validateLongitude('181'), 'Longitude must be between -180 and 180');
      expect(validateLongitude(''), 'Enter longitude');
    });

    test('duplicate branch name ignores the edited branch', () {
      final branches = [
        HrBranch({'id': 'a', 'branchName': 'Chennai Main'}),
        HrBranch({'id': 'b', 'branchName': 'Salem'}),
      ];
      expect(duplicateBranchMessage(branches, ' chennai main '), 'Branch " chennai main " already exists.');
      expect(duplicateBranchMessage(branches, 'Chennai Main', editing: {'id': 'a'}), isNull);
      expect(duplicateBranchMessage(branches, 'Madurai'), isNull);
    });

    test('branchPayload trims, converts and clamps', () {
      final p = branchPayload(
        branchId: 'BRN-004',
        branchName: '  Chennai ',
        district: 'Chennai',
        status: 'Active',
        fullAddress: ' 12 Main Rd ',
        locationUrl: ' https://www.google.com/maps?q=13,80 ',
        latitude: '13.0445',
        longitude: '80.2496',
        allowedRadiusMeters: '9000',
      );
      expect(p, {
        'branchId': 'BRN-004',
        'branchName': 'Chennai',
        'district': 'Chennai',
        'status': 'Active',
        'fullAddress': '12 Main Rd',
        'locationUrl': 'https://www.google.com/maps?q=13,80',
        'latitude': 13.0445,
        'longitude': 80.2496,
        'allowedRadiusMeters': 5000,
      });
      final empty = branchPayload(
        branchId: 'x',
        branchName: 'x',
        district: null,
        status: 'Active',
        fullAddress: 'x',
        locationUrl: '',
        latitude: '1',
        longitude: '2',
        allowedRadiusMeters: '',
      );
      expect(empty.containsKey('district'), isFalse);
      expect(empty['allowedRadiusMeters'], 250);
    });
  });

  group('holiday form', () {
    final holidays = [
      holiday('HOL-001', 'BRN-001', '2027-01-14', '2027-01-16'),
      holiday('HOL-002', 'BRN-002', '2027-01-26'),
    ];

    test('used dates per branch, excluding the edited holiday', () {
      expect(usedHolidayDates(holidays, 'BRN-001'), {'2027-01-14', '2027-01-15', '2027-01-16'});
      expect(usedHolidayDates(holidays, 'BRN-001', editingKey: 'HOL-001'), isEmpty);
      expect(usedHolidayDates(holidays, null), isEmpty);
    });

    test('overlap check compares date strings', () {
      expect(holidayOverlaps(holidays, 'BRN-001', '2027-01-16', '2027-01-20'), isTrue);
      expect(holidayOverlaps(holidays, 'BRN-001', '2027-01-17', '2027-01-20'), isFalse);
      expect(holidayOverlaps(holidays, 'BRN-002', '2027-01-20', '2027-01-30'), isTrue);
      expect(holidayOverlaps(holidays, 'BRN-001', '2027-01-14', '2027-01-14', editingKey: 'HOL-001'), isFalse);
    });

    test('save errors', () {
      final today = DateTime(2027, 1, 10);
      String? check(DateTime? s, DateTime? e) => holidaySaveError(
        start: s,
        end: e,
        today: today,
        holidays: holidays,
        branchId: 'BRN-001',
        branchLabel: 'Chennai',
      );
      expect(check(null, null), 'Please select holiday date(s).');
      expect(check(DateTime(2027, 1, 9), null), 'Past dates are not allowed for holidays.');
      expect(
        check(DateTime(2027, 1, 13), DateTime(2027, 1, 14)),
        'Selected date(s) overlap with an existing holiday for Chennai.',
      );
      expect(check(DateTime(2027, 1, 10), null), isNull);
    });

    test('holidayPayload', () {
      final branch = HrBranch({'id': 'b1', 'branchId': 'BRN-001', 'branchName': 'Chennai Main', 'district': ''});
      final p = holidayPayload(
        holidayId: 'HOL-003',
        holidayName: ' Pongal ',
        start: DateTime(2027, 1, 14),
        end: DateTime(2027, 1, 16),
        holidayType: null,
        branchValue: 'BRN-001',
        branch: branch,
        description: ' harvest ',
        status: null,
        holidayTypes: const ['Festival Holiday'],
      );
      expect(p, {
        'holidayId': 'HOL-003',
        'holidayName': 'Pongal',
        'holidayDate': '2027-01-14',
        'holidayEndDate': '2027-01-16',
        'totalDays': 3,
        'holidayType': 'Festival Holiday',
        'branchId': 'BRN-001',
        'branchName': 'Chennai Main',
        'district': 'Chennai Main',
        'description': 'harvest',
        'status': 'Active',
      });
      expect(holidayDays(DateTime(2027, 1, 5), DateTime(2027, 1, 4)), 1);
    });
  });

  group('shift template form', () {
    test('defaults are the web new-template values', () {
      final d = newShiftTemplateDefaults('TPL-003');
      expect(d['templateId'], 'TPL-003');
      expect(d['weekOffDays'], ['Sunday']);
      expect((d['allowGeolocation'], d['allowSelfie']), (true, false));
      expect((d['leavePolicies'] as List).length, 3);
      expect((d['fineSlabs'] as List).length, 2);
      expect(d.containsKey('applicableWorkingDays'), isFalse);
    });

    test('fine slab type change and normalisation', () {
      expect(slabWithType({'fineAmount': 250}, 'Half-Day Deduction')['fineAmount'], 0);
      expect(slabWithType({'fineAmount': 250}, 'Percentage of Daily Salary')['fineAmount'], 100);
      expect(slabWithType({'fineAmount': 50}, 'Percentage of Daily Salary')['fineAmount'], 50);
      expect(normalizeFineSlab({'fineAmount': -5}), {'fineAmount': 0, 'fineType': 'Fixed Amount'});
      expect(normalizeFineSlab({'fineType': 'Half-Day Deduction', 'fineAmount': 9})['fineAmount'], 0);
      expect(normalizeFineSlab({'fineType': 'Percentage of Daily Salary', 'fineAmount': 140})['fineAmount'], 100);
      expect(normalizeFineSlab({'fineType': 'Fixed Amount', 'fineAmount': 12.5})['fineAmount'], 12.5);
    });

    test('leave policy normalisation', () {
      final lp = normalizeLeavePolicy({'leaveType': 'Casual', 'leaveCode': ' cl ', 'annualQuota': 10, '_id': 'x'});
      expect(lp['leaveCode'], 'CL');
      expect(lp['monthlyAccrual'], 0.83);
      expect(lp['_id'], 'x');
      expect(normalizeLeavePolicy({'leaveCode': 'EL', 'annualQuota': 12})['monthlyAccrual'], 1);
    });

    test('payload for a new template', () {
      final p = shiftTemplatePayload(
        {
          'templateId': 'TPL-004',
          'shiftName': ' Night ',
          'shiftCode': ' ngt ',
          'allowGeolocation': false,
          'allowSelfie': true,
          'leavePolicies': [
            {'leaveCode': 'cl', 'annualQuota': 12},
          ],
          'fineSlabs': [
            {'fineType': 'Half-Day Deduction', 'fineAmount': 100},
          ],
        },
        start: const TimeOfDay(hour: 22, minute: 0),
        end: const TimeOfDay(hour: 6, minute: 0),
      );
      expect(p['id'], 'TPL-004');
      expect(p['templateName'], 'Night');
      expect(p['shiftCode'], 'NGT');
      expect(p['startTime'], '22:00');
      expect(p['endTime'], '06:00');
      expect(p['standardWorkingHours'], 8);
      expect(p['halfDayThresholdHours'], 4);
      expect(p['leavePolicies'], [
        {'leaveCode': 'CL', 'annualQuota': 12, 'monthlyAccrual': 1},
      ]);
      expect(p['fineSlabs'], [
        {'fineType': 'Half-Day Deduction', 'fineAmount': 0},
      ]);
      expect(p['applyImmediately'], isFalse);
      expect((p['allowGeolocation'], p['allowSelfie']), (false, true));
    });

    test('payload for an edit keeps the stored id and name fallback', () {
      final p = shiftTemplatePayload(
        {'templateId': 'TPL-001', 'shiftName': '', 'shiftCode': 'day'},
        start: null,
        end: null,
        existing: {'id': 'mongo-1', 'templateName': 'Old Name'},
      );
      expect(p['id'], 'mongo-1');
      expect(p['templateName'], 'Old Name');
      expect(p['startTime'], '09:00');
      expect(p['endTime'], '18:00');
      expect(p['standardWorkingHours'], 9);
      expect(p['halfDayThresholdHours'], 4.5);
    });

    test('clampInput snaps to the InputNumber bounds', () {
      expect(clampInput(70, min: 0, max: 60), 60);
      expect(clampInput(0.2, min: 0.5, max: 8), 0.5);
      expect(clampInput(5, min: 1), 5);
      expect(clampRadius(10), 50);
    });
  });

  group('event templates', () {
    final ev1 = HrEvent({
      '_id': 'ev1',
      'eventId': 'EVT-001',
      'title': 'Annual Townhall',
      'eventType': 'Company Event',
      'eventDate': '2027-01-10',
      'eventEndDate': '2027-01-12',
      'branchId': 'BRN-001',
      'branchName': 'Chennai Main',
      'status': 'Active',
      'description': 'All hands',
    });

    test('event model getters and payload', () {
      expect(ev1.dateRangeText, '2027-01-10 → 2027-01-12');
      final p = eventPayload(
        title: '  Safety Workshop  ',
        eventType: 'Training',
        start: DateTime(2027, 2, 1),
        end: DateTime(2027, 2, 2),
        branchId: 'BRN-001',
        branch: HrBranch({'branchId': 'BRN-001', 'branchName': 'Chennai Main'}),
        status: 'Active',
        description: '  Mandatory  ',
      );
      expect(p['title'], 'Safety Workshop');
      expect(p['eventDate'], '2027-02-01');
      expect(p['eventEndDate'], '2027-02-02');
      expect(p['branchName'], 'Chennai Main');
      expect(p['description'], 'Mandatory');
    });

    test('filterEvents searches across id, title, type and branch and matches status condition', () {
      final ev2 = HrEvent({'eventId': 'EVT-002', 'title': 'Audit', 'status': 'Inactive'});
      expect(filterEvents([ev1, ev2], search: 'townhall').length, 1);
      expect(
        filterEvents([ev1, ev2], conditions: const [SettingsCondition('status', 'Inactive')]).single.eventId,
        'EVT-002',
      );
    });
  });

  group('incentive templates and calculations', () {
    test('normalizeIncentiveSettings falls back to 4 defaults and preserves api values', () {
      expect(normalizeIncentiveSettings(null).length, 4);
      final parsed = normalizeIncentiveSettings({
        'data': {
          'settings': [
            {'key': 'converted', 'type': 'Converted', 'percentage': 7, 'enabled': true},
            {'key': 'followupdone', 'type': 'Followup Done', 'percentage': 2, 'enabled': false},
          ],
        },
      });
      expect(parsed.length, 2);
      expect((parsed.first.percentage, parsed.last.enabled), (7, false));
    });

    test('calculateCategoryRow & calculateIncentiveTotals match salaryCalculations.js', () {
      final row = calculateCategoryRow({
        'key': 'cement',
        'category': 'Cement',
        'targetUnits': 100,
        'achievedUnits': 110,
        'unitRate': 300,
        'profitPerUnit': 10,
        'incentivePercent': 5,
      });
      expect(row['targetApproxValue'], 30000);
      expect(row['targetProfit'], 1000);
      expect(row['targetIncentive'], 50);
      expect(row['isQualified'], isTrue);
      expect(row['inValue'], 55);

      final totals = calculateIncentiveTotals([row]);
      expect(totals['totalTargetQuantity'], 100);
      expect(totals['totalTargetValue'], 30000);
      expect(totals['targetIncentiveAmount'], 50);
      expect(totals['incentiveAmount'], 55);
    });

    test('HrIncentive computes fallback target qty & value', () {
      final inc = HrIncentive({
        'incentiveId': 'INC-001',
        'templateName': 'Q1 Sales',
        'assignedEmployees': ['EMP-1', 'EMP-2'],
        'incentiveTypes': ['Converted', 'Dispatched'],
        'rowsByType': {
          'Converted': [
            {'targetUnits': 10, 'unitRate': 500},
          ],
          'Dispatched': [
            {'targetUnits': 5, 'unitRate': 200},
          ],
        },
      });
      expect(inc.displayTitle, 'Q1 Sales');
      expect(inc.subtitle, 'Applied to 2 employee(s)');
      expect(inc.targetQty, 15);
      expect(inc.targetValue, 6000);
    });
  });

  group('payslip template', () {
    test('hydrates from HrSettingsData and serializes via toJson', () {
      final s = HrSettingsData.from({
        'payslipTemplate': {
          'companyName': 'RPC TEST CO',
          'payslipTitle': 'MONTHLY PAYSLIP',
          'primaryColor': '#112233',
          'showBankDetails': false,
        },
      });
      expect(s.payslipTemplate.companyName, 'RPC TEST CO');
      expect(s.payslipTemplate.payslipTitle, 'MONTHLY PAYSLIP');
      expect(s.payslipTemplate.primaryColor, '#112233');
      expect(s.payslipTemplate.showBankDetails, isFalse);
      expect(s.payslipTemplate.showAttendanceSummary, isTrue);
      expect(s.payslipTemplate.toJson()['companyName'], 'RPC TEST CO');
    });
  });

  group('HrSettingsScreen 6 tabs', () {
    testWidgets('renders all 6 web tabs and navigates Event, Incentive and Payslip tabs', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.physicalSize = const Size(1280, 1800);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final auth = _FakeAuth();
      await auth.debugSignInForTest(const {
        '_id': 'u1',
        'fullName': 'Super Admin',
        'email': 'superadmin@rpcbuilders.com',
        'roleName': 'SuperAdmin',
      });
      final repo = _FakeHrSettingsRepo();

      final staffRepo = _FakeStaffRepo();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
            ChangeNotifierProvider<ThemeController>(create: (_) => ThemeController()),
            ChangeNotifierProvider<NotificationCenter>(create: (_) => NotificationCenter(auth, staffRepo)),
            Provider<StaffRepository>.value(value: staffRepo),
            Provider<HrRepository>.value(value: repo),
          ],
          child: MaterialApp(theme: AppTheme.panel(dark: false), home: const HrSettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Unified Shift Templates'), findsNothing);
      expect(find.text('Attendance Templates (1)'), findsOneWidget);
      expect(find.text('Branch Settings (1)'), findsOneWidget);
      expect(find.text('Holiday Settings (1)'), findsOneWidget);
      expect(find.text('Event Templates (1)'), findsOneWidget);
      expect(find.text('Incentive Templates (1)'), findsOneWidget);
      expect(find.text('Payslip Template'), findsOneWidget);
      expect(find.text('Create Attendance Template'), findsOneWidget);

      await tester.ensureVisible(find.text('Event Templates (1)'));
      await tester.tap(find.text('Event Templates (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Annual Townhall'), findsOneWidget);
      expect(find.text('Add Event Template'), findsOneWidget);

      await tester.ensureVisible(find.text('Incentive Templates (1)'));
      await tester.tap(find.text('Incentive Templates (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Sales Target'), findsOneWidget);
      expect(find.text('Incentive Settings'), findsOneWidget);
      expect(find.text('Add Incentive Template'), findsOneWidget);

      await tester.ensureVisible(find.text('Payslip Template'));
      await tester.tap(find.text('Payslip Template'));
      await tester.pumpAndSettle();
      expect(find.text('Payslip Settings & Template Configuration'), findsOneWidget);
      expect(find.text('Live Preview'), findsOneWidget);

      await tester.ensureVisible(find.text('Live Preview'));
      await tester.tap(find.text('Live Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Payslip Template Live Preview'), findsOneWidget);
      expect(find.text('Karthikeyan Subramanian'), findsOneWidget);
    });
  });

  group('invoice settings terms editor', () {
    test('HTML and plain-text terms helpers preserve headings, bullets, and numbers', () {
      expect(stripTermsHtmlToText('<ol><li><p></p></li></ol>'), '');
      expect(stripTermsHtmlToText('<ol><li><p>First rule</p></li></ol>'), 'First rule');
      expect(
        normalizeTermsToHtml('1. First rule\n2. **Bold** *Italic*'),
        '<ol><li><p>First rule</p></li><li><p><strong>Bold</strong> <em>Italic</em></p></li></ol>',
      );
      expect(
        normalizeTermsToHtml('Payment Terms\n• Advance payment\n- Balance cleared'),
        '<p>Payment Terms</p><ul><li><p>Advance payment</p></li><li><p>Balance cleared</p></li></ul>',
      );
      expect(
        htmlTermsToEditorText('<ol><li><p>First</p></li><li><p>Second</p></li></ol>'),
        '1. First\n2. Second',
      );
      expect(
        htmlTermsToEditorText('<p>Payment Terms</p><ul><li><p>Advance payment</p></li></ul><ol><li><p>One</p></li></ol>'),
        'Payment Terms\n• Advance payment\n1. One',
      );
      expect(
        invoiceTermsLines('<ol><li><p>First</p></li><li><p>Second</p></li></ol>'),
        ['First', 'Second'],
      );
      final entries = invoiceTermsEntries(
        '<p>Payment Terms</p><ul><li><p>Advance payment</p></li></ul><ol><li><p>One</p></li></ol>',
      );
      expect(entries.map((e) => (e.marker, e.text)).toList(), [
        (null, 'Payment Terms'),
        ('•', 'Advance payment'),
        ('1.', 'One'),
      ]);
    });

    testWidgets('InvoiceSettingsTab preserves headings and bullets in editor, payload, and Live Preview', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.physicalSize = const Size(1080, 5200);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);

      final auth = _FakeAuth();
      await auth.debugSignInForTest({
        '_id': 'u1',
        'fullName': 'Super Admin',
        'email': 'superadmin@rpcbuilders.com',
        'roleName': 'SuperAdmin',
      });
      final settingsRepo = _FakeSettingsRepo();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
            ChangeNotifierProvider<ThemeController>(create: (_) => ThemeController()),
            Provider<SettingsRepository>.value(value: settingsRepo),
          ],
          child: MaterialApp(theme: AppTheme.panel(dark: false), home: const Scaffold(body: InvoiceSettingsTab())),
        ),
      );
      await tester.pumpAndSettle();

      final termsHeader = find.text('Terms and Conditions');
      await tester.scrollUntilVisible(termsHeader, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      expect(termsHeader, findsOneWidget);
      expect(find.text('Numbered List'), findsOneWidget);
      expect(find.text('Bullet List'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('I'), findsOneWidget);

      final editor = find.widgetWithText(TextField, '1. Rule one\n2. Rule two');
      expect(editor, findsOneWidget);

      await tester.ensureVisible(editor);
      await tester.enterText(editor, '');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Terms and Conditions are required'), findsOneWidget);
      expect(settingsRepo.savedInvoice, isNull);

      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('1. Rule one\n2. Rule two'), findsOneWidget);

      // Pasting heading + bullet points preserves headings and bullets without auto-numbering.
      await tester.enterText(editor, 'Payment Terms\n• Advance payment\n• Balance cleared');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        settingsRepo.savedInvoice?['termsAndConditions'],
        '<p>Payment Terms</p><ul><li><p>Advance payment</p></li><li><p>Balance cleared</p></li></ul>',
      );

      // Dismiss the save snackbar covering the bottom SubmitBar, then open Live Preview.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Live Preview'));
      await tester.pumpAndSettle();
      final preview = find.byType(InvoicePreview);
      final previewPaymentTerms = find.descendant(
        of: preview,
        matching: find.text('Payment Terms', findRichText: true),
      );
      await tester.scrollUntilVisible(
        previewPaymentTerms,
        300,
        scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      expect(previewPaymentTerms, findsOneWidget);
      expect(
        find.descendant(of: preview, matching: find.text('1. Payment Terms', findRichText: true)),
        findsNothing,
      );
      expect(find.descendant(of: preview, matching: find.text('•')), findsNWidgets(2));
      expect(
        find.descendant(of: preview, matching: find.text('Advance payment', findRichText: true)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.text('Balance cleared', findRichText: true)),
        findsOneWidget,
      );
    });
  });
}

class _FakeSettingsRepo extends SettingsRepository {
  _FakeSettingsRepo() : super(ApiClient());

  Json? savedInvoice;

  @override
  Future<Json> invoice() async => {
    'termsAndConditions':
        savedInvoice?['termsAndConditions'] ?? '<ol><li><p>Rule one</p></li><li><p>Rule two</p></li></ol>',
  };

  @override
  Future<String> saveInvoice(Json body) async {
    savedInvoice = body;
    return 'Invoice settings saved.';
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

class _FakeStaffRepo extends StaffRepository {
  _FakeStaffRepo() : super(ApiClient());

  @override
  Future<List<InventoryItem>> inventory() async => const [];

  @override
  Future<int> unreadCount() async => 0;
}

class _FakeHrSettingsRepo extends HrRepository {
  _FakeHrSettingsRepo() : super(ApiClient());

  @override
  Future<Json> hrSettings() async => {
    'activeTemplateId': 'TPL-001',
    'shiftTemplates': [
      {'id': 'TPL-001', 'templateId': 'TPL-001', 'templateName': 'Day Shift', 'shiftName': 'Day Shift'},
    ],
    'branches': [
      {'id': 'BRN-001', 'branchId': 'BRN-001', 'branchName': 'Chennai Main', 'status': 'Active'},
    ],
    'holidays': [
      {'id': 'HOL-001', 'holidayId': 'HOL-001', 'holidayName': 'Pongal', 'status': 'Active'},
    ],
    'payslipTemplate': {'companyName': 'RPC BUILDERS SUPPLY', 'payslipTitle': 'SALARY PAYSLIP'},
  };

  @override
  Future<List<Json>> hrEvents([Map<String, dynamic>? params]) async => [
    {
      '_id': 'ev1',
      'eventId': 'EVT-001',
      'title': 'Annual Townhall',
      'eventType': 'Company Event',
      'eventDate': '2027-01-10',
      'status': 'Active',
    },
  ];

  @override
  Future<List<Json>> incentives([Map<String, dynamic>? params]) async => [
    {
      '_id': 'inc1',
      'incentiveId': 'INC-001',
      'templateName': 'Sales Target',
      'incentiveMonth': '2026-12',
      'incentiveTypes': ['Converted'],
      'totalTargetQuantity': 10,
      'totalTargetValue': 50000,
    },
  ];

  @override
  Future<Json> incentiveSettings() async => {
    'data': {
      'settings': [
        {'key': 'converted', 'type': 'Converted', 'percentage': 5, 'enabled': true},
      ],
    },
  };
}
