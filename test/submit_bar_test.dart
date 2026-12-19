import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/widgets/panel_form.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> pumpBar(WidgetTester tester, Widget secondary) async {
    // A 360 dp wide phone: the bar's row is 328 dp after its padding.
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.panel(dark: false),
        home: Scaffold(
          bottomNavigationBar: SubmitBar(
            label: 'Save',
            onPressed: () {},
            secondary: secondary,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a long second button gets room for its label on one line', (
    tester,
  ) async {
    await pumpBar(
      tester,
      OutlinedButton.icon(
        onPressed: () {},
        icon: const Icon(Icons.visibility_outlined, size: 18),
        label: const Text(
          'Live Preview',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    final second = tester.getSize(find.byType(OutlinedButton)).width;
    expect(
      second,
      greaterThan(328 / 3),
      reason: 'wider than the old one-third share',
    );
    expect(second, lessThanOrEqualTo(328 * 0.55 + 0.01));
    // One line: the label is no taller than a single line of text.
    expect(tester.getSize(find.text('Live Preview')).height, lessThan(30));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short second button stays about a third of the bar', (
    tester,
  ) async {
    await pumpBar(
      tester,
      OutlinedButton(onPressed: () {}, child: const Text('Back')),
    );
    final second = tester.getSize(find.byType(OutlinedButton)).width;
    // As wide as its label, but never under a third of the bar.
    expect(second, greaterThanOrEqualTo(328 * 0.3 - 0.01));
    expect(second, lessThan(328 * 0.4));
    expect(
      tester.getSize(find.byType(FilledButton)).width,
      greaterThan(second),
    );
    expect(tester.takeException(), isNull);
  });
}
