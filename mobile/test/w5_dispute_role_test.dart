/// W5: the dispute form and detail screen speak to the viewer's role, and a
/// resolved dispute no longer claims the payout is still on hold.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/deals/deal_parts.dart' show asSentence;
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/disputes/dispute_open_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _viewerId = 42;

Map<String, dynamic> _deal({required int senderId, required int travelerId}) =>
    {
      'id': 7,
      'sender_id': senderId,
      'traveler_id': travelerId,
      'status': 'picked_up',
      'is_legacy': false,
      'leg_allocations': <Object>[],
      'available_actions': ['open_dispute'],
      'pickup_confirmed_at': '2026-09-01T08:00:00Z',
      'protection_ends_at': '2026-09-03T08:00:00Z',
    };

Map<String, dynamic> _dispute({
  required String status,
  required String category,
  required String openedByRole,
  required int openedById,
  required bool viewerIsTraveler,
  String? resolution,
  bool payoutFrozen = true,
}) => {
  'id': 9,
  'public_reference': 'DSP-9',
  'deal_id': 7,
  'deal_status': status == 'resolved' ? 'completed' : 'disputed',
  'status': status,
  'category': category,
  'reason_text': 'The parcel did not arrive.',
  'opened_by_id': openedById,
  'opened_by_role': openedByRole,
  'opened_at': '2026-08-29T09:00:00Z',
  'protection_ends_at': '2026-09-01T09:00:00Z',
  'resolution': resolution,
  if (viewerIsTraveler)
    'traveler_payout_eur_cents': resolution == 'full_traveler_payout'
        ? 3000
        : resolution == 'partial_split'
        ? 1500
        : 0
  else ...{
    'collected_total_eur_cents': 3500,
    'sender_refund_eur_cents': resolution == 'full_sender_refund'
        ? 3500
        : resolution == 'partial_split'
        ? 2000
        : 0,
  },
  'resolution_note': null,
  'resolved_at': status == 'resolved' ? '2026-08-30T12:00:00Z' : null,
  'closed_at': null,
  'payout_frozen': payoutFrozen,
  'payout_already_settled': false,
  'evidence': <Object>[],
  'events': <Object>[],
};

