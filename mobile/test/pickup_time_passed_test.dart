/// "Pickup time passed" on traveler discovery cards.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/discovery.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  test('CandidateRequest parses the server pickup-window verdict', () {
    final passed = CandidateRequest.maybe(
      compatibleRequestFixture(
        21,
        pickupWindowPassed: true,
      )['delivery_request'],
    )!;
    final open = CandidateRequest.maybe(
      compatibleRequestFixture(21)['delivery_request'],
    )!;

    expect(passed.pickupWindowPassed, isTrue);
    expect(open.pickupWindowPassed, isFalse);
  });

  for (final (locale, label) in [
    (const Locale('en'), 'Pickup time passed'),
    (const Locale('fr'), 'Heure de retrait dépassée'),
    (const Locale('ar'), 'انتهى وقت الاستلام'),
  ]) {
    testWidgets('CompatibleRequestCard labels a past pickup window in '
        '${locale.languageCode}', (tester) async {
      final candidate = DiscoveryCandidate.fromJson(
        compatibleRequestFixture(21, pickupWindowPassed: true),
      );
      await pumpApp(
        tester,
        Scaffold(
          body: CompatibleRequestCard(
            candidate: candidate,
            onTap: () {},
            action: const SizedBox.shrink(),
          ),
        ),
        locale: locale,
      );

      expect(find.text(label), findsOneWidget);
    });
  }
}
