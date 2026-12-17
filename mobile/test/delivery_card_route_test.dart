/// Delivery card route labels from the Deal list projection.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/parcels/my_parcels_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

Map<String, dynamic> _activeDeal() => {
  ...dealFixture(id: 7),
  'activity_state': 'active',
  'pickup_city': 'Algiers',
  'delivery_city': 'Paris',
};

FakeBackend _backend() =>
    discoveryBackend()
      ..on('GET', '/api/deals', FakeResponse(200, [_activeDeal()]));

RouteSummary _cardRoute(WidgetTester tester) {
  final card = find.byType(DeliveryCard);
  expect(card, findsOneWidget);
  return tester.widget<RouteSummary>(
    find.descendant(of: card, matching: find.byType(RouteSummary)),
  );
}

void main() {
  test('Deal parses the public pickup and delivery cities', () {
    final deal = Deal.fromJson(_activeDeal());

    expect(deal.pickupCity, 'Algiers');
    expect(deal.deliveryCity, 'Paris');
    expect(Deal.fromJson(dealFixture(id: 7)).pickupCity, isNull);
  });

  testWidgets('the Home in-progress card shows the route cities', (
    tester,
  ) async {
    await pumpDiscovery(tester, const HomeScreen(), _backend(), device: _tall);

    final route = _cardRoute(tester);
    expect(route.from, 'Algiers');
    expect(route.to, 'Paris');
    expect(
      find.descendant(
        of: find.byType(DeliveryCard),
        matching: find.text('Deliveries'),
      ),
      findsNothing,
    );
  });

  testWidgets('the My parcels card shows the route cities', (tester) async {
    await pumpDiscovery(
      tester,
      const MyParcelsScreen(),
      _backend(),
      device: _tall,
    );

    final card = find.byType(ParcelCard);
    expect(card, findsOneWidget);
    final route = tester.widget<RouteSummary>(
      find.descendant(of: card, matching: find.byType(RouteSummary)),
    );
    expect(route.from, 'Algiers');
    expect(route.to, 'Paris');
    expect(
      find.descendant(of: card, matching: find.text('Deliveries')),
      findsNothing,
    );
  });
}
