/// UX redesign phase 5, part A: the required usability scenarios.
///
/// Each test walks the real screens as a person would and checks the visible
/// outcome. The scenarios cover the guest front page, posting and paying,
/// saving and publishing a trip, sending and carrying at once, offers, the
/// handovers, the 30-minute safety period, multi-stop trips, payment
/// failures, changed times, disputes and reopening the app.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/transport_rules.dart' show LegMode;
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/common/parcel_context.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/pickup_screen.dart';
import 'package:shiptrip/features/deals/recipient_screen.dart';
import 'package:shiptrip/features/deals/schedule_change_answer_screen.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/onboarding/benefits_screen.dart';
import 'package:shiptrip/features/parcels/my_parcels_screen.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/features/trips/my_trips_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/journey_form_walk.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _rtlPhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _tall = DeviceProfile(name: 'tall (360x2200)', size: Size(360, 2200));
const _en = Locale('en');

String _future() =>
    DateTime.now().toUtc().add(const Duration(days: 10)).toIso8601String();

String _eur(int cents, Locale locale) => Money.eurCents(cents).format(locale);

/// The next time a tester may present as a server clock value.
String _minutesFromNow(int minutes) =>
    DateTime.now().toUtc().add(Duration(minutes: minutes)).toIso8601String();

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  int frames = 80,
}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
}

Future<void> _scrollToTop(WidgetTester tester) async {
  if (_verticalScroll.evaluate().isEmpty) return;
  await tester.drag(_verticalScroll.first, const Offset(0, 5000));
  await tester.pumpAndSettle();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  double delta = 200,
}) async {
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: _verticalScroll.first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// Full-app boot
// ---------------------------------------------------------------------------

class _IdleConnection implements NotificationSocketConnection {
  final _controller = StreamController<dynamic>();
  @override
  Stream<dynamic> get stream => _controller.stream;
  @override
  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}

/// Boots the real app over [backend] from a fresh container, as `main` does.
Future<ProviderContainer> _bootApp(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _phone,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = device.size;
  addTearDown(tester.view.reset);
  if (device.textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = device.textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final settings = DeviceSettings()..locale = locale;
  final session = backend.session;
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      deviceSettingsProvider.overrideWithValue(settings),
      sessionCoreProvider.overrideWithValue(session),
      fakeApiClient(backend),
      notificationSocketProvider.overrideWithValue(
        NotificationSocket(connector: (_, _) async => _IdleConnection()),
      ),
    ],
  );
  await pumpMemberApp(tester, session, () => container);
  await _settle(tester, 30);
  return shownContainer(tester);
}

Future<void> _shutdownApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await _settle(tester, 5);
}

/// The shell's reads answered from the given lists, with everything discovery
/// and support related calm.
FakeBackend _appBackend({
  List<Map<String, dynamic>> deals = const [],
  List<Map<String, dynamic>> requests = const [],
  List<Map<String, dynamic>> journeys = const [],
  List<Map<String, dynamic>> matches = const [],
}) => discoveryBackend()
  ..on('GET', '/api/chat/threads', const FakeResponse(200, <Object>[]))
  ..on(
    'GET',
    '/api/journeys/progress/pending',
    const FakeResponse(200, {'results': <Object>[]}),
  )
  ..handle('GET', '/api/deals', (request) {
    if (request.query['status'] != null) {
      return const FakeResponse(200, {'count': 0});
    }
    if (request.query['scope'] == 'history') {
      return const FakeResponse(200, <Object>[]);
    }
    return FakeResponse(200, deals);
  })
  ..on('GET', '/api/parcels', FakeResponse(200, requests))
  ..on('GET', '/api/journeys', FakeResponse(200, journeys))
  ..on('GET', '/api/matches', FakeResponse(200, matches));

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppNavigationBar),
      matching: find.text(label),
    ),
  );
  await _settle(tester, 15);
}

/// url_launcher's default channel, answering "opened" to every launch.
void _stubBrowser(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/url_launcher'),
    (call) async => true,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    ),
  );
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'iata_code': null,
  'country_code': country,
  'parent_name': '',
  'matching_locality_id': id,
  'matching_locality_name': name,
};

Map<String, dynamic> _leg({
  required int id,
  required int position,
  required String mode,
  required String from,
  required String to,
  String fromCountry = 'FR',
  String toCountry = 'DZ',
  String depart = '2026-12-22T10:00:00Z',
  String arrive = '2026-12-22T13:00:00Z',
  bool proofRequired = false,
  String proofState = 'not_required',
  String flightNumber = '',
}) => {
  'id': id,
  'position': position,
  'mode': mode,
  'origin_place': _place(100 + id, from, fromCountry),
  'destination_place': _place(200 + id, to, toCountry),
  'depart_at': depart,
  'arrive_at': arrive,
  'capacity_kg': '12.00',
  'capacity_parcels': 3,
  'flight_number': flightNumber,
  'has_approved_proof': proofRequired && proofState == 'approved',
  'proof_required': proofRequired,
  'proof_state': proofState,
  'distance_meters': 300000,
  'proofs': <Object>[],
};

Map<String, dynamic> _journey({
  int id = 501,
  String status = 'active',
  List<Map<String, dynamic>>? legs,
  String startName = 'Paris',
  String endName = 'Algiers',
}) => {
  'id': id,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': status,
  'notes': '',
  'editable': false,
  'edit_blocked_code': 'journey_not_editable',
  'published_at': status == 'draft' ? null : '2026-12-01T08:00:00Z',
  'start_place': _place(501, startName, 'FR'),
  'destination_place': _place(502, endName, 'DZ'),
  'start_location': null,
  'destination_location': null,
  'legs':
      legs ??
      [_leg(id: 1, position: 0, mode: 'DRIVE', from: startName, to: endName)],
};

Map<String, dynamic> _deal({
  required int id,
  required String status,
  required int senderId,
  required int travelerId,
  required String counterpartyName,
  String title = 'Winter clothes',
  String category = 'clothing',
  double? weightKg = 2.5,
  String pickup = 'Paris',
  String delivery = 'Algiers',
  int? journeyId,
  int? matchId,
  int? requestId,
  Map<String, dynamic> attention = const {},
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  bool openIssue = false,
  int travelerMinor = 3000,
  String currency = 'EUR',
  Map<String, dynamic>? dispute,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'activity_state': status == 'completed' ? 'completed' : 'active',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'delivery_request_id': requestId,
  'journey_id': journeyId,
  'match_id': matchId,
  'pickup_city': pickup,
  'delivery_city': delivery,
  'counterparty': {
    'id': senderId == 42 ? travelerId : senderId,
    'name': counterpartyName,
    'photo': null,
  },
  'parcel': {'title': title, 'category': category, 'weight_kg': weightKg},
  'tracking_number': 'WSL-7K3M9QXD',
  'open_issue': openIssue,
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
    ...attention,
  },
  'terms': {
    'currency': currency,
    'is_legacy': false,
    'traveler_reward_minor': travelerMinor,
    'traveler_total_minor': travelerMinor,
  },
  'funded_at': '2026-12-17T09:00:00Z',
  'pickup_confirmed_at': pickupConfirmedAt,
  'delivery_confirmed_at': deliveryConfirmedAt,
  'dispute': dispute,
};

Map<String, dynamic> _dealDetail({
  required int id,
  required String status,
  required int senderId,
  required int travelerId,
  String counterpartyName = 'Karim',
  String title = 'Winter clothes',
  String category = 'clothing',
  double? weightKg = 2.5,
  String pickup = 'Paris',
  String delivery = 'Algiers',
  int? journeyId,
  int? matchId,
  bool recipientRecorded = true,
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
  bool canRevealDelivery = false,
  bool canSubmitDelivery = false,
  bool inBuffer = false,
  String? deliveryCodeAvailableAt,
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  String? protectionEndsAt,
  bool canRate = false,
  bool openIssue = false,
  Map<String, dynamic>? dispute,
  int travelerMinor = 3000,
  String currency = 'EUR',
}) {
  final isSender = senderId == 42;
  final row = _deal(
    id: id,
    status: status,
    senderId: senderId,
    travelerId: travelerId,
    counterpartyName: counterpartyName,
    title: title,
    category: category,
    weightKg: weightKg,
    pickup: pickup,
    delivery: delivery,
    journeyId: journeyId,
    matchId: matchId,
    attention: {
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': canRevealDelivery,
      'can_submit_delivery_code': canSubmitDelivery,
      'can_rate': canRate,
    },
    pickupConfirmedAt: pickupConfirmedAt,
    deliveryConfirmedAt: deliveryConfirmedAt,
    openIssue: openIssue,
    travelerMinor: travelerMinor,
    currency: currency,
    dispute: dispute,
  );
  return {
    ...row,
    'funded_at': status == 'payment_required' ? null : '2026-12-17T09:00:00Z',
    'delivery_code_available_at': deliveryCodeAvailableAt,
    'protection_ends_at': protectionEndsAt,
    'available_actions': <String>[],
    'recipient': recipientRecorded
        ? (isSender
              ? {
                  'full_name': 'Amina Recipient',
                  'email': 'recipient@example.invalid',
                  'phone': '+213555000111',
                  'revision': 1,
                  'updated_at': '2026-12-17T09:10:00Z',
                }
              : {'recorded': true})
        : null,
    'handover': {
      'deal_status': status,
      'in_delivery_code_buffer': inBuffer,
      'pickup': {
        'exists': pickupConfirmedAt == null,
        'status': pickupConfirmedAt == null ? 'active' : 'used',
      },
      'delivery': {
        'exists': deliveryConfirmedAt != null || inBuffer,
        'status': deliveryConfirmedAt != null
            ? 'used'
            : (inBuffer ? 'buffered' : 'active'),
      },
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': canRevealDelivery,
      'can_submit_delivery_code': canSubmitDelivery,
      'traveler_can_view_delivery_code': false,
      'delivery_code_available_at': deliveryCodeAvailableAt,
      'pickup_confirmed_at': pickupConfirmedAt,
      'delivery_confirmed_at': deliveryConfirmedAt,
    },
    'ratings': {
      'deal_id': id,
      'state': canRate ? 'available' : 'expired',
      'viewer_role': isSender ? 'sender' : 'traveler',
      'window_open': canRate,
      'can_rate': canRate,
      'submitted': false,
      'counterparty_submitted': false,
      'both_sides_submitted': false,
      'allowed_tags': <String>[],
      'ratings': <Object>[],
    },
    if (protectionEndsAt != null)
      'protection': {
        'protection_ends_at': protectionEndsAt,
        'delivery_confirmed_at': deliveryConfirmedAt,
      },
  };
}

Map<String, dynamic> _problems({
  String role = 'sender',
  List<String> kinds = const [],
  List<Map<String, dynamic>> results = const [],
}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': role,
  'no_show_kind': role == 'sender' ? 'traveler_no_show' : 'sender_unavailable',
  'can_report_no_show': false,
  'no_show_reason': 'pickup_time_not_reached',
  'no_show_available_at': null,
  'reportable_kinds': kinds,
  'claimable_kinds': <String>[],
  'photo_kinds': <String>[],
  'results': results,
};

Map<String, dynamic> _problem(
  int id,
  String kind, {
  String status = 'open',
  String role = 'sender',
  bool mine = true,
  String note = '',
}) => {
  'id': id,
  'kind': kind,
  'status': status,
  'reporter_role': role,
  'reported_by_me': mine,
  'note': note,
  'escalated': false,
  'created_at': '2026-12-17T10:30:00Z',
  'acknowledged_at': null,
  'closed_at': null,
};

