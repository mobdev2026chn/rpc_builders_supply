import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.panel(dark: false),
  home: Scaffold(
    body: Center(child: SizedBox(width: 360, child: child)),
  ),
);

void main() {
  test('nice ticks: clean steps, whole numbers for counts, a scale for all-zero data', () {
    expect(chartNiceTicks(87), [0, 25, 50, 75, 100]);
    expect(chartNiceTicks(3, whole: true), [0, 1, 2, 3]);
    expect(chartNiceTicks(0), [0, 1, 2, 3, 4]);
    expect(chartNiceTicks(1200000), [0, 500000, 1000000, 1500000]);
    expect(chartAxisNumber(2500), '2,500');
    expect(chartAxisMoney(150000), '₹1.5L');
  });

  test('money ticks drop a bare .0; a series can colour each bar', () {
    expect(chartAxisMoney(100000), '₹1L');
    expect(chartAxisMoney(150000), '₹1.5L');
    expect(chartAxisMoney(2000), '₹2K');
    expect(chartAxisMoney(500), '₹500');
    const s = ChartSeries('Count', [1, 2, 3], Colors.blue, colors: [Colors.red, Colors.green]);
    expect([s.colorAt(0), s.colorAt(1), s.colorAt(2)], [Colors.red, Colors.green, Colors.blue]);
    expect(const ChartSeries('x', [1], Colors.blue).colorAt(0), Colors.blue);
  });

  testWidgets('cartesian chart: axis values, labels, legend and a tap tooltip', (tester) async {
    await tester.pumpWidget(
      _host(
        CartesianChart(
          labels: const ['Jan', 'Feb', 'Mar'],
          series: const [
            ChartSeries('Revenue', [1000, 4000, 2500], Colors.blue),
            ChartSeries('Expense', [500, 1500, 3000], Colors.orange),
          ],
          valueFormat: (v) => '₹$v',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Revenue'), findsOneWidget, reason: 'legend for two series');
    expect(find.byType(ChartTipCard), findsNothing);

    final box = tester.getRect(find.byType(CartesianChart));
    // Tap the last third of the plot: the "Mar" group.
    await tester.tapAt(Offset(box.right - 30, box.top + 100));
    await tester.pumpAndSettle();
    expect(find.byType(ChartTipCard), findsOneWidget);
    expect(find.text('Mar'), findsOneWidget);
    expect(find.text('₹2500'), findsOneWidget);
    expect(find.text('₹3000'), findsOneWidget);

    // Tap the same group again: the tooltip closes.
    await tester.tapAt(Offset(box.right - 30, box.top + 100));
    await tester.pumpAndSettle();
    expect(find.byType(ChartTipCard), findsNothing);
  });

  test('nice ticks: whole-number data rounds a fractional step up (recharts allowDecimals=false)', () {
    expect(chartNiceTicks(10, whole: true), [0, 3, 6, 9, 12]);
    expect(chartNiceTicks(10), [0, 2.5, 5, 7.5, 10]);
    expect(chartNiceTicks(100, whole: true), [0, 25, 50, 75, 100]);
  });

  testWidgets('cartesian chart: crowded labels can slant; the tooltip still names each column', (tester) async {
    final names = [for (var i = 0; i < 12; i++) 'Staff Member $i'];
    await tester.pumpWidget(
      _host(
        CartesianChart(
          height: 260,
          labels: names,
          series: [ChartSeries('Allocated Leads', [for (var i = 0; i < 12; i++) i % 5], Colors.orange)],
          labelAngle: -35,
          tooltipRows: (i) => [ChartTipRow('${i % 5}', name: 'Allocated Leads')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(CartesianChart));
    await tester.tapAt(Offset(box.right - 12, box.top + 60));
    await tester.pumpAndSettle();
    expect(find.text('Staff Member 11'), findsOneWidget);
    expect(find.text('Allocated Leads'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('donut: tapping a slice shows its value and share in the centre', (tester) async {
    await tester.pumpWidget(
      _host(
        const InteractiveDonut(
          size: 200,
          slices: [ChartSlice('Paid', 75, Colors.green), ChartSlice('Pending', 25, Colors.orange)],
          center: Text('Total 100'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Total 100'), findsOneWidget);
    final c = tester.getCenter(find.byType(InteractiveDonut));
    // The right side of the ring (3 o'clock) is inside "Paid" (the first 75%).
    await tester.tapAt(c + const Offset(85, 0));
    await tester.pumpAndSettle();
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('75.0%'), findsOneWidget);
    expect(find.text('Total 100'), findsNothing);
  });
}
