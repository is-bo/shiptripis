/// Parcel approval: the disclosure before paying, the paid-but-unpublished
/// state, the pending-approval detail, rejected refund states and the
/// rejection notification reason.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/request_detail.dart';

const _phone = DeviceProfile(name: '360x800', size: Size(360, 800));
const _reference = 'pp-42';

Map<String, dynamic> _place(int id, String name, String country, String zone) =>
    {
      'id': id,
      'country_code': country,
      'place_type': 'locality',
      'name': name,
      'display_label': name,
      'parent_name': '',
      'time_zone': zone,
      'matching_locality': {'id': id, 'name': name},
    };

Map<String, dynamic> _request(String status) => {
  'id': 42,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': 'Medicine',
  'description': '',
  'category': 'medicine',
  'requires_approval': true,
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': '0.50',
  'declared_value_eur_cents': 3500,
  'is_boosted': false,
  'pickup_place': _place(101, 'Paris', 'FR', 'Europe/Paris'),
  'delivery_place': _place(202, 'Algiers', 'DZ', 'Africa/Algiers'),
  'pickup_location': null,
  'delivery_location': null,
  'ready_window_start': '2099-01-02T09:00:00Z',
  'ready_window_end': '2099-01-02T11:00:00Z',
  'deadline_at': '2099-01-05T18:00:00Z',
  'deadline_passed': false,
  'media': <Object>[],
  'item_photo_media_id': null,
  'tracking_number': 'WSL-7K3M9QXD',
  'created_at': '2026-12-17T08:00:00Z',
  'updated_at': '2026-12-17T08:05:00Z',
};

Map<String, dynamic> _price() => {
  'currency': 'EUR',
  'economics': {'sender_total_minor': 5250},
  'pricing_version': 'v1',
  'actual_weight_kg': '0.50',
  'volumetric_weight_kg': '0.50',
  'chargeable_weight_kg': '0.50',
  'requires_approval': true,
};

Map<String, dynamic> _pricing(
  String status, {
  required String orderStatus,
  int? refundableMinor,
  bool deadlinePassed = false,
  String? autoRefundAt,
}) => {
  'delivery_request_id': 42,
  'request_status': status,
  'currency': 'EUR',
  'price': _price(),
  'boost': {'currency': 'EUR', 'boost_sender_cost_eur_cents': 0},
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': _reference,
    'amount_eur_cents': 5250,
    'paid_eur_cents': orderStatus == 'pending' ? 0 : 5250,
    'outstanding_eur_cents': orderStatus == 'pending' ? 5250 : 0,
    if (refundableMinor != null) 'refundable_currency': 'EUR',
    'refundable_amount_minor': ?refundableMinor,
    'order_status': orderStatus,
  },
  'deadline_passed': deadlinePassed,
  'auto_refund_at': autoRefundAt,
  'actions': {
    'can_pay': false,
    'can_edit_boost': false,
    'can_extend_deadline': deadlinePassed,
    'can_cancel': status != 'rejected',
  },
  'requires_approval': true,
};

Map<String, dynamic> _order(String status) => {
  'public_reference': _reference,
  'purpose': 'posting_deposit',
  'status': status,
  'amount_eur_cents': 5250,
  'paid_eur_cents': status == 'paid' ? 5250 : 0,
  'outstanding_eur_cents': status == 'paid' ? 0 : 5250,
  'delivery_request_id': 42,
  'checkout_state': status == 'paid' ? 'paid' : 'ready',
  'requires_approval': true,
  'providers': status == 'paid'
      ? <Object>[]
      : [
          {
            'provider': 'stripe',
            'available': true,
            'payment_currency': 'EUR',
            'settlement_amount_minor': 5250,
            'settlement_amount_exponent': 2,
            'supports_guest_payment': false,
          },
        ],
};

FakeBackend _detailBackend(
  String status, {
  required String orderStatus,
  int? refundableMinor,
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/parcels/42', FakeResponse(200, _request(status)))
  ..on(
    'GET',
    '/api/parcels/42/pricing',
    FakeResponse(
      200,
      _pricing(
        status,
        orderStatus: orderStatus,
        refundableMinor: refundableMinor,
      ),
    ),
  )
  ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));

FakeBackend _postingBackend(String requestStatus, Map<String, dynamic> order) =>
    FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on('GET', '/api/parcels/42', FakeResponse(200, _request(requestStatus)))
      ..on(
        'GET',
        '/api/parcels/42/posting-deposit',
        FakeResponse(200, {
          'request_status': requestStatus,
          'order': order,
          'price': _price(),
        }),
      )
      ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, order));

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  FakeBackend server,
) async {
  await pumpApp(
    tester,
    screen,
    container: containerFor(server),
    device: _phone,
    routed: true,
  );
  await tester.pumpAndSettle();
}

