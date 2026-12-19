import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/core/theme/rpc_icons.dart';
import 'package:rpc_builders_supply/widgets/brand_logos.dart';

void main() {
  const brands = [
    'sendpulse',
    'indiamart',
    'facebook',
    'instagram',
    'tally',
    'whatsapp',
    'twitter',
    'x',
    'youtube',
    'linkedin',
  ];
  // One-colour marks, for brand-coloured buttons.
  const glyphs = [
    'facebook',
    'instagram',
    'whatsapp',
    'x',
    'youtube',
    'linkedin',
  ];

  testWidgets('every brand has its real logo, and all of them draw', (
    tester,
  ) async {
    for (final b in brands) {
      expect(BrandLogo.has(b), isTrue, reason: b);
    }
    expect(BrandLogo.has('Instagram'), isTrue);
    expect(BrandLogo.has('myspace'), isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              for (final b in brands) BrandLogo(b, size: 36),
              for (final b in glyphs) BrandGlyph(b),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      find.byType(SvgPicture),
      findsNWidgets(brands.length + glyphs.length),
    );
    // A logo keeps its own size inside a bigger fixed box, like an Icon.
    expect(tester.getSize(find.byType(SvgPicture).first), const Size(36, 36));
  });

  testWidgets('RpcIcon shows the WhatsApp logo for the WhatsApp icon only', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: RpcIcon(RpcIcons.whatsapp, size: 16),
              ),
              RpcIcon(RpcIcons.call, size: 16),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(BrandLogo), findsOneWidget);
    expect(tester.widget<BrandLogo>(find.byType(BrandLogo)).brand, 'whatsapp');
    expect(tester.getSize(find.byType(SvgPicture)), const Size(16, 16));
    expect(find.byIcon(RpcIcons.call), findsOneWidget);
    expect(find.byIcon(RpcIcons.whatsapp), findsNothing);
  });
}
