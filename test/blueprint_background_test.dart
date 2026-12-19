import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/widgets/brand.dart';

void main() {
  Future<void> pumpScene(
    WidgetTester tester,
    Size size, {
    bool animated = true,
    bool still = false,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size * 2.6;
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: const EdgeInsets.only(top: 24, bottom: 48),
          disableAnimations: still,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: BlueprintBackground(animated: animated, dark: dark, child: const SizedBox.expand()),
        ),
      ),
    );
  }

  testWidgets('the construction scene paints through its whole timeline, by day and by night', (tester) async {
    for (final dark in const [false, true]) {
      for (final size in const [Size(400, 917), Size(320, 560), Size(800, 1280)]) {
        await pumpScene(tester, size, dark: dark);
        // Opening (skyline rising, crane mast, jib), then sweeps, drafting
        // strokes, sparks and window cycles well past the opening.
        for (var i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 230));
        }
        expect(tester.takeException(), isNull, reason: 'at $size, dark: $dark');
      }
    }
  });

  testWidgets('reduced motion and the still variant draw a still frame', (tester) async {
    await pumpScene(tester, const Size(400, 917), still: true);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);

    await pumpScene(tester, const Size(400, 917), animated: false);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
