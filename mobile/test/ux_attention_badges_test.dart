/// The tab badges count each delivery once, on the side the member is on.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/offer.dart';

import 'support/fake_api.dart';

Deal _deal(int id, {required int sender, required int traveler}) =>
    Deal.fromJson({
      'id': id,
      'sender_id': sender,
      'traveler_id': traveler,
      'status': 'funded',
    });

void main() {
  test('badges split by side and count one delivery once', () {
    final container = ProviderContainer(
      overrides: [
        accountProvider.overrideWithValue(Account.fromJson(meFixture(id: 1))),
        currentDealsProvider.overrideWithValue(
          AsyncValue.data([
            _deal(5, sender: 1, traveler: 2),
            _deal(6, sender: 2, traveler: 1),
          ]),
        ),
        matchesProvider.overrideWithValue(const AsyncValue.data(<Match>[])),
        attentionProvider.overrideWithValue(const [
          AttentionItem(reason: AttentionReason.revealPickupCode, dealId: 5),
          AttentionItem(reason: AttentionReason.recipientRequired, dealId: 5),
          AttentionItem(reason: AttentionReason.submitPickupCode, dealId: 6),
          // A request id equal to a deal id is still another parcel.
          AttentionItem(reason: AttentionReason.postingPayment, requestId: 5),
          AttentionItem(reason: AttentionReason.kycRequired),
        ]),
      ],
    );
    addTearDown(container.dispose);

    final badges = container.read(attentionBadgesProvider);
    expect(badges.parcels, 2);
    expect(badges.trips, 2);
  });
}
