/// P4: a trip card and the traveler's page show the real kilos left.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';

Future<void> _open(
  WidgetTester tester, {
  required int? kg,
  Locale locale = const Locale('en'),
}) async {
  final backend = discoveryBackend()
    ..on(
      'GET',
      '/api/discovery/trips',
      discoveryPage([
        {...tripCardFixture(11, name: 'Nadia'), 'free_weight_kg': kg},
      ]),
    );
  await pumpDiscovery(
    tester,
    const BrowseTripsScreen(),
    backend,
    locale: locale,
  );
}

Future<void> _openPage(WidgetTester tester) async {
  await tester.tap(find.text('Nadia'));
  await tester.pumpAndSettle();
}

void main() {
  group("Space left on the trip card and the traveler's page", () {
    testWidgets('English: "14 kg left", beside the day on the card', (
      tester,
    ) async {
      await _open(tester, kg: 14);
      expect(find.text('Dec 2 · 14 kg left'), findsOneWidget);

      await _openPage(tester);
      expect(find.text('Nadia is going to Algiers'), findsOneWidget);
      expect(find.text('14 kg left'), findsOneWidget);
    });

    testWidgets('English: under one kilo reads "Less than 1 kg left"', (
      tester,
    ) async {
      await _open(tester, kg: 0);
      expect(find.text('Dec 2 · Less than 1 kg left'), findsOneWidget);
      expect(find.textContaining('0 kg left'), findsNothing);

      await _openPage(tester);
      expect(find.text('Less than 1 kg left'), findsOneWidget);
      expect(find.textContaining('0 kg left'), findsNothing);
    });

    testWidgets('French', (tester) async {
      await _open(tester, kg: 14, locale: const Locale('fr'));
      expect(find.text('2 déc. · Il reste 14 kg'), findsOneWidget);

      await _openPage(tester);
      expect(find.text('Il reste 14 kg'), findsOneWidget);
    });

    testWidgets('Arabic in Modern Standard Arabic, one kilo', (tester) async {
      await _open(tester, kg: 1, locale: const Locale('ar'));
      expect(find.text('2 ديسمبر · متاح 1 كغ'), findsOneWidget);

      await _openPage(tester);
      expect(find.text('متاح 1 كغ'), findsOneWidget);
    });

    testWidgets('Arabic under one kilo', (tester) async {
      await _open(tester, kg: 0, locale: const Locale('ar'));
      expect(find.text('2 ديسمبر · متاح أقل من 1 كغ'), findsOneWidget);

      await _openPage(tester);
      expect(find.text('متاح أقل من 1 كغ'), findsOneWidget);
    });

    testWidgets('a trip with no figure shows no space line', (tester) async {
      await _open(tester, kg: null);
      expect(find.text('Dec 2'), findsOneWidget);
      expect(find.textContaining('kg'), findsNothing);

      await _openPage(tester);
      expect(find.text('Nadia is going to Algiers'), findsOneWidget);
      expect(find.textContaining('kg'), findsNothing);
    });
  });
}