void main() {
  final l = lookupL(const Locale('en'));

  testWidgets('paying for an approval parcel discloses the staff review', (
    tester,
  ) async {
    final server = _postingBackend('awaiting_deposit', _order('pending'))
      ..on(
        'GET',
        '/api/payments/orders/$_reference/guest-link',
        FakeResponse(200, {
          'state': 'none',
          'currency': 'EUR',
          'communication_language': 'en',
          'can_create': false,
          'can_revoke': false,
        }),
      );
    await _pump(tester, const PostingPaymentScreen(requestId: 42), server);

    expect(find.text(l.moneyYouPay), findsWidgets);
    expect(find.text(l.parcelApprovalNotice), findsWidgets);
    expect(find.text(l.parcelApprovalPostPaymentBody), findsNothing);
    expect(find.text(l.publishedTitle), findsNothing);
  });

  testWidgets('paid parcel awaiting staff review is not shown as published', (
    tester,
  ) async {
    final server = _postingBackend('pending_approval', _order('paid'));
    await _pump(tester, const PostingPaymentScreen(requestId: 42), server);

    // The bar has no visible title here; it still names the page.
    expect(
      tester.widget<AppTopBar>(find.byType(AppTopBar)).title,
      l.parcelAwaitingApproval,
    );
    expect(find.text(l.guestPaidTitle), findsWidgets);
    expect(find.text(l.parcelApprovalPostPaymentBody), findsWidgets);
    expect(find.text(l.publishedViewParcelAction), findsWidgets);
    expect(find.text(l.publishedTitle), findsNothing);
    expect(find.text(l.publishedBody), findsNothing);
    expect(find.text(l.requestOpenTitle), findsNothing);
    expect(find.text(l.requestFindTravelers), findsNothing);
    expect(find.text(l.requestFindTraveler), findsNothing);
  });

  testWidgets('pending medicine without a title names its product, not Other', (
    tester,
  ) async {
    final server = _postingBackend('pending_approval', _order('paid'))
      ..on(
        'GET',
        '/api/parcels/42',
        FakeResponse(200, {
          ..._request('pending_approval'),
          'title': '',
          'products': [
            {
              'category': 'medicine',
              'category_labels': {
                'en': 'Medicine',
                'fr': 'Médicaments',
                'ar': 'أدوية',
              },
              'quantity': 1,
              'total_weight_kg': '0.50',
              'total_value_eur_cents': 3500,
            },
          ],
        }),
      );
    await _pump(tester, const PostingPaymentScreen(requestId: 42), server);

    expect(find.text('Medicine'), findsWidgets);
    expect(find.text(l.requestCategoryOther), findsNothing);
  });

  testWidgets('paid parcel is published only once the request is open', (
    tester,
  ) async {
    final server = _postingBackend('open', _order('paid'));
    await _pump(tester, const PostingPaymentScreen(requestId: 42), server);

    expect(
      tester.widget<AppTopBar>(find.byType(AppTopBar)).title,
      l.requestOpenTitle,
    );
    expect(find.text(l.publishedTitle), findsWidgets);
    expect(find.text(l.publishedBody), findsWidgets);
    expect(find.text(l.requestFindTraveler), findsOneWidget);
    expect(find.text(l.parcelAwaitingApproval), findsNothing);
    expect(find.text(l.parcelApprovalPostPaymentBody), findsNothing);
  });

  testWidgets('pending approval detail has no offers and no Boost', (
    tester,
  ) async {
    final server = _detailBackend('pending_approval', orderStatus: 'paid');
    await _pump(tester, const RequestDetailScreen(requestId: 42), server);

    expect(find.text(l.parcelAwaitingApproval), findsWidgets);
    expect(find.text(l.parcelApprovalTitle), findsWidgets);
    expect(find.text(l.parcelApprovalPostPaymentBody), findsWidgets);
    expect(find.textContaining(l.requestHeld('€52.50')), findsOneWidget);
    expect(find.text(l.parcelApprovalNotice), findsNothing);
    expect(find.text(l.requestFindTravelers), findsNothing);
    expect(find.text(l.requestFindTraveler), findsNothing);

    // A lazy list only builds what it shows: reach the end before claiming
    // the offers section is absent.
    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text(l.requestMatchesSection), findsNothing);
    expect(server.to('GET', '/api/matches'), isEmpty);

    // Back to the top, then open the details with the price in them.
    await tester.drag(find.byType(ListView), const Offset(0, 4000));
    await tester.pumpAndSettle();
    await openParcelDetails(tester);
    await tester.scrollUntilVisible(
      find.text(l.offerYouPaid),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text(l.offerYouPaid), findsWidgets);
    expect(find.text('€52.50'), findsWidgets);
    expect(find.textContaining('€42'), findsNothing);
    expect(find.textContaining('€10.50'), findsNothing);
    expect(find.textContaining('Wassla fee'), findsNothing);
    expect(find.text(l.boostSeenFirst), findsNothing);
    expect(find.text(l.boostSeenFirstNow), findsNothing);
    expect(find.text(l.boostAddAction), findsNothing);
  });

  testWidgets('pending approval detail shows a counted product description, '
      'never an envelope one', (tester) async {
    final server = _detailBackend('pending_approval', orderStatus: 'paid')
      ..on(
        'GET',
        '/api/parcels/42',
        FakeResponse(200, {
          ..._request('pending_approval'),
          'products': [
            {
              'category': 'medicine',
              'category_labels': {
                'en': 'Medicine',
                'fr': 'Médicaments',
                'ar': 'أدوية',
              },
              'description': '  Insulin pens  ',
              'quantity': 2,
              'total_weight_kg': '0.50',
              'total_value_eur_cents': 3500,
            },
            {
              'category': 'documents',
              'description': 'Never shown on an envelope',
              'total_value_eur_cents': 0,
            },
          ],
        }),
      );
    await _pump(tester, const RequestDetailScreen(requestId: 42), server);

    await openParcelDetails(tester);

    await tester.scrollUntilVisible(
      find.text('Insulin pens'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Insulin pens'), findsOneWidget);
    expect(find.text('Never shown on an envelope'), findsNothing);
  });

  for (final (orderStatus, badge) in [
    ('refund_pending', l.parcelRefundPending),
    ('refunded', l.parcelRefunded),
  ]) {
    testWidgets('rejected detail shows the $orderStatus badge and no amount', (
      tester,
    ) async {
      final server = _detailBackend(
        'rejected',
        orderStatus: orderStatus,
        refundableMinor: 9876,
      );
      final refundText = Money.eurCents(9876).format(const Locale('en'));
      await _pump(tester, const RequestDetailScreen(requestId: 42), server);

      expect(find.text(l.parcelRejectedTitle), findsWidgets);
      expect(find.text(l.parcelRejectedBody), findsWidgets);
      expect(find.text(badge), findsWidgets);
      expect(find.text(l.parcelRejected), findsNothing);
      expect(
        find.text(
          orderStatus == 'refund_pending'
              ? l.parcelRefunded
              : l.parcelRefundPending,
        ),
        findsNothing,
      );
      expect(find.text(l.moneyRefundToYou), findsNothing);
      expect(find.textContaining(refundText), findsNothing);
      expect(find.textContaining('9876'), findsNothing);

      await openParcelDetails(tester);
      await tester.scrollUntilVisible(
        find.text(l.moneyYouPay),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(l.moneyYouPay), findsWidgets);
      expect(find.text('€52.50'), findsWidgets);
      expect(find.textContaining('€42'), findsNothing);
      expect(find.textContaining('€10.50'), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.text(l.moneyRefundToYou), findsNothing);
      expect(find.textContaining(refundText), findsNothing);
      expect(find.textContaining('9876'), findsNothing);
    });
  }

  testWidgets(
    'pending approval detail past its deadline shows the refund date',
    (tester) async {
      final autoRefundAt = DateTime.utc(2026, 12, 29, 18);
      final server = _detailBackend('pending_approval', orderStatus: 'paid')
        ..on(
          'GET',
          '/api/parcels/42',
          FakeResponse(200, {
            ..._request('pending_approval'),
            'deadline_at': '2026-12-22T18:00:00Z',
            'deadline_passed': true,
          }),
        )
        ..on(
          'GET',
          '/api/parcels/42/pricing',
          FakeResponse(
            200,
            _pricing(
              'pending_approval',
              orderStatus: 'paid',
              deadlinePassed: true,
              autoRefundAt: autoRefundAt.toIso8601String(),
            ),
          ),
        );
      await _pump(tester, const RequestDetailScreen(requestId: 42), server);

      final day = LocaleFormats.dayMonth(
        const Locale('en'),
        autoRefundAt,
        zone: 'Africa/Algiers',
      );
      expect(
        find.textContaining(l.parcelApprovalPostPaymentBody),
        findsOneWidget,
      );
      expect(find.textContaining(day), findsOneWidget);
      expect(find.text(l.requestExtendDeadlineAction), findsOneWidget);
    },
  );

  test('parcel.cancelled approval_rejected parses and opens the request', () {
    final notification = AppNotification.fromJson(const {
      'id': 7,
      'channel': 'parcel.cancelled',
      'title': 'Your request was not approved',
      'about': 'Winter shoes · Paris → Algiers',
      'next_step': 'A full refund has been started.',
      'payload': {'parcel_id': 42, 'reason': 'approval_rejected'},
    });
    expect(notification.channel, NotificationChannel.parcelCancelled);
    expect(notification.title, 'Your request was not approved');
    expect(notification.parcelId, 42);
    expect(notification.destination, isA<OpenRequest>());
    expect((notification.destination! as OpenRequest).requestId, 42);
  });
}