Map<String, dynamic> _requestJson({
  int id = 42,
  String status = 'open',
  String title = 'Winter clothes',
}) => {
  'id': id,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': title,
  'description': '',
  'category': 'clothing',
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': '2.5',
  'deadline_at': _future(),
  'traveler_reward_eur_cents': 3000,
  'pickup_place': _place(1, 'Paris', 'FR'),
  'delivery_place': _place(2, 'Algiers', 'DZ'),
  'pickup_location': null,
  'delivery_location': null,
  'media': <Object>[],
  'item_photo_media_id': null,
  'tracking_number': 'WSL-7K3M9QXD',
  'created_at': '2026-12-01T08:00:00Z',
  'updated_at': '2026-12-01T08:00:00Z',
};

Map<String, dynamic> _priceJson() => const {
  'currency': 'EUR',
  'traveler_reward_eur_cents': 3000,
  'economics': {
    'traveler_reward_minor': 3000,
    'commission_rate_bps': 2500,
    'platform_fee_minor': 750,
    'sender_total_minor': 3750,
  },
  'commission_rate_bps': 2500,
  'pricing_version': 'v1',
  'actual_weight_kg': '2.50',
  'volumetric_weight_kg': '1.50',
  'chargeable_weight_kg': '2.50',
};

Map<String, dynamic> _requestPricing({
  String status = 'open',
  bool canPay = false,
}) => {
  'delivery_request_id': 42,
  'request_status': status,
  'currency': 'EUR',
  'price': _priceJson(),
  'boost': {'currency': 'EUR', 'boost_eur_cents': 0},
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': 'posting-ref',
    'amount_eur_cents': 3750,
    'paid_eur_cents': canPay ? 0 : 3750,
    'outstanding_eur_cents': canPay ? 3750 : 0,
    'order_status': canPay ? 'pending' : 'paid',
  },
  'deadline_passed': false,
  'auto_refund_at': null,
  'actions': {
    'can_pay': canPay,
    'can_edit_boost': !canPay,
    'can_extend_deadline': false,
    'can_cancel': false,
  },
};

Map<String, dynamic> _attempt(String status, {String? checkoutUrl}) => {
  'id': 3,
  'provider': 'stripe',
  'status': status,
  'amount_eur_cents': 3750,
  'payment_currency': 'EUR',
  'is_guest_payment': false,
  'failure_code': status == 'failed' ? 'card_declined' : '',
  'expires_at': '2099-01-01T00:00:00Z',
  'checkout_url': ?checkoutUrl,
};

Map<String, dynamic> _postingOrder({required bool paid, bool failed = false}) =>
    {
      'public_reference': 'posting-ref',
      'purpose': 'posting_deposit',
      'status': paid ? 'paid' : 'pending',
      'currency': 'EUR',
      'amount_eur_cents': 3750,
      'deposit_credit_eur_cents': 0,
      'paid_eur_cents': paid ? 3750 : 0,
      'outstanding_eur_cents': paid ? 0 : 3750,
      'delivery_request_id': 42,
      'tracking_number': 'WSL-7K3M9QXD',
      'checkout_state': 'ready',
      'attempts': failed
          ? [_attempt('failed')]
          : (paid ? [_attempt('succeeded')] : <Object>[]),
      'refunds': <Object>[],
      'providers': paid
          ? <Object>[]
          : [
              {
                'provider': 'stripe',
                'available': true,
                'payment_currency': 'EUR',
                'settlement_currency': 'EUR',
                'settlement_amount_minor': 3750,
                'settlement_amount_exponent': 2,
                'supports_guest_payment': false,
              },
            ],
      'settlement': {
        'is_settled': paid,
        'purpose': 'posting_deposit',
        'currency': 'EUR',
        'amount_eur_cents': 3750,
        'paid_eur_cents': paid ? 3750 : 0,
        'remaining_eur_cents': paid ? 0 : 3750,
      },
    };

Map<String, dynamic> _dealOrder({bool failed = false}) => {
  'public_reference': 'deal-ref',
  'purpose': 'deal_balance',
  'status': 'pending',
  'currency': 'EUR',
  'amount_eur_cents': 8750,
  'deposit_credit_eur_cents': 6250,
  'paid_eur_cents': 0,
  'outstanding_eur_cents': 2500,
  'deal_id': 7,
  'checkout_state': 'ready',
  'attempts': failed ? [_attempt('failed')] : <Object>[],
  'refunds': <Object>[],
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_currency': 'EUR',
      'settlement_amount_minor': 2500,
      'settlement_amount_exponent': 2,
      'supports_guest_payment': false,
    },
  ],
};

Map<String, dynamic> _matchForRequest({
  String status = 'pending',
  int? dealId,
  String offerStatus = 'pending',
}) => {
  'id': 701,
  'parcel_id': 42,
  'journey_id': 9,
  'deal_id': dealId,
  'sender_id': 42,
  'traveler_id': 99,
  'sender_name': 'Amina',
  'traveler_name': 'Karim',
  'status': status,
  'latest_offer': {
    'id': 901,
    'match': 701,
    'status': offerStatus,
    'currency': 'EUR',
    'traveler_reward_minor': 3000,
    'traveler_total_minor': 3000,
    'sender_total_minor': 3750,
    'sender_total_with_boost_minor': 3750,
    'platform_fee_minor': 750,
    'awaiting_party': offerStatus == 'pending' ? 'traveler' : null,
    'awaiting_user_id': offerStatus == 'pending' ? 99 : null,
    'allowed_actions': offerStatus == 'pending'
        ? const ['accept', 'decline']
        : const <String>[],
    'expires_at': offerStatus == 'pending' ? _future() : null,
  },
};

Map<String, dynamic> _askMatch({
  required int id,
  required int offerId,
  required int parcelId,
  required String senderName,
  required String parcelTitle,
  required int travelerTotalMinor,
  int journeyId = 501,
}) => {
  'id': id,
  'parcel_id': parcelId,
  'journey_id': journeyId,
  'deal_id': null,
  'sender_id': 99,
  'traveler_id': 42,
  'sender_name': senderName,
  'traveler_name': 'Amina Bouzid',
  'status': 'pending',
  'parcel': {
    'id': parcelId,
    'kind': 'delivery',
    'title': parcelTitle,
    'category': 'documents',
    'actual_weight_kg': 2,
    'origin': {
      'id': 1,
      'name': 'Paris',
      'display_label': 'Paris',
      'place_type': 'locality',
      'country_code': 'FR',
    },
    'destination': {
      'id': 2,
      'name': 'Algiers',
      'display_label': 'Algiers',
      'place_type': 'locality',
      'country_code': 'DZ',
    },
  },
  'latest_offer': {
    'id': offerId,
    'match': id,
    'status': 'pending',
    'awaiting_party': 'traveler',
    'awaiting_user_id': 42,
    'allowed_actions': const ['accept', 'decline'],
    'expires_at': _future(),
    'currency': 'EUR',
    'traveler_reward_minor': travelerTotalMinor,
    'traveler_total_minor': travelerTotalMinor,
    'sender_total_minor': travelerTotalMinor + 500,
    'sender_total_with_boost_minor': travelerTotalMinor + 500,
    'platform_fee_minor': 500,
    'boost_terms_status': 'provisional',
  },
  'created_at': '2026-12-17T08:00:00Z',
};

Map<String, dynamic> _declinedMatch(Map<String, dynamic> match) => {
  ...match,
  'latest_offer': {
    ...(match['latest_offer'] as Map<String, dynamic>),
    'status': 'declined',
    'awaiting_party': null,
    'awaiting_user_id': null,
    'allowed_actions': const <String>[],
    'responded_at': '2026-12-17T10:00:00Z',
  },
};

FakeBackend _tripBackend({
  required Map<String, dynamic> journey,
  List<Map<String, dynamic>> deals = const [],
  List<Map<String, dynamic>> history = const [],
  List<Map<String, dynamic>> matches = const [],
  List<Map<String, dynamic>> compatibles = const [],
}) {
  final id = journey['id'] as int;
  return discoveryBackend()
    ..on('GET', '/api/me', FakeResponse(200, {...meFixture(), 'id': 42}))
    ..on('GET', '/api/journeys/$id', FakeResponse(200, journey))
    ..on(
      'GET',
      '/api/journeys/$id/progress',
      FakeResponse(200, {
        'journey_id': id,
        'status': 'active',
        'legs': <Object>[],
      }),
    )
    ..on(
      'GET',
      '/api/journeys/$id/schedule-changes',
      const FakeResponse(200, {'results': <Object>[]}),
    )
    ..handle(
      'GET',
      '/api/deals',
      (r) => FakeResponse(200, r.query['scope'] == 'history' ? history : deals),
    )
    ..on('GET', '/api/matches', FakeResponse(200, matches))
    ..on(
      'GET',
      '/api/matches/compatible-requests',
      FakeResponse(200, {'count': compatibles.length, 'results': compatibles}),
    );
}

// Trip posting fixtures.

CanonicalPlace _city(int id, String name, String country) => CanonicalPlace(
  id: id,
  countryCode: country,
  type: CanonicalPlaceType.locality,
  name: name,
  displayLabel: name,
  parentName: '',
  parentAdminLevel: '',
  matchingLocalityId: id,
  matchingLocalityName: name,
);

CanonicalPlace _airport(
  int id,
  String name,
  String iata,
  CanonicalPlace city,
) => CanonicalPlace(
  id: id,
  countryCode: city.countryCode,
  type: CanonicalPlaceType.airport,
  name: name,
  displayLabel: '$name ($iata)',
  parentName: city.name,
  parentAdminLevel: '',
  iataCode: iata,
  matchingLocalityId: city.matchingLocalityId,
  matchingLocalityName: city.name,
);

JourneyRouteDraft _flightDraft() {
  final jijel = _city(1, 'Jijel', 'DZ');
  final algiers = _city(2, 'Algiers', 'DZ');
  final paris = _city(3, 'Paris', 'FR');
  final alg = _airport(11, 'Houari Boumediene', 'ALG', algiers);
  final cdg = _airport(12, 'Charles de Gaulle', 'CDG', paris);
  final draft = JourneyRouteDraft()
    ..setOrigin(jijel)
    ..setDestination(paris)
    ..insertStopAfter(0, algiers);
  draft
    ..setStopAirport(1, alg)
    ..setStopAirport(2, cdg)
    ..setSegmentMode(1, LegMode.flight);
  final start = DateTime(2027, 3, 1, 8);
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, start.add(Duration(hours: 5 * i)));
    draft.setSegmentArrival(i, start.add(Duration(hours: 5 * i + 2)));
  }
  draft.segments[1].flightNumber.text = 'AH1006';
  draft.sharedCapacity.text = '10.00';
  return draft;
}

Map<String, dynamic> _journeyLegJson({
  required int id,
  required int position,
  required String mode,
  required Map<String, dynamic> from,
  required Map<String, dynamic> to,
  required String depart,
  required String arrive,
  bool proofRequired = false,
  String proofState = 'not_required',
  String flightNumber = '',
}) => {
  'id': id,
  'position': position,
  'mode': mode,
  'origin_place': from,
  'destination_place': to,
  'depart_at': depart,
  'arrive_at': arrive,
  'capacity_kg': '10.00',
  'flight_number': flightNumber,
  'has_approved_proof': proofRequired && proofState == 'approved',
  'proof_required': proofRequired,
  'proof_state': proofState,
  'distance_meters': 300000,
  'proofs': <Object>[],
};

