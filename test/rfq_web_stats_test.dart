import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_web_logic.dart';

void main() {
  group('Customer RFQ Total Value KPI (live web)', () {
    test('sums each RFQ total: totalAmount, else subtotal + GST + freight', () {
      final s = RfqWebStats([
        {'totalAmount': 11800, 'subtotal': 10000, 'totalGst': 1800},
        {'subtotal': 5000, 'totalGst': 900, 'negotiatedPrice': 250},
        {'totalAmount': '2360', 'subtotal': 2000},
        {'status': 'Pending'},
      ]);
      expect(s.total, 4);
      expect(s.totalValue, 11800 + 6150 + 2360);
    });

    test('is zero when there are no RFQs', () {
      expect(RfqWebStats(const []).totalValue, 0);
    });
  });
}
