/// UX phase 1 list projections: the keys a list row carries and a detail row
/// does not.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/delivery_request.dart';

void main() {
  group('Deal list projection', () {
    test('parses counterparty, parcel and open_issue from a list row', () {
      final deal = Deal.fromJson(const {
        'id': 4,
        'sender_id': 20,
        'traveler_id': 30,
        'status': 'funded',
        'is_legacy': false,
        'counterparty': {
          'id': 30,
          'name': 'Yacine',
          'photo': {'url': 'https://example.test/p.jpg', 'version': 'v1'},
        },
        'parcel': {
          'title': "Karim's clothes",
          'category': 'clothing',
          'weight_kg': '3.00',
        },
        'open_issue': true,
      });

      expect(deal.counterparty?.id, 30);
      expect(deal.counterparty?.name, 'Yacine');
      expect(deal.counterparty?.photo?.version, 'v1');
      expect(deal.parcel?.title, "Karim's clothes");
      expect(deal.parcel?.category, ItemCategory.clothing);
      expect(deal.parcel?.weightKg, 3.0);
      expect(deal.openIssue, isTrue);
    });

    test('a detail payload without the keys parses to null and false', () {
      final deal = Deal.fromJson(const {
        'id': 4,
        'sender_id': 20,
        'traveler_id': 30,
        'status': 'funded',
        'is_legacy': false,
      });

      expect(deal.counterparty, isNull);
      expect(deal.parcel, isNull);
      expect(deal.openIssue, isFalse);
    });

    test('a missing weight and a missing photo stay null', () {
      final deal = Deal.fromJson(const {
        'id': 4,
        'sender_id': 20,
        'traveler_id': 30,
        'status': 'funded',
        'is_legacy': false,
        'counterparty': {'id': 30, 'name': 'Yacine', 'photo': null},
        'parcel': {'title': 'Box', 'category': 'other', 'weight_kg': null},
      });

      expect(deal.counterparty?.photo, isNull);
      expect(deal.parcel?.weightKg, isNull);
    });
  });

  group('Chat thread projection', () {
    test('parses viewer role, parcel and cities from a thread row', () {
      final thread = ChatThread.fromJson(const {
        'match_id': 55,
        'counterparty_id': 9,
        'counterparty_name': 'Yacine',
        'status': 'accepted',
        'can_send': true,
        'unread_count': 0,
        'viewer_role': 'sender',
        'parcel': {'title': "Karim's clothes", 'category': 'clothing'},
        'pickup_city': 'Paris',
        'delivery_city': 'Algiers',
      });

      expect(thread.viewerRole, 'sender');
      expect(thread.parcelTitle, "Karim's clothes");
      expect(thread.parcelCategory, 'clothing');
      expect(thread.pickupCity, 'Paris');
      expect(thread.deliveryCity, 'Algiers');
    });

    test('a thread row without the keys parses to null and empty', () {
      final thread = ChatThread.fromJson(const {
        'match_id': 55,
        'counterparty_id': 9,
        'counterparty_name': 'Yacine',
        'status': 'accepted',
        'can_send': false,
        'unread_count': 0,
      });

      expect(thread.viewerRole, isNull);
      expect(thread.parcelTitle, '');
      expect(thread.parcelCategory, '');
      expect(thread.pickupCity, isNull);
      expect(thread.deliveryCity, isNull);
    });
  });
}