Map<String, dynamic> _journeyJson({
  String status = 'draft',
  String proofState = 'missing',
}) {
  final jijel = _place(1, 'Jijel', 'DZ');
  final algiers = _place(2, 'Algiers', 'DZ');
  final paris = _place(3, 'Paris', 'FR');
  final alg = {
    'id': 11,
    'name': 'Houari Boumediene',
    'display_label': 'Houari Boumediene (ALG)',
    'place_type': 'airport',
    'iata_code': 'ALG',
    'country_code': 'DZ',
    'parent_name': 'Algiers',
    'matching_locality_id': 2,
    'matching_locality_name': 'Algiers',
  };
  final cdg = {
    'id': 12,
    'name': 'Charles de Gaulle',
    'display_label': 'Charles de Gaulle (CDG)',
    'place_type': 'airport',
    'iata_code': 'CDG',
    'country_code': 'FR',
    'parent_name': 'Paris',
    'matching_locality_id': 3,
    'matching_locality_name': 'Paris',
  };
  return {
    'id': 7,
    'traveler_id': 42,
    'traveler_name': 'Amina Bouzid',
    'status': status,
    'notes': '',
    'editable': status == 'draft',
    'published_at': status == 'active' ? '2026-12-01T08:00:00Z' : null,
    'start_place': jijel,
    'destination_place': paris,
    'start_location': null,
    'destination_location': null,
    'legs': [
      _journeyLegJson(
        id: 101,
        position: 0,
        mode: 'DRIVE',
        from: jijel,
        to: algiers,
        depart: '2027-03-01T08:00:00Z',
        arrive: '2027-03-01T10:00:00Z',
      ),
      _journeyLegJson(
        id: 102,
        position: 1,
        mode: 'FLIGHT',
        from: alg,
        to: cdg,
        depart: '2027-03-01T13:00:00Z',
        arrive: '2027-03-01T15:00:00Z',
        proofRequired: true,
        proofState: proofState,
        flightNumber: 'AH1006',
      ),
    ],
  };
}

FakeBackend _requestBackend({
  required Map<String, dynamic> request,
  required List<Map<String, dynamic>> matches,
  String pricingStatus = 'open',
  bool canPay = false,
}) => discoveryBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/parcels/${request['id']}', FakeResponse(200, request))
  ..on(
    'GET',
    '/api/parcels/${request['id']}/pricing',
    FakeResponse(200, _requestPricing(status: pricingStatus, canPay: canPay)),
  )
  ..on('GET', '/api/matches', FakeResponse(200, matches));

/// A host whose one button opens a trip's dashboard, so "Back to my trip"
/// pops to the real dashboard below the handover screen.
class _StartTrip extends StatelessWidget {
  const _StartTrip(this.journeyId);

  final int journeyId;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => context.openJourney(journeyId),
        child: const Text('start-trip'),
      ),
    ),
  );
}

