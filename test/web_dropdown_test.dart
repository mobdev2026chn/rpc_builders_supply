import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/widgets/panel_form.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets(
    'form dropdowns open the list below the field and keep the web behaviour',
    (tester) async {
      var status = 'Open';
      String? entry = 'Receivable';
      final form = GlobalKey<FormState>();
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: Scaffold(
            body: Form(
              key: form,
              child: StatefulBuilder(
                builder: (context, set) {
                  rebuild = set;
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      PanelDropdown<String>(
                        label: 'Status',
                        value: status,
                        items: const ['Open', 'Due Soon', 'Overdue', 'Paid'],
                        onChanged: (v) => set(() => status = v!),
                      ),
                      const SizedBox(height: 12),
                      PanelDropdown<String>(
                        label: 'Entry Type',
                        required: true,
                        value: entry,
                        items: const ['Receivable', 'Payable'],
                        onChanged: (v) => set(() => entry = v),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      final field = tester.getRect(find.text('Open'));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      // The list sits below the field, and holds every option.
      final option = tester.getRect(find.text('Due Soon'));
      expect(option.top, greaterThan(field.bottom));
      expect(find.text('Paid'), findsOneWidget);

      await tester.tap(find.text('Overdue'));
      await tester.pumpAndSettle();
      expect(status, 'Overdue');
      expect(
        find.text('Paid'),
        findsNothing,
        reason: 'the list closes after a pick',
      );
      expect(find.text('Overdue'), findsOneWidget);

      // Tapping outside closes the list without a change.
      await tester.tap(find.text('Overdue'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 590));
      await tester.pumpAndSettle();
      expect(status, 'Overdue');
      expect(find.text('Paid'), findsNothing);

      // A new value from the parent replaces the shown one.
      rebuild(() => status = 'Paid');
      await tester.pumpAndSettle();
      expect(find.text('Paid'), findsOneWidget);

      // Required fields still validate.
      rebuild(() => entry = null);
      await tester.pumpAndSettle();
      expect(form.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Please choose Entry Type'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
