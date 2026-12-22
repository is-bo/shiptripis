/// Delivery card route labels from the Deal list projection.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/design/icons.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/common/next_step.dart';
import 'package:shiptrip/features/parcels/my_parcels_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

Map<String, dynamic> _activeDeal() => {
  ...dealFixture(id: 7, status: 'in_transit'),
  'activity_state': 'active',
  'pickup_city': 'Algiers',
  'delivery_city': 'Paris',
};

FakeBackend _backend() =>
    discoveryBackend()
      ..on('GET', '/api/deals', FakeResponse(200, [_activeDeal()]));

void main() {
  test('Deal parses the public pickup and delivery cities', () {
    final deal = Deal.fromJson(_activeDeal());

    expect(deal.pickupCity, 'Algiers');
    expect(deal.deliveryCity, 'Paris');
    expect(Deal.fromJson(dealFixture(id: 7)).pickupCity, isNull);
  });

  testWidgets('the Home in-progress row shows the route cities', (
    tester,
  ) async {
    await pumpDiscovery(tester, const HomeScreen(), _backend(), device: _tall);

    final card = find.byType(HomeParcelTrip);
    expect(card, findsOneWidget);
    for (final city in ['Algiers', 'Paris']) {
      expect(
        find.descendant(of: card, matching: find.text(city)),
        findsOneWidget,
      );
    }
    expect(find.text('Deliveries'), findsNothing);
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

  testWidgets('a parcel shows the item photo loaded for its own request', (
    tester,
  ) async {
    final container = containerFor(_backend());
    await pumpApp(
      tester,
      const Row(
        children: [
          ParcelThumb(category: ItemCategory.clothing, requestId: 12),
          ParcelThumb(category: ItemCategory.clothing, requestId: 13),
        ],
      ),
      container: container,
    );
    expect(find.byType(Image), findsNothing);

    container.read(parcelPhotoCacheProvider.notifier).put((
      requestId: 12,
      mediaId: 501,
    ), 'https://storage.invalid/item.jpg');
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(ParcelThumb).first,
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('medicine, food and beauty_care get their own icons', (
    tester,
  ) async {
    expect(itemCategoryWire(ItemCategory.medicine), 'medicine');
    expect(itemCategoryWire(ItemCategory.food), 'food');
    expect(itemCategoryWire(ItemCategory.beautyCare), 'beauty_care');
    expect(itemCategoryIcon(ItemCategory.medicine), Icons.medication_outlined);
    expect(itemCategoryIcon(ItemCategory.food), Icons.restaurant_outlined);
    expect(itemCategoryIcon(ItemCategory.beautyCare), Icons.spa_outlined);

    await pumpApp(
      tester,
      const Row(
        children: [
          CategoryIcon(ItemCategory.medicine),
          CategoryIcon(ItemCategory.food),
          CategoryIcon(ItemCategory.beautyCare),
        ],
      ),
    );
    final glyphs = tester
        .widgetList<WasslaIcon>(find.byType(WasslaIcon))
        .map((w) => w.glyph)
        .toList();
    expect(glyphs, [WasslaGlyph.medicine, WasslaGlyph.beauty]);
    expect(find.byIcon(Icons.restaurant_rounded), findsOneWidget);
  });
}