Future<void> _pumpTripRoutes(
  WidgetTester tester,
  Widget host,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _phone,
}) async {
  final container = discoveryContainer(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    host,
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      GoRoute(
        path: '/journeys/:id',
        name: Routes.journeyDetail,
        builder: (_, state) => JourneyDetailScreen(
          journeyId: int.parse(state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/deals/:id/pickup',
        name: Routes.dealPickup,
        builder: (_, state) =>
            PickupScreen(dealId: int.parse(state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/deals/:id/delivery',
        name: Routes.dealDelivery,
        builder: (_, state) =>
            DeliveryScreen(dealId: int.parse(state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/deals/:id',
        name: Routes.deal,
        builder: (_, state) =>
            DealScreen(dealId: int.parse(state.pathParameters['id']!)),
      ),
    ],
  );
  await tester.pumpAndSettle();
}

Future<void> _openTrip(WidgetTester tester) async {
  await tester.tap(find.text('start-trip'));
  await tester.pumpAndSettle();
  expect(find.byType(JourneyDetailScreen), findsOneWidget);
}

Map<String, dynamic> _disputeJson(int id, {required int dealId}) => {
  'id': id,
  'public_reference': id == 9 ? 'DS-108' : 'DS-109',
  'deal_id': dealId,
  'tracking_number': 'WSL-7K3M9QXD',
  'deal_status': 'picked_up',
  'status': 'open',
  'category': 'damaged',
  'reason_text': 'The box arrived crushed.',
  'opened_by_id': 42,
  'opened_by_role': 'sender',
  'opened_at': '2026-12-17T10:00:00Z',
  'protection_ends_at': '2026-12-19T10:00:00Z',
  'payout_frozen': true,
  'payout_already_settled': false,
  'evidence': <Object>[],
  'events': [
    {
      'id': 1,
      'kind': 'opened',
      'payload': <String, dynamic>{},
      'created_at': '2026-12-17T10:00:00Z',
    },
  ],
};

Map<String, dynamic> _disputeSummary(int id) => {
  'id': id,
  'public_reference': id == 9 ? 'DS-108' : 'DS-109',
  'status': 'open',
  'category': 'damaged',
  'is_active': true,
  'opened_at': '2026-12-17T10:00:00Z',
  'opened_by_role': 'sender',
};

FakeBackend _disputedBackend() {
  final winterRow = _deal(
    id: 7,
    status: 'picked_up',
    senderId: 42,
    travelerId: 99,
    counterpartyName: 'Karim',
    title: 'Winter clothes',
    pickupConfirmedAt: '2026-12-17T09:00:00Z',
    openIssue: true,
  );
  final documentsRow = _deal(
    id: 8,
    status: 'picked_up',
    senderId: 98,
    travelerId: 42,
    counterpartyName: 'Sarah',
    title: 'Documents',
    category: 'documents',
    journeyId: 501,
    pickupConfirmedAt: '2026-12-17T09:00:00Z',
    openIssue: true,
  );
  final backend =
      _appBackend(deals: [winterRow, documentsRow], journeys: [_journey()])
        ..on('GET', '/api/journeys/501', FakeResponse(200, _journey()))
        ..on(
          'GET',
          '/api/journeys/501/progress',
          const FakeResponse(200, {
            'journey_id': 501,
            'status': 'active',
            'legs': <Object>[],
          }),
        )
        ..on(
          'GET',
          '/api/journeys/501/schedule-changes',
          const FakeResponse(200, {'results': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          const FakeResponse(200, {'count': 0, 'results': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _dealDetail(
              id: 7,
              status: 'picked_up',
              senderId: 42,
              travelerId: 99,
              counterpartyName: 'Karim',
              title: 'Winter clothes',
              pickupConfirmedAt: '2026-12-17T09:00:00Z',
              openIssue: true,
              dispute: _disputeSummary(9),
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/8',
          FakeResponse(
            200,
            _dealDetail(
              id: 8,
              status: 'picked_up',
              senderId: 98,
              travelerId: 42,
              counterpartyName: 'Sarah',
              title: 'Documents',
              category: 'documents',
              journeyId: 501,
              pickupConfirmedAt: '2026-12-17T09:00:00Z',
              openIssue: true,
              dispute: _disputeSummary(10),
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/7/problems',
          FakeResponse(
            200,
            _problems(
              role: 'sender',
              results: [
                _problem(
                  18,
                  'parcel_damaged',
                  note: 'The box arrived crushed.',
                ),
              ],
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/8/problems',
          FakeResponse(
            200,
            _problems(
              role: 'traveler',
              results: [
                _problem(
                  19,
                  'parcel_damaged',
                  role: 'traveler',
                  note: 'The box arrived crushed.',
                ),
              ],
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/7/schedule-change',
          const FakeResponse(200, {
            'deal_id': 7,
            'tracking_number': null,
            'change': null,
          }),
        )
        ..on(
          'GET',
          '/api/deals/8/schedule-change',
          const FakeResponse(200, {
            'deal_id': 8,
            'tracking_number': null,
            'change': null,
          }),
        )
        ..on(
          'GET',
          '/api/disputes/9',
          FakeResponse(200, _disputeJson(9, dealId: 7)),
        )
        ..on(
          'GET',
          '/api/disputes/10',
          FakeResponse(200, _disputeJson(10, dealId: 8)),
        );
  return backend;
}

Future<void> _runDisputeScenario(
  WidgetTester tester, {
  required Locale locale,
  required DeviceProfile device,
}) async {
  final l = lookupL(locale);
  final backend = _disputedBackend();
  await _bootApp(tester, backend, locale: locale, device: device);

  expect(find.byType(HomeScreen), findsOneWidget);
  expect(
    Directionality.of(tester.element(find.byType(HomeScreen))),
    locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
  );
  expect(find.text('Winter clothes'), findsOneWidget);
  expect(find.text('Documents'), findsOneWidget);
  expect(find.text(l.homeNeedsAttention), findsOneWidget);
  expect(find.text(l.situationProblemReported), findsNWidgets(2));
  expect(
    find.widgetWithText(AppButton, l.nextActionViewIssue),
    findsNWidgets(2),
  );
  final bar = find.byType(AppNavigationBar);
  expect(find.descendant(of: bar, matching: find.text('1')), findsNWidgets(2));

  // One card holds both; the first row is the parcel sent.
  expect(
    tester.getTopLeft(find.text('Winter clothes')).dy,
    lessThan(tester.getTopLeft(find.text('Documents')).dy),
  );
  final winterIssue = find
      .widgetWithText(AppButton, l.nextActionViewIssue)
      .first;
  await _reveal(tester, winterIssue, delta: 150);
  await tester.tap(winterIssue);
  await _settle(tester, 20);
  expect(find.byType(DealScreen), findsOneWidget);
  expect(find.text(l.situationProblemReported), findsOneWidget);
  final dealIssue = find.widgetWithText(AppButton, l.nextActionViewIssue);
  await _reveal(tester, dealIssue, delta: 120);
  expect(dealIssue, findsOneWidget);
  await tester.tap(dealIssue);
  await _settle(tester, 20);
  expect(find.byType(DisputeDetailScreen), findsOneWidget);
  await _reveal(tester, find.text('DS-108'));
  expect(find.text(l.disputeCaseReference), findsOneWidget);
  expect(find.text('DS-108'), findsOneWidget);
  expect(find.text(l.disputeWhatHappensNext), findsOneWidget);
  expect(find.text(l.disputeNextOpen), findsOneWidget);
  expect(tester.takeException(), isNull);

  await tester.binding.handlePopRoute();
  await _settle(tester, 15);
  await tester.binding.handlePopRoute();
  await _settle(tester, 15);
  expect(find.byType(HomeScreen), findsOneWidget);

  await _openTab(tester, l.navParcels);
  expect(find.byType(MyParcelsScreen), findsOneWidget);
  await _reveal(tester, find.text('Winter clothes'));
  expect(find.text('Winter clothes'), findsOneWidget);
  expect(find.text(l.situationProblemReported), findsOneWidget);
  expect(find.widgetWithText(AppButton, l.nextActionViewIssue), findsOneWidget);
  expect(find.text('Documents'), findsNothing);

  await _openTab(tester, l.navTrips);
  expect(find.byType(MyTripsScreen), findsOneWidget);
  await _reveal(tester, find.text(l.tripCardBooked(1)));
  expect(find.text(l.tripCardBooked(1)), findsOneWidget);
  await tester.tap(find.widgetWithText(AppButton, l.tripManageAction).first);
  await _settle(tester, 20);
  expect(find.byType(JourneyDetailScreen), findsOneWidget);
  await _reveal(tester, find.text(l.tripGroupHeader(l.tripGroupIssues, 1)));
  expect(find.text(l.tripGroupHeader(l.tripGroupIssues, 1)), findsOneWidget);
  await _reveal(tester, find.text('Documents'));
  expect(find.text('Documents'), findsOneWidget);
  expect(find.text(l.situationProblemReported), findsOneWidget);
  expect(find.widgetWithText(AppButton, l.nextActionViewIssue), findsOneWidget);
  expect(tester.takeException(), isNull);
  await _shutdownApp(tester);
}

// ---------------------------------------------------------------------------
// Shared pieces the scenarios show on more than one screen
// ---------------------------------------------------------------------------

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  group('scenario 1: first-time guest opens the app', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final l = lookupL(locale);
      final device = language == 'ar' ? _rtlPhone : _phone;

      testWidgets('Home shows send, travel and How it works in $language', (
        tester,
      ) async {
        final backend = _appBackend();
        backend.session = coreFor(backend, signedIn: false);
        await _bootApp(tester, backend, locale: locale, device: device);

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text(l.homeCreateRequest), findsOneWidget);
        expect(find.text(l.homeTravelAction), findsOneWidget);
        expect(find.text(l.guestHowItWorks), findsOneWidget);
        expect(
          Directionality.of(tester.element(find.byType(HomeScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(l.guestHowItWorks));
        await _settle(tester, 15);
        expect(find.byType(BenefitsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _shutdownApp(tester);
      });
    }
  });

  group('scenario 2: sender posts a parcel and pays', () {
    testWidgets(
      'lands on the published screen and My parcels shows it looking for a '
      'traveler',
      (tester) async {
        final l = lookupL(_en);
        _stubBrowser(tester);
        var paid = false;
        final backend = _appBackend();
        backend
          ..handle(
            'GET',
            '/api/parcels',
            (_) => FakeResponse(200, [
              _requestJson(status: paid ? 'open' : 'awaiting_deposit'),
            ]),
          )
          ..handle(
            'GET',
            '/api/parcels/42',
            (_) => FakeResponse(
              200,
              _requestJson(status: paid ? 'open' : 'awaiting_deposit'),
            ),
          )
          ..on(
            'GET',
            '/api/parcels/42/pricing',
            FakeResponse(200, _requestPricing()),
          )
          ..handle(
            'GET',
            '/api/parcels/42/posting-deposit',
            (_) => FakeResponse(200, {
              'request_status': paid ? 'open' : 'awaiting_deposit',
              'order': _postingOrder(paid: paid),
              'price': _priceJson(),
            }),
          )
          ..handle(
            'GET',
            '/api/payments/orders/posting-ref',
            (_) => FakeResponse(200, _postingOrder(paid: paid)),
          )
          ..handle('POST', '/api/payments/orders/posting-ref/checkout', (_) {
            paid = true;
            return FakeResponse(
              201,
              _attempt(
                'checkout_pending',
                checkoutUrl: 'https://checkout.stripe.test/pay',
              ),
            );
          });
        await _bootApp(tester, backend);

        expect(find.text(l.homeNeedsAttention), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.situationPaymentNeeded), findsOneWidget);
        await tester.tap(find.widgetWithText(AppButton, l.homePayToPublish));
        await _settle(tester, 15);
        expect(find.byType(PostingPaymentScreen), findsOneWidget);
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.perspectiveSending), findsOneWidget);

        final payButton = find.widgetWithText(
          AppButton,
          l.paymentPayWith(_eur(3750, _en), l.paymentProviderStripe),
        );
        await _reveal(tester, payButton, delta: 150);
        await tester.tap(payButton);
        await _pumpUntil(tester, find.text(l.publishedTitle));

        expect(find.text(l.publishedTitle), findsOneWidget);
        expect(find.text(l.publishedBody), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.requestFindTravelers),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(AppButton, l.publishedViewParcelAction),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        final viewParcel = find.widgetWithText(
          AppButton,
          l.publishedViewParcelAction,
        );
        await _reveal(tester, viewParcel, delta: 150);
        await tester.tap(viewParcel);
        await _settle(tester, 20);
        expect(find.byType(RequestDetailScreen), findsOneWidget);
        expect(find.text(l.requestOpenTitle), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester, 10);
        await tester.binding.handlePopRoute();
        await _settle(tester, 10);
        await _openTab(tester, l.navParcels);
        expect(find.byType(MyParcelsScreen), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.parcelStatusLookingForTraveler), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.requestFindTravelers),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _shutdownApp(tester);
      },
    );
  });

  group('scenario 4: a member sends and carries at once', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final l = lookupL(locale);
      final device = language == 'ar' ? _rtlPhone : _phone;

      testWidgets(
        'Home shows both cards, My parcels and My trips each show their side, '
        'no mode switch in $language',
        (tester) async {
          final backend =
              _appBackend(
                  deals: [
                    _deal(
                      id: 7,
                      status: 'funded',
                      senderId: 42,
                      travelerId: 99,
                      counterpartyName: 'Karim',
                      title: 'Winter clothes',
                    ),
                    _deal(
                      id: 8,
                      status: 'pickup_ready',
                      senderId: 99,
                      travelerId: 42,
                      counterpartyName: 'Sarah',
                      title: 'Documents',
                      category: 'documents',
                      journeyId: 501,
                      attention: const {'can_submit_pickup_code': true},
                    ),
                  ],
                  journeys: [_journey()],
                )
                ..on('GET', '/api/journeys/501', FakeResponse(200, _journey()))
                ..on(
                  'GET',
                  '/api/journeys/501/progress',
                  const FakeResponse(200, {
                    'journey_id': 501,
                    'status': 'active',
                    'legs': <Object>[],
                  }),
                )
                ..on(
                  'GET',
                  '/api/journeys/501/schedule-changes',
                  const FakeResponse(200, {'results': <Object>[]}),
                )
                ..on(
                  'GET',
                  '/api/matches/compatible-requests',
                  const FakeResponse(200, {'count': 0, 'results': <Object>[]}),
                );
          await _bootApp(tester, backend, locale: locale, device: device);

          expect(
            Directionality.of(tester.element(find.byType(HomeScreen))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.text(l.situationRecipientNeeded), findsOneWidget);
          expect(find.text(l.situationCollectFrom('Sarah')), findsOneWidget);
          expect(find.text('Winter clothes'), findsOneWidget);
          expect(find.text('Documents'), findsOneWidget);
          expect(find.text(l.nextActionAddRecipient), findsOneWidget);
          expect(find.text(l.nextActionConfirmCollection), findsOneWidget);
          expect(find.byType(Switch), findsNothing);
          expect(find.byType(SwitchListTile), findsNothing);
          expect(tester.takeException(), isNull);

          await _openTab(tester, l.navParcels);
          expect(find.byType(MyParcelsScreen), findsOneWidget);
          expect(find.text('Winter clothes'), findsOneWidget);
          expect(find.text('Documents'), findsNothing);
          expect(find.text(l.nextActionAddRecipient), findsOneWidget);
          expect(find.byType(Switch), findsNothing);
          expect(tester.takeException(), isNull);

          await _openTab(tester, l.navTrips);
          expect(find.byType(MyTripsScreen), findsOneWidget);
          expect(find.text(l.tripCardBooked(1)), findsOneWidget);
          expect(find.text(l.tripCardToCollect(1)), findsOneWidget);
          expect(find.text('Winter clothes'), findsNothing);
          expect(find.text('Documents'), findsNothing);
          expect(find.byType(Switch), findsNothing);
          expect(tester.takeException(), isNull);

          await tester.tap(
            find.widgetWithText(AppButton, l.tripManageAction).first,
          );
          await _settle(tester, 20);
          expect(find.byType(JourneyDetailScreen), findsOneWidget);
          await _reveal(tester, find.text('Documents'));
          expect(find.text('Documents'), findsOneWidget);
          expect(find.text(l.nextActionConfirmCollection), findsOneWidget);
          expect(find.text('Winter clothes'), findsNothing);
          expect(tester.takeException(), isNull);

          await _shutdownApp(tester);
        },
      );
    }
  });

  group('scenario 3: traveler saves a trip', () {
    testWidgets(
      'sees the publication checklist, then the published trip with Find '
      'parcels to carry',
      (tester) async {
        final l = lookupL(_en);
        var approved = false;
        var published = false;
        final backend = FakeBackend()
          ..on(
            'GET',
            '/api/me',
            FakeResponse(200, {
              ...meFixture(),
              'is_kyc_verified': true,
              'kyc_status': 'verified',
            }),
          )
          ..on(
            'GET',
            '/api/geography/sea-crossings',
            const FakeResponse(200, {
              'enabled': false,
              'crossings': <Object>[],
            }),
          )
          ..on('POST', '/api/journeys', FakeResponse(201, _journeyJson()))
          ..handle(
            'GET',
            '/api/journeys/7',
            (_) => FakeResponse(
              200,
              published
                  ? _journeyJson(status: 'active', proofState: 'approved')
                  : _journeyJson(proofState: approved ? 'approved' : 'missing'),
            ),
          )
          ..handle('POST', '/api/journeys/7/publish', (_) {
            published = true;
            return FakeResponse(
              200,
              _journeyJson(status: 'active', proofState: 'approved'),
            );
          })
          ..on('GET', '/api/parcels', const FakeResponse(200, <Object>[]));
        await pumpDiscovery(
          tester,
          JourneyCreateScreen(
            debugDraft: _flightDraft(),
            debugNow: () => DateTime(2026, 9, 1),
          ),
          backend,
          device: _phone,
          extraRoutes: [
            marker(Routes.kyc, '/kyc'),
            marker(Routes.legProof, '/journeys/:id/legs/:legId/proof'),
          ],
        );
        final pageL = L.of(tester.element(find.byType(JourneyCreateScreen)));
        await journeyWalkTo(tester, pageL, 4);
        await tester.tap(find.text(pageL.routeCapacityMore));
        await tester.pumpAndSettle();
        expect(find.text(pageL.routeParcelsLabel), findsOneWidget);
        await journeyNext(tester, pageL);
        expect(find.text(pageL.routeHandoverNoteLabel), findsWidgets);
        await journeyNext(tester, pageL);
        expect(find.text(pageL.journeyNotesLabel), findsOneWidget);
        await journeySubmit(tester, pageL.journeySaveDraft);

        expect(find.text(l.tripPublishChecklistTitle), findsOneWidget);
        expect(find.text(l.tripPublishIdentityCheck), findsOneWidget);
        expect(find.text(l.tripPublishDone), findsWidgets);
        expect(find.text(l.tripPublishTicketAction), findsOneWidget);
        expect(find.text(l.proofStatusMissing), findsOneWidget);
        final publishButton = find.widgetWithText(AppButton, l.journeyPublish);
        expect(tester.widget<AppButton>(publishButton).onPressed, isNull);
        expect(tester.takeException(), isNull);

        final ticket = find.widgetWithText(
          AppButton,
          l.tripPublishTicketAction,
        );
        await _reveal(tester, ticket, delta: 150);
        await tester.tap(ticket);
        await tester.pumpAndSettle();
        expect(find.textContaining('at leg-proof'), findsOneWidget);
        expect(find.textContaining('102'), findsOneWidget);

        approved = true;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(l.proofStatusApproved), findsOneWidget);
        expect(tester.widget<AppButton>(publishButton).onPressed, isNotNull);

        await tester.tap(publishButton);
        await tester.pumpAndSettle();
        expect(find.text(l.tripPublishedTitle), findsWidgets);
        expect(find.text(l.tripPublishedBody), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.homeFindParcels),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 5: traveler receives two requests', () {
    testWidgets(
      'each offer names its parcel, sender and earnings; Accept and Decline '
      'work on the right one',
      (tester) async {
        final l = lookupL(_en);
        final matchA = _askMatch(
          id: 801,
          offerId: 8010,
          parcelId: 901,
          senderName: 'Samir',
          parcelTitle: 'Passport photos',
          travelerTotalMinor: 3000,
        );
        final matchB = _askMatch(
          id: 802,
          offerId: 8020,
          parcelId: 902,
          senderName: 'Leila',
          parcelTitle: 'Birthday gift',
          travelerTotalMinor: 4500,
        );
        var declinedB = false;
        final backend =
            _tripBackend(journey: _journey(), matches: [matchA, matchB])
              ..handle(
                'GET',
                '/api/matches/801',
                (_) => FakeResponse(200, matchA),
              )
              ..handle(
                'GET',
                '/api/matches/802',
                (_) => FakeResponse(
                  200,
                  declinedB ? _declinedMatch(matchB) : matchB,
                ),
              )
              ..on(
                'POST',
                '/api/offers/8010/accept',
                FakeResponse(
                  200,
                  _deal(
                    id: 7,
                    status: 'funded',
                    senderId: 99,
                    travelerId: 42,
                    counterpartyName: 'Samir',
                  ),
                ),
              )
              ..handle('POST', '/api/offers/8020/decline', (_) {
                declinedB = true;
                return FakeResponse(
                  200,
                  _declinedMatch(matchB)['latest_offer']!,
                );
              });
        await pumpDiscovery(
          tester,
          const JourneyDetailScreen(journeyId: 501),
          backend,
          device: _tall,
          extraRoutes: [
            GoRoute(
              path: '/matches/:id',
              name: Routes.negotiation,
              builder: (_, state) => NegotiationScreen(
                matchId: int.parse(state.pathParameters['id']!),
              ),
            ),
            marker(Routes.deal, '/deals/:id'),
          ],
        );

        await tester.tap(find.text(l.tripTabOffers));
        await tester.pumpAndSettle();

        final cardA = find.byKey(const ValueKey('trip-ask-801'));
        final cardB = find.byKey(const ValueKey('trip-ask-802'));
        expect(find.text(l.offerTravelerHeading('Samir')), findsOneWidget);
        expect(find.text(l.offerTravelerHeading('Leila')), findsOneWidget);
        expect(
          find.descendant(of: cardA, matching: find.text('Passport photos')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: cardB, matching: find.text('Birthday gift')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: cardA, matching: find.text(l.moneyYouReceive)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: cardA, matching: find.text(_eur(3000, _en))),
          findsOneWidget,
        );
        expect(
          find.descendant(of: cardB, matching: find.text(l.moneyYouReceive)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: cardB, matching: find.text(_eur(4500, _en))),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: cardA,
            matching: find.text(l.offerTravelerHeading('Samir')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NegotiationScreen), findsOneWidget);
        expect(find.text(l.offerTravelerHeading('Samir')), findsOneWidget);
        expect(find.text('Passport photos'), findsOneWidget);
        expect(find.text(l.offerYouEarn), findsOneWidget);
        expect(find.text(_eur(3000, _en)), findsOneWidget);
        final acceptA = find.widgetWithText(
          AppButton,
          l.offerAcceptEarn(_eur(3000, _en)),
        );
        expect(acceptA, findsOneWidget);
        await tester.tap(acceptA);
        await tester.pumpAndSettle();
        expect(
          find.text(l.offerAcceptTravelerConfirmTitle(_eur(3000, _en))),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(l.offerAccept),
          ),
        );
        await tester.pumpAndSettle();

        final accepted = backend.to('POST', '/api/offers/8010/accept');
        expect(accepted, hasLength(1));
        expect(accepted.single.body['traveler_total_minor'], 3000);
        expect(accepted.single.body['sender_total_with_boost_minor'], 3500);
        expect(find.textContaining('at deal {id: 7}'), findsOneWidget);
        expect(backend.to('POST', '/api/offers/8020/accept'), isEmpty);
        expect(backend.to('POST', '/api/offers/8010/decline'), isEmpty);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(JourneyDetailScreen), findsOneWidget);
        if (find.text(l.offerTravelerHeading('Leila')).evaluate().isEmpty) {
          await tester.tap(find.text(l.tripTabOffers));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(l.offerTravelerHeading('Leila')));
        await tester.pumpAndSettle();
        expect(find.byType(NegotiationScreen), findsOneWidget);
        expect(find.text(l.offerTravelerHeading('Leila')), findsOneWidget);
        expect(find.text('Birthday gift'), findsOneWidget);
        expect(find.text(_eur(4500, _en)), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.offerAcceptEarn(_eur(4500, _en))),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(AppButton, l.offerDecline));
        await tester.pumpAndSettle();
        expect(find.text(l.offerDeclineConfirmTitle), findsOneWidget);
        expect(l.offerDeclineConfirmBody, contains('closes for this trip'));
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(l.offerDecline),
          ),
        );
        await tester.pumpAndSettle();

        final declined = backend.to('POST', '/api/offers/8020/decline');
        expect(declined, hasLength(1));
        expect(declined.single.body, isEmpty);
        expect(find.text(l.offerStatusDeclined), findsWidgets);
        expect(
          find.widgetWithText(AppButton, l.offerAcceptEarn(_eur(4500, _en))),
          findsNothing,
        );
        expect(find.widgetWithText(AppButton, l.offerDecline), findsNothing);
        expect(backend.to('POST', '/api/offers/8020/accept'), isEmpty);
        expect(backend.to('POST', '/api/offers/8010/decline'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 6: sender sees the answer to their request', () {
    testWidgets(
      'accepted shows Booked with the traveler; declined shows Declined with '
      'Find travelers and no counter-offer',
      (tester) async {
        final l = lookupL(_en);
        final booked = _requestBackend(
          request: _requestJson(status: 'matched'),
          matches: [
            _matchForRequest(
              status: 'accepted',
              dealId: 7,
              offerStatus: 'accepted',
            ),
          ],
          pricingStatus: 'matched',
        );
        await pumpDiscovery(
          tester,
          const RequestDetailScreen(requestId: 42),
          booked,
          device: _phone,
          extraRoutes: [marker(Routes.deal, '/deals/:id')],
        );
        expect(find.text(l.requestBookedWith('Karim')), findsOneWidget);
        expect(find.text(l.requestFindTravelers), findsNothing);
        expect(
          find.widgetWithText(AppButton, l.paymentSuccessViewDeliveryAction),
          findsOneWidget,
        );
        await tester.tap(
          find.widgetWithText(AppButton, l.paymentSuccessViewDeliveryAction),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('at deal {id: 7}'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        final declined = _requestBackend(
          request: _requestJson(status: 'open'),
          matches: [
            _matchForRequest(status: 'pending', offerStatus: 'declined'),
          ],
        );
        await pumpDiscovery(
          tester,
          const RequestDetailScreen(requestId: 42),
          declined,
          device: _tall,
        );
        await _reveal(tester, find.text(l.offerStatusDeclined));
        expect(find.text(l.offerStatusDeclined), findsOneWidget);
        expect(find.text(l.requestBookedWith('Karim')), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data ?? '').toLowerCase().contains('counter-offer'),
          ),
          findsNothing,
        );
        await _scrollToTop(tester);
        final findTravelers = find.widgetWithText(
          AppButton,
          l.requestFindTravelers,
        );
        await _reveal(tester, findTravelers, delta: 150);
        expect(findTravelers, findsOneWidget);
        await tester.tap(findTravelers);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('at request-discovery {id: 42}'),
          findsOneWidget,
        );
      },
    );
  });

  group('scenario 7: five parcels on one trip', () {
    testWidgets('the Deliveries tab lists all five, grouped by stage', (
      tester,
    ) async {
      final l = lookupL(_en);
      final deals = [
        _deal(
          id: 301,
          status: 'picked_up',
          senderId: 7,
          travelerId: 42,
          counterpartyName: 'Yacine',
          title: 'Camera lens',
          category: 'electronics',
          pickup: 'Lyon',
          journeyId: 501,
          matchId: 701,
          openIssue: true,
          pickupConfirmedAt: '2026-12-22T09:00:00Z',
        ),
        _deal(
          id: 302,
          status: 'pickup_ready',
          senderId: 8,
          travelerId: 42,
          counterpartyName: 'Samir',
          title: 'Winter clothes',
          journeyId: 501,
          matchId: 702,
          attention: const {'can_submit_pickup_code': true},
        ),
        _deal(
          id: 303,
          status: 'picked_up',
          senderId: 9,
          travelerId: 42,
          counterpartyName: 'Nadia',
          title: 'Passport papers',
          category: 'documents',
          pickupConfirmedAt: '2026-12-22T09:30:00Z',
          journeyId: 501,
          matchId: 703,
          attention: const {'can_submit_delivery_code': true},
        ),
        _deal(
          id: 304,
          status: 'funded',
          senderId: 10,
          travelerId: 42,
          counterpartyName: 'Leila',
          title: 'Books',
          category: 'other',
          journeyId: 501,
        ),
        _deal(
          id: 305,
          status: 'protection_window',
          senderId: 11,
          travelerId: 42,
          counterpartyName: 'Amina',
          title: 'Gift box',
          category: 'small_box',
          pickupConfirmedAt: '2026-12-20T09:00:00Z',
          deliveryConfirmedAt: '2026-12-21T10:00:00Z',
          journeyId: 501,
          matchId: 705,
        ),
      ];
      final backend = _tripBackend(
        journey: _journey(),
        deals: deals,
        history: [deals.last],
      );
      await pumpDiscovery(
        tester,
        const JourneyDetailScreen(journeyId: 501),
        backend,
        device: _tall,
      );

      final groups = [
        (l.tripGroupIssues, 'Camera lens'),
        (l.tripGroupToCollect, 'Winter clothes'),
        (l.tripGroupInCare, 'Passport papers'),
        (l.tripGroupAwaitingConfirmation, 'Books'),
        (l.tripGroupDelivered, 'Gift box'),
      ];
      var previousY = -1.0;
      for (final (label, title) in groups) {
        final header = find.text(l.tripGroupHeader(label, 1));
        final parcel = find.text(title);
        expect(header, findsOneWidget, reason: label);
        expect(parcel, findsOneWidget, reason: title);
        final headerY = tester.getTopLeft(header).dy;
        final parcelY = tester.getTopLeft(parcel).dy;
        expect(headerY, greaterThan(previousY), reason: label);
        expect(parcelY, greaterThan(headerY), reason: '$title under $label');
        previousY = parcelY;
      }
      expect(find.text('Cancelled parcel'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('scenario 8: traveler collects two parcels one after the other', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final l = lookupL(locale);
      final device = language == 'ar' ? _rtlPhone : _phone;

      testWidgets(
        'Back to my trip returns to the dashboard and moves each parcel to '
        'the collected group in $language',
        (tester) async {
          const codes = {11: 'ABCD1234', 12: 'EFGH5678'};
          final picked = <int>{};
          Map<String, dynamic> row(int id, String title, String sender) =>
              _deal(
                id: id,
                status: picked.contains(id) ? 'picked_up' : 'pickup_ready',
                senderId: 90 + id,
                travelerId: 42,
                counterpartyName: sender,
                title: title,
                category: id == 11 ? 'clothing' : 'documents',
                journeyId: 501,
                matchId: 700 + id,
                pickupConfirmedAt: picked.contains(id)
                    ? '2026-12-17T10:00:00Z'
                    : null,
                attention: picked.contains(id)
                    ? const {}
                    : const {'can_submit_pickup_code': true},
              );
          Map<String, dynamic> detail(int id, String title, String sender) =>
              _dealDetail(
                id: id,
                status: picked.contains(id) ? 'picked_up' : 'pickup_ready',
                senderId: 90 + id,
                travelerId: 42,
                counterpartyName: sender,
                title: title,
                category: id == 11 ? 'clothing' : 'documents',
                journeyId: 501,
                matchId: 700 + id,
                canSubmitPickup: !picked.contains(id),
                pickupConfirmedAt: picked.contains(id)
                    ? '2026-12-17T10:00:00Z'
                    : null,
                deliveryCodeAvailableAt: picked.contains(id)
                    ? _minutesFromNow(30)
                    : null,
              );
          final backend = _tripBackend(journey: _journey())
            ..handle(
              'GET',
              '/api/deals',
              (request) => FakeResponse(
                200,
                request.query['scope'] == 'history'
                    ? const <Object>[]
                    : [
                        row(11, 'Winter clothes', 'Samir'),
                        row(12, 'Passport papers', 'Nadia'),
                      ],
              ),
            );
          for (final id in [11, 12]) {
            final title = id == 11 ? 'Winter clothes' : 'Passport papers';
            final sender = id == 11 ? 'Samir' : 'Nadia';
            backend
              ..handle(
                'GET',
                '/api/deals/$id',
                (_) => FakeResponse(200, detail(id, title, sender)),
              )
              ..on(
                'GET',
                '/api/deals/$id/problems',
                FakeResponse(200, _problems(role: 'traveler')),
              )
              ..on(
                'GET',
                '/api/deals/$id/schedule-change',
                FakeResponse(200, {
                  'deal_id': id,
                  'tracking_number': null,
                  'change': null,
                }),
              )
              ..handle('POST', '/api/deals/$id/handover/pickup', (request) {
                expect(request.body, {'code': codes[id]});
                picked.add(id);
                return FakeResponse(200, {
                  'deal_id': id,
                  'kind': 'pickup',
                  'status': 'picked_up',
                  'changed': true,
                });
              });
          }
          await _pumpTripRoutes(
            tester,
            const _StartTrip(501),
            backend,
            locale: locale,
            device: device,
          );
          await _openTrip(tester);
          expect(
            Directionality.of(tester.element(find.byType(JourneyDetailScreen))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );

          await _reveal(
            tester,
            find.text(l.tripGroupHeader(l.tripGroupToCollect, 2)),
          );
          expect(
            find.text(l.tripGroupHeader(l.tripGroupToCollect, 2)),
            findsOneWidget,
          );

          Future<void> collect(String title, String code) async {
            await _scrollToTop(tester);
            final titleFinder = find.text(title);
            await _reveal(tester, titleFinder);
            final card = find.ancestor(
              of: titleFinder,
              matching: find.byType(ParcelCard),
            );
            final action = find.descendant(
              of: card,
              matching: find.widgetWithText(
                AppButton,
                l.nextActionConfirmCollection,
              ),
            );
            await _reveal(tester, action, delta: 120);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.byType(PickupScreen), findsOneWidget);
            expect(find.text(title), findsWidgets);
            await tester.enterText(find.byType(TextField), code);
            await tester.tap(
              find.widgetWithText(AppButton, l.pickupConfirmAction),
            );
            await tester.pumpAndSettle();
            expect(find.text(l.pickupCollectedTitle), findsWidgets);
            await tester.tap(
              find.widgetWithText(AppButton, l.handoverBackToTripAction),
            );
            await tester.pumpAndSettle();
            expect(find.byType(PickupScreen), findsNothing);
            expect(find.byType(JourneyDetailScreen), findsOneWidget);
            await tester.pump(const Duration(seconds: 5));
            await tester.pumpAndSettle();
          }

          await collect('Winter clothes', codes[11]!);
          expect(tester.takeException(), isNull);
          await _scrollToTop(tester);
          final toCollect = find.text(
            l.tripGroupHeader(l.tripGroupToCollect, 1),
          );
          await _reveal(tester, toCollect);
          expect(toCollect, findsOneWidget);
          final inCare = find.text(l.tripGroupHeader(l.tripGroupInCare, 1));
          await _reveal(tester, inCare);
          expect(inCare, findsOneWidget);
          await _reveal(tester, find.text('Winter clothes'));
          expect(find.text('Winter clothes'), findsOneWidget);

          await collect('Passport papers', codes[12]!);
          expect(tester.takeException(), isNull);
          await _scrollToTop(tester);
          final toCollectOne = find.text(
            l.tripGroupHeader(l.tripGroupToCollect, 1),
          );
          expect(toCollectOne, findsNothing);
          final inCareTwo = find.text(l.tripGroupHeader(l.tripGroupInCare, 2));
          for (var i = 0; i < 10 && inCareTwo.evaluate().isEmpty; i++) {
            expect(toCollectOne, findsNothing);
            await tester.drag(_verticalScroll.first, const Offset(0, -150));
            await tester.pumpAndSettle();
          }
          expect(inCareTwo, findsOneWidget);
          await _reveal(tester, find.text('Passport papers'));
          expect(find.text('Passport papers'), findsOneWidget);
          expect(find.text('Winter clothes'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('scenario 9: recipient missing', () {
    testWidgets(
      'sender sees Add recipient as the next action and reaches the form',
      (tester) async {
        final l = lookupL(_en);
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealDetail(
                id: 7,
                status: 'funded',
                senderId: 42,
                travelerId: 99,
                counterpartyName: 'Karim',
                recipientRecorded: false,
              ),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            FakeResponse(200, _problems(role: 'sender')),
          )
          ..on(
            'GET',
            '/api/deals/7/schedule-change',
            const FakeResponse(200, {
              'deal_id': 7,
              'tracking_number': null,
              'change': null,
            }),
          );
        await pumpDiscovery(
          tester,
          const DealScreen(dealId: 7),
          backend,
          device: _phone,
          extraRoutes: [
            GoRoute(
              path: '/deals/:id/recipient',
              name: Routes.dealRecipient,
              builder: (_, state) => RecipientScreen(
                dealId: int.parse(state.pathParameters['id']!),
              ),
            ),
          ],
        );
        final situation = find.text(l.situationRecipientNeeded);
        expect(situation, findsOneWidget);
        final statusCard = find.ancestor(
          of: situation,
          matching: find.byType(AppCard),
        );
        final addRecipient = find.descendant(
          of: statusCard,
          matching: find.widgetWithText(AppButton, l.nextActionAddRecipient),
        );
        await _reveal(tester, addRecipient, delta: 120);
        expect(addRecipient, findsOneWidget);
        await tester.tap(addRecipient);
        await tester.pumpAndSettle();
        expect(find.byType(RecipientScreen), findsOneWidget);
        expect(find.text(l.recipientTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('traveler sees that only the sender can add the recipient', (
      tester,
    ) async {
      final l = lookupL(_en);
      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _dealDetail(
              id: 7,
              status: 'funded',
              senderId: 99,
              travelerId: 42,
              counterpartyName: 'Sarah',
              recipientRecorded: false,
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/7/problems',
          FakeResponse(200, _problems(role: 'traveler')),
        )
        ..on(
          'GET',
          '/api/deals/7/schedule-change',
          const FakeResponse(200, {
            'deal_id': 7,
            'tracking_number': null,
            'change': null,
          }),
        );
      await pumpDiscovery(
        tester,
        const DealScreen(dealId: 7),
        backend,
        device: _phone,
      );
      expect(find.text(l.situationWaitingSenderRecipient), findsOneWidget);
      expect(find.text(l.recipientRequiredTravelerBody), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.nextActionAddRecipient),
        findsNothing,
      );
      expect(
        find.widgetWithText(AppButton, l.dealActionRecipient),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('scenario 10: pickup code wrong', () {
    testWidgets(
      'says attempts left, then locked until a time with what to do',
      (tester) async {
        final l = lookupL(_en);
        final lockedUntil = DateTime.now().toUtc().add(
          const Duration(minutes: 5),
        );
        var submits = 0;
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealDetail(
                id: 7,
                status: 'pickup_ready',
                senderId: 99,
                travelerId: 42,
                counterpartyName: 'Sarah',
                canSubmitPickup: true,
              ),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            FakeResponse(200, _problems(role: 'traveler')),
          )
          ..on(
            'GET',
            '/api/deals/7/schedule-change',
            const FakeResponse(200, {
              'deal_id': 7,
              'tracking_number': null,
              'change': null,
            }),
          )
          ..handle('POST', '/api/deals/7/handover/pickup', (_) {
            submits++;
            if (submits == 1) {
              return const FakeResponse(400, {
                'code': 'handover_code_invalid',
                'attempts_remaining': 4,
                'requires_new_code': false,
              });
            }
            return FakeResponse(409, {
              'code': 'handover_code_locked',
              'locked_until': lockedUntil.toIso8601String(),
            });
          });
        await pumpDiscovery(
          tester,
          const PickupScreen(dealId: 7),
          backend,
          device: _phone,
        );

        await tester.enterText(find.byType(TextField), 'ZZZZZZZZ');
        await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
        await tester.pumpAndSettle();
        expect(find.text(l.codeIncorrect), findsOneWidget);
        expect(find.text(l.codeAttemptsRemaining(4)), findsOneWidget);
        expect(l.codeIncorrect, contains('try again'));

        await tester.enterText(find.byType(TextField), 'YYYYYYYY');
        await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
        await tester.pumpAndSettle();
        expect(find.text(l.codeLockedTitle), findsWidgets);
        expect(
          find.text(
            l.codeLockedBody(LocaleFormats.time(_en, lockedUntil.toLocal())),
          ),
          findsOneWidget,
        );
        expect(find.byType(CodeCountdown, skipOffstage: false), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.widget<TextField>(find.byType(TextField)).enabled, false);
        expect(
          tester
              .widget<AppButton>(
                find.widgetWithText(AppButton, l.pickupConfirmAction),
              )
              .onPressed,
          isNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 11: safety period active', () {
    testWidgets(
      'traveler sees why delivery confirmation is unavailable and when it '
      'opens',
      (tester) async {
        final l = lookupL(_en);
        final availableAt = DateTime.now().toUtc().add(
          const Duration(minutes: 24),
        );
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealDetail(
                id: 7,
                status: 'picked_up',
                senderId: 99,
                travelerId: 42,
                counterpartyName: 'Sarah',
                pickupConfirmedAt: '2026-12-17T10:00:00Z',
                inBuffer: true,
                deliveryCodeAvailableAt: availableAt.toIso8601String(),
              ),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            FakeResponse(200, _problems(role: 'traveler')),
          )
          ..on(
            'GET',
            '/api/deals/7/schedule-change',
            const FakeResponse(200, {
              'deal_id': 7,
              'tracking_number': null,
              'change': null,
            }),
          );
        await pumpDiscovery(
          tester,
          const DeliveryScreen(dealId: 7),
          backend,
          device: _phone,
        );

        expect(
          find.text(
            l.dealDeliveryConfirmationOpensAt(
              LocaleFormats.time(_en, availableAt.toLocal()),
            ),
          ),
          findsOneWidget,
        );
        expect(find.text(l.deliverySafetyWaitingTravelerBody), findsOneWidget);
        expect(find.text(l.deliveryCodeTravelerNever), findsOneWidget);
        expect(find.byType(LockedCodePanel), findsOneWidget);
        expect(find.byType(CodeCountdown), findsOneWidget);
        expect(find.byType(CodeEntryField), findsNothing);
        expect(
          find.widgetWithText(AppButton, l.deliveryConfirmAction),
          findsNothing,
        );

        await _reveal(tester, find.text(l.deliveryCodeLockedWhy));
        await tester.tap(find.text(l.deliveryCodeLockedWhy));
        await tester.pumpAndSettle();
        expect(find.text(l.deliveryCodeLockedWhyBody), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 12: traveler delivers two parcels', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final l = lookupL(locale);
      final device = language == 'ar' ? _rtlPhone : _phone;

      testWidgets(
        'each delivery moves to the delivered group of the trip dashboard in '
        '$language',
        (tester) async {
          const codes = {21: 'MNOP1234', 22: 'QRST5678'};
          final delivered = <int>{};
          Map<String, dynamic> row(int id, String title, String sender) =>
              _deal(
                id: id,
                status: delivered.contains(id)
                    ? 'protection_window'
                    : 'picked_up',
                senderId: 80 + id,
                travelerId: 42,
                counterpartyName: sender,
                title: title,
                category: id == 21 ? 'small_box' : 'documents',
                journeyId: 501,
                matchId: 600 + id,
                pickupConfirmedAt: '2026-12-17T10:00:00Z',
                deliveryConfirmedAt: delivered.contains(id)
                    ? '2026-12-17T12:00:00Z'
                    : null,
                attention: delivered.contains(id)
                    ? const {}
                    : const {'can_submit_delivery_code': true},
              );
          Map<String, dynamic> detail(int id, String title, String sender) =>
              _dealDetail(
                id: id,
                status: delivered.contains(id)
                    ? 'protection_window'
                    : 'picked_up',
                senderId: 80 + id,
                travelerId: 42,
                counterpartyName: sender,
                title: title,
                category: id == 21 ? 'small_box' : 'documents',
                journeyId: 501,
                matchId: 600 + id,
                pickupConfirmedAt: '2026-12-17T10:00:00Z',
                deliveryConfirmedAt: delivered.contains(id)
                    ? '2026-12-17T12:00:00Z'
                    : null,
                canSubmitDelivery: !delivered.contains(id),
              );
          final backend = _tripBackend(journey: _journey())
            ..handle(
              'GET',
              '/api/deals',
              (request) => FakeResponse(
                200,
                request.query['scope'] == 'history'
                    ? const <Object>[]
                    : [
                        row(21, 'Gift box', 'Samir'),
                        row(22, 'Passport papers', 'Nadia'),
                      ],
              ),
            );
          for (final id in [21, 22]) {
            final title = id == 21 ? 'Gift box' : 'Passport papers';
            final sender = id == 21 ? 'Samir' : 'Nadia';
            backend
              ..handle(
                'GET',
                '/api/deals/$id',
                (_) => FakeResponse(200, detail(id, title, sender)),
              )
              ..on(
                'GET',
                '/api/deals/$id/problems',
                FakeResponse(200, _problems(role: 'traveler')),
              )
              ..on(
                'GET',
                '/api/deals/$id/schedule-change',
                FakeResponse(200, {
                  'deal_id': id,
                  'tracking_number': null,
                  'change': null,
                }),
              )
              ..handle('POST', '/api/deals/$id/handover/delivery', (request) {
                expect(request.body, {'code': codes[id]});
                delivered.add(id);
                return FakeResponse(200, {
                  'deal_id': id,
                  'kind': 'delivery',
                  'status': 'protection_window',
                  'changed': true,
                });
              });
          }
          await _pumpTripRoutes(
            tester,
            const _StartTrip(501),
            backend,
            locale: locale,
            device: device,
          );
          await _openTrip(tester);
          expect(
            Directionality.of(tester.element(find.byType(JourneyDetailScreen))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          await _reveal(
            tester,
            find.text(l.tripGroupHeader(l.tripGroupInCare, 2)),
          );
          expect(
            find.text(l.tripGroupHeader(l.tripGroupInCare, 2)),
            findsOneWidget,
          );

          Future<void> deliver(String title, String code) async {
            await _scrollToTop(tester);
            final titleFinder = find.text(title);
            await _reveal(tester, titleFinder);
            final card = find.ancestor(
              of: titleFinder,
              matching: find.byType(ParcelCard),
            );
            final action = find.descendant(
              of: card,
              matching: find.widgetWithText(
                AppButton,
                l.nextActionConfirmDelivery,
              ),
            );
            await _reveal(tester, action, delta: 120);
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.byType(DeliveryScreen), findsOneWidget);
            expect(find.text(title), findsWidgets);
            await tester.enterText(find.byType(TextField), code);
            await tester.tap(
              find.widgetWithText(AppButton, l.deliveryConfirmAction),
            );
            await tester.pumpAndSettle();
            expect(find.text(l.deliveryConfirmedTitle), findsWidgets);
            await tester.tap(
              find.widgetWithText(AppButton, l.handoverBackToTripAction),
            );
            await tester.pumpAndSettle();
            expect(find.byType(DeliveryScreen), findsNothing);
            expect(find.byType(JourneyDetailScreen), findsOneWidget);
            await tester.pump(const Duration(seconds: 5));
            await tester.pumpAndSettle();
          }

          await deliver('Gift box', codes[21]!);
          expect(tester.takeException(), isNull);
          await _scrollToTop(tester);
          final inCareOne = find.text(l.tripGroupHeader(l.tripGroupInCare, 1));
          await _reveal(tester, inCareOne);
          expect(inCareOne, findsOneWidget);
          final deliveredOne = find.text(
            l.tripGroupHeader(l.tripGroupDelivered, 1),
          );
          await _reveal(tester, deliveredOne);
          expect(deliveredOne, findsOneWidget);
          await _reveal(tester, find.text('Gift box'));
          expect(find.text('Gift box'), findsOneWidget);

          await deliver('Passport papers', codes[22]!);
          expect(tester.takeException(), isNull);
          await _scrollToTop(tester);
          final inCareOneHeader = find.text(
            l.tripGroupHeader(l.tripGroupInCare, 1),
          );
          expect(inCareOneHeader, findsNothing);
          final deliveredTwo = find.text(
            l.tripGroupHeader(l.tripGroupDelivered, 2),
          );
          for (var i = 0; i < 10 && deliveredTwo.evaluate().isEmpty; i++) {
            expect(inCareOneHeader, findsNothing);
            await tester.drag(_verticalScroll.first, const Offset(0, -150));
            await tester.pumpAndSettle();
          }
          expect(deliveredTwo, findsOneWidget);
          await _reveal(tester, find.text('Passport papers'));
          expect(find.text('Passport papers'), findsOneWidget);
          expect(find.text('Gift box'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('scenario 13: multi-stop trip', () {
    testWidgets(
      'the stop filter shows which parcels to collect and deliver at each '
      'stop',
      (tester) async {
        final l = lookupL(_en);
        final journey = _journey(
          legs: [
            _leg(id: 1, position: 0, mode: 'DRIVE', from: 'Paris', to: 'Lyon'),
            _leg(
              id: 2,
              position: 1,
              mode: 'FLIGHT',
              from: 'Lyon',
              to: 'Algiers',
              depart: '2026-12-22T15:00:00Z',
              arrive: '2026-12-22T18:00:00Z',
              proofRequired: true,
              proofState: 'approved',
              flightNumber: 'AH1006',
            ),
          ],
        );
        Map<String, dynamic> collect(
          int id,
          String title,
          String sender,
          String pickup,
        ) => _deal(
          id: id,
          status: 'pickup_ready',
          senderId: 70 + id,
          travelerId: 42,
          counterpartyName: sender,
          title: title,
          category: 'documents',
          pickup: pickup,
          journeyId: 501,
          attention: const {'can_submit_pickup_code': true},
        );
        Map<String, dynamic> caring(
          int id,
          String title,
          String sender,
          String pickup,
          String delivery,
        ) => _deal(
          id: id,
          status: 'picked_up',
          senderId: 70 + id,
          travelerId: 42,
          counterpartyName: sender,
          title: title,
          category: 'documents',
          pickup: pickup,
          delivery: delivery,
          journeyId: 501,
          pickupConfirmedAt: '2026-12-22T09:00:00Z',
          attention: const {'can_submit_delivery_code': true},
        );
        final backend = _tripBackend(
          journey: journey,
          deals: [
            collect(311, 'Winter clothes', 'Samir', 'Paris'),
            collect(312, 'Documents', 'Leila', 'Lyon'),
            caring(313, 'Passport papers', 'Nadia', 'Paris', 'Lyon'),
            caring(314, 'Gift box', 'Amina', 'Paris', 'Algiers'),
          ],
        );
        await pumpDiscovery(
          tester,
          const JourneyDetailScreen(journeyId: 501),
          backend,
          device: _tall,
        );
        for (final city in ['all', 'Paris', 'Lyon', 'Algiers']) {
          expect(find.byKey(ValueKey('trip-stop-$city')), findsOneWidget);
        }

        Future<void> pickStop(String city) async {
          await tester.tap(find.byKey(ValueKey('trip-stop-$city')));
          await tester.pumpAndSettle();
        }

        await pickStop('Lyon');
        expect(find.text('Documents'), findsOneWidget);
        expect(find.text('Passport papers'), findsOneWidget);
        expect(find.text('Winter clothes'), findsNothing);
        expect(find.text('Gift box'), findsNothing);
        expect(
          find.text(l.tripGroupHeader(l.tripGroupToCollect, 1)),
          findsOneWidget,
        );
        expect(
          find.text(l.tripGroupHeader(l.tripGroupInCare, 1)),
          findsOneWidget,
        );

        await pickStop('Algiers');
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text('Documents'), findsOneWidget);
        expect(find.text('Gift box'), findsOneWidget);
        expect(find.text('Passport papers'), findsNothing);
        expect(
          find.text(l.tripGroupHeader(l.tripGroupToCollect, 2)),
          findsOneWidget,
        );
        expect(
          find.text(l.tripGroupHeader(l.tripGroupInCare, 1)),
          findsOneWidget,
        );

        await pickStop('Paris');
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text('Passport papers'), findsOneWidget);
        expect(find.text('Gift box'), findsOneWidget);
        expect(find.text('Documents'), findsNothing);
        expect(
          find.text(l.tripGroupHeader(l.tripGroupToCollect, 1)),
          findsOneWidget,
        );
        expect(
          find.text(l.tripGroupHeader(l.tripGroupInCare, 2)),
          findsOneWidget,
        );

        await pickStop('all');
        for (final title in [
          'Winter clothes',
          'Documents',
          'Passport papers',
          'Gift box',
        ]) {
          expect(find.text(title), findsOneWidget, reason: title);
        }
        expect(
          find.text(l.tripGroupHeader(l.tripGroupToCollect, 2)),
          findsOneWidget,
        );
        expect(
          find.text(l.tripGroupHeader(l.tripGroupInCare, 2)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 14: payment fails', () {
    testWidgets(
      'posting payment failure offers retry and keeps the parcel on screen',
      (tester) async {
        final l = lookupL(_en);
        _stubBrowser(tester);
        var failed = false;
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/77',
            FakeResponse(200, _requestJson(id: 77, status: 'awaiting_deposit')),
          )
          ..handle(
            'GET',
            '/api/parcels/77/posting-deposit',
            (_) => FakeResponse(200, {
              'request_status': 'awaiting_deposit',
              'order': _postingOrder(paid: false, failed: failed),
              'price': _priceJson(),
            }),
          )
          ..handle(
            'GET',
            '/api/payments/orders/posting-ref',
            (_) =>
                FakeResponse(200, _postingOrder(paid: false, failed: failed)),
          )
          ..handle('POST', '/api/payments/orders/posting-ref/checkout', (_) {
            failed = true;
            return FakeResponse(
              201,
              _attempt(
                'checkout_pending',
                checkoutUrl: 'https://checkout.stripe.test/pay',
              ),
            );
          });
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(backend),
          device: _phone,
        );
        await tester.pumpAndSettle();
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.perspectiveSending), findsOneWidget);

        final payButton = find.widgetWithText(
          AppButton,
          l.paymentPayWith(_eur(3750, _en), l.paymentProviderStripe),
        );
        await _reveal(tester, payButton, delta: 150);
        await tester.tap(payButton);
        await _pumpUntil(tester, find.text(l.paymentFailedTitle));

        expect(find.text(l.paymentFailedTitle), findsOneWidget);
        expect(find.text(l.paymentFailedBody), findsOneWidget);
        final retry = find.widgetWithText(AppButton, l.actionRetry);
        expect(retry, findsOneWidget);
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.perspectiveSending), findsOneWidget);
        expect(find.text(l.publishedTitle), findsNothing);

        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(
          find.widgetWithText(
            AppButton,
            l.paymentPayWith(_eur(3750, _en), l.paymentProviderStripe),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Boost payment failure offers retry and keeps the delivery context on '
      'screen',
      (tester) async {
        final l = lookupL(_en);
        _stubBrowser(tester);
        var failed = false;
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealDetail(
                id: 7,
                status: 'payment_required',
                senderId: 42,
                travelerId: 99,
                counterpartyName: 'Karim',
              ),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/payment',
            FakeResponse(200, {
              'deal_id': 7,
              'deal_status': 'payment_required',
              'currency': 'EUR',
              'traveler_reward_eur_cents': 5000,
              'traveler_boost_bonus_eur_cents': 2000,
              'traveler_total_eur_cents': 7000,
              'platform_fee_eur_cents': 1250,
              'platform_boost_revenue_eur_cents': 500,
              'sender_total_with_boost_eur_cents': 8750,
              'order': _dealOrder(failed: failed),
            }),
          )
          ..handle(
            'GET',
            '/api/payments/orders/deal-ref',
            (_) => FakeResponse(200, _dealOrder(failed: failed)),
          )
          ..handle('POST', '/api/payments/orders/deal-ref/checkout', (_) {
            failed = true;
            return FakeResponse(
              201,
              _attempt(
                'checkout_pending',
                checkoutUrl: 'https://checkout.stripe.test/pay',
              ),
            );
          });
        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          container: containerFor(backend),
          device: _phone,
        );
        await tester.pumpAndSettle();
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.perspectiveSending), findsOneWidget);

        final payButton = find.widgetWithText(
          AppButton,
          l.paymentPayWith(_eur(2500, _en), l.paymentProviderStripe),
        );
        await _reveal(tester, payButton, delta: 150);
        await tester.tap(payButton);
        await _pumpUntil(tester, find.text(l.paymentFailedTitle));

        expect(find.text(l.paymentFailedTitle), findsOneWidget);
        expect(find.text(l.paymentFailedBody), findsOneWidget);
        final retry = find.widgetWithText(AppButton, l.actionRetry);
        expect(retry, findsOneWidget);
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.perspectiveSending), findsOneWidget);

        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(
          find.widgetWithText(
            AppButton,
            l.paymentPayWith(_eur(2500, _en), l.paymentProviderStripe),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('scenario 15: trip timing changes', () {
    testWidgets(
      'the sender sees the change and what to do, and can accept the new times',
      (tester) async {
        final l = lookupL(_en);
        var accepted = false;
        Map<String, dynamic> changeBody() => {
          'deal_id': 7,
          'tracking_number': 'WSL-7K3M9QXD',
          'change': {
            'id': 3,
            'status': 'pending_senders',
            'reason': 'The airline moved my flight.',
            'created_at': '2026-12-01T09:00:00Z',
            'applied_at': null,
            'withdrawn_at': null,
            'material': true,
            'informed': false,
            'reasons': ['shift'],
            'arrival_before': '2026-12-02T13:00:00Z',
            'arrival_after': '2026-12-02T17:00:00Z',
            'pickup_before': '2026-12-02T10:00:00Z',
            'pickup_after': '2026-12-02T14:00:00Z',
            'pickup_time_zone': 'Europe/Paris',
            'delivery_time_zone': 'Africa/Algiers',
            'deadline_at': '2026-12-02T20:00:00Z',
            'consent_state': accepted ? 'accepted' : 'pending',
            'can_answer': true,
            'actions': <String>[],
            'legs': [
              {
                'leg_id': 100,
                'position': 0,
                'mode': 'DRIVE',
                'origin_name': 'Paris',
                'destination_name': 'Algiers',
                'origin_time_zone': 'Europe/Paris',
                'destination_time_zone': 'Africa/Algiers',
                'depart_at_before': '2026-12-02T10:00:00Z',
                'arrive_at_before': '2026-12-02T13:00:00Z',
                'depart_at_after': '2026-12-02T14:00:00Z',
                'arrive_at_after': '2026-12-02T17:00:00Z',
                'changed': true,
              },
            ],
          },
        };
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealDetail(
                id: 7,
                status: 'pickup_ready',
                senderId: 42,
                travelerId: 99,
                counterpartyName: 'Karim',
                canRevealPickup: true,
              ),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            FakeResponse(200, _problems(role: 'sender')),
          )
          ..handle(
            'GET',
            '/api/deals/7/schedule-change',
            (_) => FakeResponse(200, changeBody()),
          )
          ..handle('POST', '/api/deals/7/schedule-change/accept', (_) {
            accepted = true;
            return FakeResponse(200, changeBody());
          });
        await pumpDiscovery(
          tester,
          const DealScreen(dealId: 7),
          backend,
          device: _tall,
          extraRoutes: [
            GoRoute(
              path: '/deals/:id/schedule-change',
              name: Routes.dealScheduleChange,
              builder: (_, state) => ScheduleChangeAnswerScreen(
                dealId: int.parse(state.pathParameters['id']!),
              ),
            ),
          ],
        );

        expect(find.text(l.scheduleAskedHeadline), findsOneWidget);
        expect(find.text(l.scheduleDealAskedBody), findsOneWidget);
        expect(find.text(l.scheduleReviewAction), findsOneWidget);
        await tester.tap(find.text(l.scheduleReviewAction));
        await tester.pumpAndSettle();

        expect(find.byType(ScheduleChangeAnswerScreen), findsOneWidget);
        expect(find.text(l.scheduleAskedHeadline), findsOneWidget);
        expect(find.text(l.scheduleAskedBody), findsOneWidget);
        expect(find.text(l.scheduleCompareTitle), findsOneWidget);
        expect(find.text(l.schedulePickup), findsWidgets);
        expect(find.text(l.scheduleArrival), findsWidgets);
        expect(find.text(l.scheduleReasonShift), findsOneWidget);
        expect(find.text('The airline moved my flight.'), findsOneWidget);
        String when(String iso, String zone) =>
            LocaleFormats.dateTime(_en, DateTime.parse(iso), zone: zone);
        expect(
          find.text(when('2026-12-02T10:00:00Z', 'Europe/Paris')),
          findsWidgets,
        );
        expect(
          find.text(when('2026-12-02T14:00:00Z', 'Europe/Paris')),
          findsWidgets,
        );
        expect(
          find.text(when('2026-12-02T13:00:00Z', 'Africa/Algiers')),
          findsWidgets,
        );
        expect(
          find.text(when('2026-12-02T17:00:00Z', 'Africa/Algiers')),
          findsWidgets,
        );
        expect(
          find.widgetWithText(AppButton, l.scheduleAcceptAction),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(AppButton, l.scheduleDeclineAction),
          findsOneWidget,
        );

        await tester.tap(
          find.widgetWithText(AppButton, l.scheduleAcceptAction),
        );
        await tester.pumpAndSettle();
        expect(
          backend.to('POST', '/api/deals/7/schedule-change/accept'),
          hasLength(1),
        );
        expect(find.text(l.scheduleYouAcceptedHeadline), findsOneWidget);
        expect(find.text(l.scheduleDealAcceptedBody), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('scenario 16: delivery disputed', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final device = language == 'ar' ? _rtlPhone : _phone;

      testWidgets(
        'the open issue shows on Home, My parcels, My trips and the delivery, '
        'and the dispute page is reachable in $language',
        (tester) => _runDisputeScenario(tester, locale: locale, device: device),
      );
    }
  });

  group('scenario 17: app reopened mid-operation', () {
    testWidgets(
      're-pumping from scratch over the same server state lands on the same '
      'next step',
      (tester) async {
        final l = lookupL(_en);
        final backend =
            _appBackend(
                deals: [
                  _deal(
                    id: 7,
                    status: 'pickup_ready',
                    senderId: 99,
                    travelerId: 42,
                    counterpartyName: 'Sarah',
                    title: 'Winter clothes',
                    attention: const {'can_submit_pickup_code': true},
                  ),
                ],
              )
              ..on(
                'GET',
                '/api/deals/7',
                FakeResponse(
                  200,
                  _dealDetail(
                    id: 7,
                    status: 'pickup_ready',
                    senderId: 99,
                    travelerId: 42,
                    counterpartyName: 'Sarah',
                    canSubmitPickup: true,
                  ),
                ),
              )
              ..on(
                'GET',
                '/api/deals/7/problems',
                FakeResponse(200, _problems(role: 'traveler')),
              )
              ..on(
                'GET',
                '/api/deals/7/schedule-change',
                const FakeResponse(200, {
                  'deal_id': 7,
                  'tracking_number': null,
                  'change': null,
                }),
              );

        await _bootApp(tester, backend);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.situationCollectFrom('Sarah')), findsOneWidget);
        final nextAction = find.widgetWithText(
          AppButton,
          l.nextActionConfirmCollection,
        );
        expect(nextAction, findsOneWidget);
        final dealsBefore = backend.to('GET', '/api/deals').length;
        await _shutdownApp(tester);

        // A fresh app process over the same server state.
        backend.session = coreFor(backend);
        await _bootApp(tester, backend);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text(l.situationCollectFrom('Sarah')), findsOneWidget);
        expect(nextAction, findsOneWidget);
        expect(
          backend.to('GET', '/api/deals').length,
          greaterThan(dealsBefore),
        );

        await _reveal(tester, nextAction, delta: 150);
        await tester.tap(nextAction);
        await _settle(tester, 20);
        expect(find.byType(PickupScreen), findsOneWidget);
        expect(find.text(l.pickupTravelerTitle), findsWidgets);
        expect(find.text('Winter clothes'), findsWidgets);
        expect(find.byType(CodeEntryField), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _shutdownApp(tester);
      },
    );
  });
}
