library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/parcel_catalogue.dart';

void main() {
  test('airport place parses the backend-owned matching locality', () {
    final place = CanonicalPlace.fromJson({
      'id': 9001,
      'country_code': 'FR',
      'place_type': 'airport',
      'name': 'Paris Charles de Gaulle',
      'display_label': 'Paris Charles de Gaulle',
      'parent_name': '',
      'iata_code': 'CDG',
      'latitude': '49.009700',
      'longitude': '2.547900',
      'matching_locality': {'id': 75056, 'name': 'Paris'},
      'search_relation': 'serves_place',
      'search_context': {'id': 75056, 'name': 'Paris'},
    });

    expect(place.isAirport, isTrue);
    expect(place.iataCode, 'CDG');
    expect(place.matchingLocalityId, 75056);
    expect(place.matchingLocalityName, 'Paris');
    expect(place.searchRelation, CanonicalPlaceSearchRelation.servesPlace);
    expect(place.searchContextName, 'Paris');
  });

  test('Sender draft names the two canonical places and no meeting point', () {
    final base = DeliveryRequestDraft(
      pickupPlaceId: 101,
      deliveryPlaceId: 202,
      readyWindowStart: DateTime.utc(2026, 9, 3, 10),
      readyWindowEnd: DateTime.utc(2026, 9, 3, 12),
      deadlineAt: DateTime.utc(2026, 9, 5),
      products: const [
        ParcelProduct(
          category: 'clothing',
          subcategory: 'clothes',
          quantity: 1,
          totalWeightKg: 2,
          totalValueEurCents: 10000,
        ),
      ],
      title: 'A sealed box',
      itemPhotoMediaId: 7001,
      acknowledgements: const SafetyAcknowledgements(
        descriptionIsAccurate: true,
        itemIsLegal: true,
        noProhibitedGoods: true,
        declaredValueIsAccurate: true,
        customsResponsibilitiesUnderstood: true,
      ),
    );

    expect(base.toJson()['pickup_place_id'], 101);
    expect(base.toJson()['delivery_place_id'], 202);
    // The draft names each product line; parcel totals are never sent.
    expect(base.toJson()['products'], [
      {
        'category': 'clothing',
        'subcategory': 'clothes',
        'quantity': 1,
        'total_weight_kg': '2.00',
        'total_value_eur_cents': 10000,
      },
    ]);
    for (final singleton in [
      'actual_weight_kg',
      'declared_value_eur_cents',
      'category',
    ]) {
      expect(base.toJson().containsKey(singleton), isFalse, reason: singleton);
    }
    // Senders no longer choose an exact meeting point (R3).
    expect(base.toJson().containsKey('pickup_location_id'), isFalse);
    expect(base.toJson().containsKey('delivery_location_id'), isFalse);
  });

  test(
    'Traveler JourneyLeg sends canonical endpoints, order, mode and capacity',
    () {
      final draft = JourneyLegDraft(
        position: 1,
        mode: TransportModeDraft.drive,
        originPlaceId: 301,
        destinationPlaceId: 302,
        departAt: DateTime.utc(2026, 9, 4, 8),
        arriveAt: DateTime.utc(2026, 9, 4, 12),
        capacityKg: 8.5,
      );

      expect(draft.toJson(), containsPair('origin_place_id', 301));
      expect(draft.toJson(), containsPair('destination_place_id', 302));
      expect(draft.toJson(), containsPair('position', 1));
      expect(draft.toJson(), containsPair('mode', 'DRIVE'));
    },
  );
}
