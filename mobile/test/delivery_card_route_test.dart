/// Delivery card route labels from the Deal list projection.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/design/components/status.dart';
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
import 'support/photo_cache.dart';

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

/// The sender's delivery code is out, so the card asks for something.
FakeBackend _codeReadyBackend() => discoveryBackend()
  ..on(
    'GET',
    '/api/deals',
    FakeResponse(200, [
      {
        ..._activeDeal(),
        'handover': {
          'deal_status': 'in_transit',
          'can_reveal_delivery_code': true,
        },
      },
    ]),
  );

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

  testWidgets('a parcel on its way has the app\'s moving parcel', (
    tester,
  ) async {
    await pumpDiscovery(
      tester,
      const MyParcelsScreen(),
      _codeReadyBackend(),
      device: _tall,
    );

    expect(
      find.descendant(
        of: find.byType(StatusPill),
        matching: find.byWidgetPredicate(
          (w) => w is WasslaIcon && w.glyph == WasslaGlyph.send,
        ),
      ),
      findsOneWidget,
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

  testWidgets(
    'a parcel draws the small copy of its own photo, kept by its id',
    (tester) async {
      final cache = installPhotoCache(PhotoCacheBehavior.serve);
      addTearDown(() => installPhotoCache(PhotoCacheBehavior.stall));
      final backend = _backend()
        ..on(
          'GET',
          '/api/parcels/12/media/501/url',
          const FakeResponse(200, {
            'url': 'https://storage.invalid/small.jpg?sig=a',
            'expires_in': 300,
          }),
        );
      await pumpApp(
        tester,
        const Row(
          children: [
            ParcelThumb(category: ItemCategory.clothing, requestId: 12),
            ParcelThumb(category: ItemCategory.clothing, requestId: 13),
            ParcelThumb(
              key: Key('named'),
              category: ItemCategory.clothing,
              requestId: 12,
              mediaId: 501,
            ),
          ],
        ),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();

      Finder photoOf(Finder thumb) =>
          find.descendant(of: thumb, matching: find.byType(Image));
      expect(photoOf(find.byKey(const Key('named'))), findsOneWidget);
      // A row that only names the request shows the photo seen for it.
      expect(photoOf(find.byType(ParcelThumb).at(0)), findsOneWidget);
      expect(photoOf(find.byType(ParcelThumb).at(1)), findsNothing);

      final asked = backend.to('GET', '/api/parcels/12/media/501/url');
      expect(asked, hasLength(1));
      expect(asked.single.query, {'size': 'small'});
      expect(cache.keys, ['parcel:501:small']);
    },
  );

  testWidgets('a photo that cannot be loaded leaves the drawing of its kind', (
    tester,
  ) async {
    installPhotoCache(PhotoCacheBehavior.fail);
    addTearDown(() => installPhotoCache(PhotoCacheBehavior.stall));
    final backend = _backend()
      ..on(
        'GET',
        '/api/parcels/12/media/501/url',
        const FakeResponse(200, {'url': 'https://storage.invalid/a.jpg'}),
      );
    await pumpApp(
      tester,
      const ParcelThumb(
        category: ItemCategory.clothing,
        requestId: 12,
        mediaId: 501,
      ),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.byType(CategoryIcon), findsOneWidget);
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
