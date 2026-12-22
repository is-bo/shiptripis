/// "Pickup time passed" on the parcels that fit a trip.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/discovery.dart';
import 'package:shiptrip/features/discovery/discovery_actions.dart';
import 'package:shiptrip/features/journeys/trip_requests_page.dart';

import 'support/discovery_harness.dart';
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
    testWidgets('a parcel that fits a trip labels a past pickup window in '
        '${locale.languageCode}', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          FakeResponse(200, {
            'results': [
              compatibleRequestFixture(21, pickupWindowPassed: true),
              compatibleRequestFixture(22),
            ],
          }),
        );
      await pumpDiscovery(
        tester,
        const TripRequestsPage(journeyId: 3, live: true),
        backend,
        locale: locale,
        device: const DeviceProfile(name: 'tall', size: Size(411, 2400)),
      );

      expect(find.byType(CarryRequestButton), findsNWidgets(2));
      expect(find.text(label), findsOneWidget);
    });
  }
}
