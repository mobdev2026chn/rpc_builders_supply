import 'package:excel/excel.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/utils/spreadsheet.dart';

void main() {
  test('buildXlsx writes a header row and typed data rows that read back', () {
    final bytes = buildXlsx(
      sheetName: 'Leads',
      headers: ['Lead ID', 'Name', 'Amount'],
      rows: [
        ['LD-1', 'Ramesh', 1200],
        ['LD-2', 'Sathish, "Jr"', 99.5],
      ],
    );
    final book = xl.Excel.decodeBytes(bytes);
    final sheet = book.tables['Leads']!;
    expect(sheet.maxRows, 3);
    expect(sheet.rows.first.map((c) => c?.value.toString()).toList(), ['Lead ID', 'Name', 'Amount']);
    expect(sheet.rows[2][1]?.value.toString(), 'Sathish, "Jr"');
  });

  test('normalizeHeader matches the web header normalisation', () {
    expect(normalizeHeader('Mobile No.'), 'mobileno');
    expect(normalizeHeader(' Customer Name '), 'customername');
  });
}