Future<void> _pumpOpen(
  WidgetTester tester, {
  required int senderId,
  required int travelerId,
}) async {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on(
      'GET',
      '/api/deals/7',
      FakeResponse(200, _deal(senderId: senderId, travelerId: travelerId)),
    );
  await pumpApp(
    tester,
    const DisputeOpenScreen(dealId: 7),
    container: containerFor(backend),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpDetail(
  WidgetTester tester,
  Map<String, dynamic> dispute,
) async {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/disputes/9', FakeResponse(200, dispute));
  await pumpApp(
    tester,
    const DisputeDetailScreen(disputeId: 9),
    container: containerFor(backend),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sender sees sender wording and all sender reasons', (
    tester,
  ) async {
    await _pumpOpen(tester, senderId: _viewerId, travelerId: 99);
    final l = L.of(tester.element(find.byType(DisputeOpenScreen)));

    expect(
      find.text(asSentence(l.disputeStopsMoneyTitle(l.dealTheTraveler))),
      findsOneWidget,
    );
    expect(
      find.text(l.disputeOpenNoticeSender(l.dealTheTraveler)),
      findsOneWidget,
    );
    expect(find.text(l.disputePausesYours), findsNothing);

    for (final label in [
      l.disputeReasonNotDelivered,
      l.disputeReasonDamaged,
      l.disputeReasonWrongItem,
      l.disputeReasonLate,
      asSentence(l.disputeReasonNoShow(l.dealTheTraveler)),
      l.disputeReasonPayment,
      l.disputeCategoryOther,
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text(l.disputeCategoryNotAsDescribed), findsNothing);
    expect(
      find.text(asSentence(l.disputeReasonNoShow(l.dealTheSender))),
      findsNothing,
    );
  });

  testWidgets('traveler sees traveler wording and only traveler reasons', (
    tester,
  ) async {
    await _pumpOpen(tester, senderId: 99, travelerId: _viewerId);
    final l = L.of(tester.element(find.byType(DisputeOpenScreen)));

    expect(find.text(l.disputePausesYours), findsOneWidget);
    expect(find.text(l.disputeChatReadNotice(l.dealTheSender)), findsOneWidget);
    expect(
      find.text(asSentence(l.disputeStopsMoneyTitle(l.dealTheSender))),
      findsNothing,
    );

    for (final label in [
      asSentence(l.disputeReasonNoShow(l.dealTheSender)),
      l.disputeCategoryNotAsDescribed,
      l.disputeReasonPayment,
      l.disputeCategoryOther,
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in [
      l.disputeReasonNotDelivered,
      l.disputeReasonDamaged,
      l.disputeReasonWrongItem,
      l.disputeReasonLate,
    ]) {
      expect(find.text(label), findsNothing);
    }
  });

  for (final traveler in [false, true]) {
    testWidgets('active dispute hold wording follows the '
        '${traveler ? 'traveler' : 'sender'} role', (tester) async {
      await _pumpDetail(
        tester,
        _dispute(
          status: 'under_review',
          category: 'damaged',
          openedByRole: 'sender',
          openedById: traveler ? 99 : _viewerId,
          viewerIsTraveler: traveler,
        ),
      );
      final l = L.of(tester.element(find.byType(DisputeDetailScreen)));
      expect(
        find.text(
          traveler
              ? l.disputePayoutFrozenTravelerTitle
              : l.disputeStaysWithUs('€35'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          traveler
              ? l.disputeStaysWithUs('€35')
              : l.disputePayoutFrozenTravelerTitle,
        ),
        findsNothing,
      );
      expect(
        find.text(
          traveler ? l.disputeFreezesPayoutBody : l.disputeStaysWithUsBody,
        ),
        findsOneWidget,
      );
    });
  }

  final outcomes =
      <
        ({
          String resolution,
          String Function(L) senderBody,
          String Function(L) travelerBody,
          String Function(L) title,
        })
      >[
        (
          resolution: 'full_traveler_payout',
          senderBody: (l) => l.disputeNoRefundSentTitle,
          travelerBody: (l) => l.disputeSentLikeOtherPayTitle,
          title: (l) => l.disputeDecidedTravelerPaidTravelerTitle,
        ),
        (
          resolution: 'full_sender_refund',
          senderBody: (l) => l.disputeBackHowPaidTitle,
          travelerBody: (l) => l.disputeNoPayoutSentTitle,
          title: (l) => l.disputeDecidedRefundSenderTitle,
        ),
        (
          resolution: 'partial_split',
          senderBody: (l) => l.disputeBackHowPaidTitle,
          travelerBody: (l) => l.disputeSentLikeOtherPayTitle,
          title: (l) => l.disputeDecidedSplitSenderTitle,
        ),
      ];

  for (final outcome in outcomes) {
    for (final traveler in [false, true]) {
      testWidgets('resolved ${outcome.resolution} replaces hold with the '
          '${traveler ? 'traveler' : 'sender'} outcome', (tester) async {
        await _pumpDetail(
          tester,
          _dispute(
            status: 'resolved',
            category: traveler ? 'not_as_described' : 'no_show',
            openedByRole: 'traveler',
            openedById: traveler ? _viewerId : 99,
            viewerIsTraveler: traveler,
            resolution: outcome.resolution,
            payoutFrozen: true,
          ),
        );
        final l = L.of(tester.element(find.byType(DisputeDetailScreen)));

        expect(find.text(l.disputePayoutFrozenTitle), findsNothing);
        expect(find.text(l.disputePayoutFrozenTravelerTitle), findsNothing);
        expect(find.text(l.disputeFreezesPayoutBody), findsNothing);
        expect(find.text(l.disputeStaysWithUsBody), findsNothing);
        final expectedTitle = switch (outcome.resolution) {
          'full_traveler_payout' =>
            traveler
                ? l.disputeDecidedTravelerPaidTravelerTitle
                : l.disputeDecidedTravelerPaidSenderTitle(l.dealTheTraveler),
          'full_sender_refund' =>
            traveler
                ? l.disputeDecidedRefundTravelerTitle
                : l.disputeDecidedRefundSenderTitle,
          _ =>
            traveler
                ? l.disputeDecidedSplitTravelerTitle
                : l.disputeDecidedSplitSenderTitle,
        };
        expect(find.text(expectedTitle), findsOneWidget);
        expect(
          find.text(traveler ? outcome.travelerBody(l) : outcome.senderBody(l)),
          findsOneWidget,
        );
        expect(find.textContaining('Wassla fee'), findsNothing);
        if (traveler) {
          expect(find.text(l.moneyYouReceive), findsOneWidget);
          expect(find.text(l.moneyTotalPaid), findsNothing);
          expect(find.text(l.moneyRefundToYou), findsNothing);
          expect(find.text(l.disputeCategoryNotAsDescribed), findsOneWidget);
        } else {
          expect(find.text(l.disputeOfYouPaid('€35')), findsOneWidget);
          expect(find.text(l.moneyRefundToYou), findsOneWidget);
          expect(find.text(l.moneyYouReceive), findsNothing);
        }
      });
    }
  }

  testWidgets('a photo sent as evidence shows on its tile, a note asks for no '
      'file', (tester) async {
    Map<String, dynamic> item(int id, String kind, {required bool file}) => {
      'id': id,
      'dispute_id': 9,
      'submitted_by_id': _viewerId,
      'kind': kind,
      'has_file': file,
      'created_at': '2026-08-29T10:00:00Z',
    };
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/disputes/9',
        FakeResponse(200, {
          ..._dispute(
            status: 'open',
            category: 'damaged',
            openedByRole: 'sender',
            openedById: _viewerId,
            viewerIsTraveler: false,
          ),
          'evidence': [
            item(1, 'photo', file: true),
            {...item(2, 'text', file: false), 'text': 'The box was open.'},
          ],
        }),
      )
      ..on(
        'GET',
        '/api/disputes/9/evidence/1/url',
        const FakeResponse(200, {
          'url': 'https://storage.invalid/signed/evidence.jpg',
          'kind': 'photo',
        }),
      );
    await pumpApp(
      tester,
      const DisputeDetailScreen(disputeId: 9),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();

    // The support row below carries the Wassla mark, an asset, not evidence.
    final shown =
        tester
                .widget<Image>(
                  find.byWidgetPredicate(
                    (w) => w is Image && w.image is ResizeImage,
                  ),
                )
                .image
            as ResizeImage;
    expect(
      (shown.imageProvider as NetworkImage).url,
      'https://storage.invalid/signed/evidence.jpg',
    );
    expect(backend.to('GET', '/api/disputes/9/evidence/1/url'), hasLength(1));
    expect(backend.to('GET', '/api/disputes/9/evidence/2/url'), isEmpty);
  });
}
