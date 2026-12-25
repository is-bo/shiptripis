import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jovial_svg/jovial_svg.dart';
import 'package:shiptrip/design/components/flag.dart';

void main() {
  // The launch countries, and the European Union for the euro.
  const launch = [
    'AE', 'BE', 'CA', 'CH', 'CN', 'DE', 'DZ', 'ES', 'EU', 'FR', 'GB', //
    'IT', 'MA', 'NL', 'PT', 'QA', 'SA', 'TN', 'TR', 'US',
  ];

  test('every launch country and the euro has its flag, and only those', () {
    final drawings = [
      for (final file in Directory('assets/flags').listSync())
        if (file.path.endsWith('.si'))
          file.uri.pathSegments.last.split('.').first.toUpperCase(),
    ]..sort();
    expect(drawings, launch);
  });

  testWidgets('a flag is drawn, and an unknown country leaves its box empty', (
    tester,
  ) async {
    Future<Finder> flag(String code) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          Center(
            child: SizedBox(width: 24, height: 16, child: CountryFlag(code)),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(tester.takeException(), isNull);
      return find.descendant(
        of: find.bySubtype<ScalableImageWidget>(),
        matching: find.byType(CustomPaint),
      );
    }

    for (final code in launch) {
      expect(await flag(code), findsOneWidget, reason: code);
    }
    expect(await flag('ZZ'), findsNothing);
  });
}
