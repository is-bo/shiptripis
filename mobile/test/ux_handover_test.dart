/// UX redesign phase 3B: the pickup and delivery handover screens.
///
/// Presentation and return navigation only: the code authorization, reveals,
/// attempts, lockouts, 30-minute delivery lock and the traveller's inability
/// to see the delivery code are unchanged and tested alongside the new copy.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/layout/app_scaffold.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/deals/pickup_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _large = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _en = Locale('en');

Map<String, dynamic> _deal({
  required bool sender,
  String status = 'pickup_ready',
  bool pickupConfirmed = false,
  bool deliveryConfirmed = false,
  bool inBuffer = false,
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
  bool canRevealDelivery = false,
  bool canSubmitDelivery = false,
  bool recipientRecorded = true,
  int? journeyId = 501,
  String? deliveryCodeAvailableAt,
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  String? protectionEndsAt,
  bool canRate = false,
  int travelerTotalMinor = 3000,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  final confirmedPickupAt = pickupConfirmed ? '2026-12-17T10:00:00Z' : null;
  final confirmedDeliveryAt = deliveryConfirmed ? '2026-12-17T12:00:00Z' : null;
  return {
    'id': 7,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'journey_id': journeyId,
    'status': status,
    'activity_state': 'active',
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'pickup_city': 'Paris',
    'delivery_city': 'Algiers',
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Karim' : 'Sarah',
      'photo': null,
    },
    'parcel': {
      'title': 'Winter clothes',
      'category': 'clothing',
      'weight_kg': 2.5,
    },
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': false,
    'funded_at': '2026-12-17T09:00:00Z',
    'pickup_confirmed_at': pickupConfirmedAt ?? confirmedPickupAt,
    'delivery_code_available_at': deliveryCodeAvailableAt,
    'delivery_confirmed_at': deliveryConfirmedAt ?? confirmedDeliveryAt,
    'protection_ends_at': protectionEndsAt,
    'recipient': recipientRecorded
        ? (sender
              ? {
                  'full_name': 'Yamina Haddad',
                  'email': 'recipient@example.invalid',
                  'revision': 1,
                }
              : {'recorded': true})
        : null,
    'handover': {
      'deal_status': status,
      'pickup_confirmed_at': pickupConfirmedAt ?? confirmedPickupAt,
      'delivery_code_available_at': deliveryCodeAvailableAt,
      'delivery_confirmed_at': deliveryConfirmedAt ?? confirmedDeliveryAt,
      'in_delivery_code_buffer': inBuffer,
      'pickup': {
        'exists': !pickupConfirmed,
        'status': pickupConfirmed ? 'used' : 'active',
        'rotation': 1,
      },
      'delivery': {
        'exists': deliveryConfirmed || inBuffer,
        'status': deliveryConfirmed
            ? 'used'
            : (inBuffer ? 'buffered' : 'active'),
      },
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': canRevealDelivery,
      'can_submit_delivery_code': canSubmitDelivery,
      'traveler_can_view_delivery_code': false,
    },
    'terms': {
      'currency': 'EUR',
      'is_legacy': false,
      'traveler_reward_minor': travelerTotalMinor,
      'traveler_total_minor': travelerTotalMinor,
    },
    'ratings': {
      'deal_id': 7,
      'state': canRate ? 'available' : 'expired',
      'viewer_role': sender ? 'sender' : 'traveler',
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
        'delivery_confirmed_at': confirmedDeliveryAt,
      },
  };
}

Map<String, dynamic> _problems({List<String> kinds = const []}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': 'traveler',
  'no_show_kind': 'sender_unavailable',
  'can_report_no_show': false,
  'no_show_reason': 'not_open',
  'no_show_available_at': null,
  'reportable_kinds': kinds,
  'claimable_kinds': <String>[],
  'photo_kinds': <String>[],
  'results': <Object>[],
};

FakeBackend _baseBackend(
  Map<String, dynamic> deal, {
  List<String> problemKinds = const [],
}) => discoveryBackend()
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on(
    'GET',
    '/api/deals/7/problems',
    FakeResponse(200, _problems(kinds: problemKinds)),
  );

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
}) async {
  await pumpDiscovery(
    tester,
    screen,
    backend,
    locale: locale,
    device: device,
    captureBoundary: captureBoundary,
  );
}

Future<void> _pumpRoutes(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  required List<RouteBase> routes,
  Locale locale = _en,
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
}) async {
  final container = discoveryContainer(backend);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: routes,
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
}

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

class _StartTrip extends StatelessWidget {
  const _StartTrip();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => context.openJourney(501),
        child: const Text('start-trip'),
      ),
    ),
  );
}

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

Map<String, dynamic> _journey() => {
  'id': 501,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': 'active',
  'notes': '',
  'editable': false,
  'edit_blocked_code': 'journey_not_editable',
  'published_at': '2026-12-01T08:00:00Z',
  'start_place': _place(501, 'Paris', 'FR'),
  'destination_place': _place(502, 'Algiers', 'DZ'),
  'start_location': null,
  'destination_location': null,
  'legs': [
    {
      'id': 1,
      'position': 0,
      'mode': 'DRIVE',
      'origin_place': _place(501, 'Paris', 'FR'),
      'destination_place': _place(502, 'Algiers', 'DZ'),
      'depart_at': '2026-12-22T10:00:00Z',
      'arrive_at': '2026-12-22T13:00:00Z',
      'capacity_kg': '12.00',
      'capacity_parcels': 3,
      'flight_number': '',
      'has_approved_proof': false,
      'proof_required': false,
      'proof_state': 'not_required',
      'distance_meters': 300000,
      'proofs': <Object>[],
    },
  ],
};

Map<String, dynamic> _summaryDeal({required bool pickedUp}) => {
  'id': 7,
  'sender_id': 99,
  'traveler_id': 42,
  'status': pickedUp ? 'picked_up' : 'pickup_ready',
  'activity_state': 'active',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'journey_id': 501,
  'match_id': 77,
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  'counterparty': {'id': 99, 'name': 'Sarah'},
  'parcel': {
    'title': 'Winter clothes',
    'category': 'clothing',
    'weight_kg': 2.5,
  },
  'open_issue': false,
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': !pickedUp,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
  },
  'terms': {
    'currency': 'EUR',
    'is_legacy': false,
    'traveler_reward_minor': 3000,
    'traveler_total_minor': 3000,
  },
  'funded_at': '2026-12-01T09:00:00Z',
  'pickup_confirmed_at': pickedUp ? '2026-12-17T10:00:00Z' : null,
  'delivery_confirmed_at': null,
};

void main() {
  loadUxScreenshotFonts();

  group('pickup, sender', () {
    testWidgets('keeps the code hidden until tapped, then warns prominently', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
          )..on(
            'GET',
            '/api/deals/7/handover/pickup-code',
            FakeResponse(200, {
              'code': 'ABCD1234',
              'formatted': 'ABCD-1234',
              'kind': 'pickup',
              'available_at': null,
              'rotation': 1,
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.pickupShowTo('Karim')), findsOneWidget);
      expect(find.text(l.pickupSenderInstruction('Karim')), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.pickupSenderReveal),
        findsOneWidget,
      );
      expect(find.byType(CodeDisplay), findsNothing);
      expect(find.text(l.pickupSenderWarning), findsNothing);
      expect(backend.to('GET', '/api/deals/7/handover/pickup-code'), isEmpty);

      await tester.tap(find.widgetWithText(AppButton, l.pickupSenderReveal));
      await tester.pumpAndSettle();

      expect(
        backend.to('GET', '/api/deals/7/handover/pickup-code'),
        hasLength(1),
      );
      expect(find.byType(CodeDisplay), findsOneWidget);
      expect(
        tester.widget<CodeDisplay>(find.byType(CodeDisplay)).formatted,
        'ABCD-1234',
      );
      expect(find.text(l.pickupSenderWarning), findsOneWidget);
      expect(find.text(l.codeRotate), findsOneWidget);
    });

    testWidgets('a confirmed pickup speaks to the sender, not the traveller', (
      tester,
    ) async {
      final backend = _baseBackend(
        _deal(
          sender: true,
          status: 'picked_up',
          pickupConfirmed: true,
          pickupConfirmedAt: '2026-12-17T10:00:00Z',
        ),
      );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.wayHasParcel('Karim')), findsOneWidget);
      expect(find.text(l.pickupCollectedSenderBody), findsOneWidget);
      expect(find.text('Parcel collected'), findsNothing);
      expect(find.text("You're carrying this parcel now."), findsNothing);
      expect(
        find.widgetWithText(AppButton, l.pickupFollowTrip),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(AppButton, l.handoverBackToTripAction),
        findsNothing,
      );
    });

    testWidgets('a refused reveal says the sender must add the recipient', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(
              sender: true,
              status: 'funded',
              recipientRecorded: false,
              canRevealPickup: true,
            ),
          )..on(
            'GET',
            '/api/deals/7/handover/pickup-code',
            const FakeResponse(409, {
              'code': 'recipient_required',
              'detail': 'Add the recipient to get your pickup code.',
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.pickupSenderReveal));
      await tester.pumpAndSettle();

      expect(find.text(l.recipientRequiredBody), findsOneWidget);
    });
  });

  group('pickup, traveller', () {
    testWidgets('success returns to the trip route and never opens delivery', (
      tester,
    ) async {
      final availableAt = DateTime.now().toUtc().add(
        const Duration(minutes: 30),
      );
      var pickedUp = false;
      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7/problems',
          FakeResponse(200, _problems(kinds: const ['pickup_refused'])),
        )
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _deal(
              sender: false,
              status: pickedUp ? 'picked_up' : 'pickup_ready',
              pickupConfirmed: pickedUp,
              canSubmitPickup: !pickedUp,
              deliveryCodeAvailableAt: availableAt.toIso8601String(),
            ),
          ),
        )
        ..handle('POST', '/api/deals/7/handover/pickup', (request) {
          expect(request.body, {'code': 'ABCD1234'});
          pickedUp = true;
          return const FakeResponse(200, {
            'deal_id': 7,
            'kind': 'pickup',
            'status': 'picked_up',
            'changed': true,
          });
        });
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.byType(CodeEntryField), findsNothing);
      await _saySame(tester);
      expect(find.text(l.codeAskFor('Sarah')), findsOneWidget);
      expect(find.text(l.pickupTravelerInstruction('Sarah')), findsOneWidget);
      expect(find.byType(CodeEntryField), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ABCD1234');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
      await tester.pumpAndSettle();

      expect(find.text(l.pickupCollectedTitle), findsWidgets);
      expect(find.text(l.pickupCollectedTravelerBody), findsOneWidget);
      expect(
        find.text(
          l.pickupCollectedDeliveryFrom(
            LocaleFormats.time(_en, availableAt.toLocal()),
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l.deliveryConfirmAction), findsNothing);
      expect(find.byType(DeliveryScreen), findsNothing);
      expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));

      await tester.tap(
        find.widgetWithText(AppButton, l.handoverBackToTripAction),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('at journey-detail'), findsOneWidget);
      expect(find.textContaining('501'), findsOneWidget);
    });

    testWidgets('wrong code shows remaining attempts and what to do next', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
          )..on(
            'POST',
            '/api/deals/7/handover/pickup',
            const FakeResponse(400, {
              'code': 'handover_code_invalid',
              'attempts_remaining': 4,
              'requires_new_code': false,
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await _saySame(tester);
      await tester.enterText(find.byType(TextField), 'ZZZZZZZZ');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
      await tester.pumpAndSettle();

      expect(find.text(l.codeIncorrect), findsOneWidget);
      expect(find.text(l.codeAttemptsRemaining(4)), findsOneWidget);
      expect(find.byType(CodeEntryField), findsOneWidget);
    });

    testWidgets('a superseded code asks the sender for a new one', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
          )..on(
            'POST',
            '/api/deals/7/handover/pickup',
            const FakeResponse(400, {
              'code': 'handover_code_invalid',
              'requires_new_code': true,
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await _saySame(tester);
      await tester.enterText(find.byType(TextField), 'ZZZZZZZZ');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
      await tester.pumpAndSettle();

      expect(find.text(l.codeRequiresNewCodeBody), findsOneWidget);
      expect(l.codeRequiresNewCodeBody, contains('Ask the sender'));
    });

    testWidgets('a lockout names the server time and disables entry', (
      tester,
    ) async {
      final lockedUntil = DateTime.now().toUtc().add(
        const Duration(minutes: 5),
      );
      final backend =
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
          )..on(
            'POST',
            '/api/deals/7/handover/pickup',
            FakeResponse(409, {
              'code': 'handover_code_locked',
              'locked_until': lockedUntil.toIso8601String(),
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await _saySame(tester);
      await tester.enterText(find.byType(TextField), 'ZZZZZZZZ');
      await tester.pumpAndSettle();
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
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    });

    testWidgets('recipient not set says only the sender can fix it', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
          )..on(
            'POST',
            '/api/deals/7/handover/pickup',
            const FakeResponse(409, {
              'code': 'recipient_not_set',
              'detail': 'No recipient recorded yet.',
            }),
          );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await _saySame(tester);
      await tester.enterText(find.byType(TextField), 'ABCD1234');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
      await tester.pumpAndSettle();

      expect(find.text(l.recipientRequiredTravelerBody), findsOneWidget);
      expect(
        l.recipientRequiredTravelerBody,
        'Only the sender can fix this: they must add the recipient first.',
      );
    });

    testWidgets('Having a problem? offers refusal and reporting', (
      tester,
    ) async {
      final backend = _baseBackend(
        _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
        problemKinds: const ['pickup_refused', 'parcel_damaged'],
      );
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      // One help page for every delivery screen: refusal and the parcel
      // problems sit in it as the server allows them.
      await tester.tap(find.text(l.dealHavingProblem));
      await tester.pumpAndSettle();
      expect(find.text(l.problemKindPickupRefused), findsOneWidget);
      expect(find.text(l.disputeReasonDamaged), findsOneWidget);

      // Choosing a kind closes the help page and opens that kind's report.
      await tester.tap(find.text(l.disputeReasonDamaged));
      await tester.pumpAndSettle();
      expect(find.text(l.dealHavingProblem), findsNothing);
      expect(find.text(l.disputeReasonDamaged), findsOneWidget);
    });

    testWidgets('a parcel photo that cannot load says so and offers retry', (
      tester,
    ) async {
      var urlCalls = 0;
      final deal = _deal(
        sender: false,
        status: 'pickup_ready',
        canSubmitPickup: true,
      )..['delivery_request_id'] = 12;
      final backend = _baseBackend(deal)
        ..on(
          'GET',
          '/api/parcels/12',
          const FakeResponse(200, {
            'id': 12,
            'sender_id': 99,
            'status': 'matched',
            'kind': 'delivery',
            'title': 'Winter clothes',
            'category': 'clothing',
            'item_photo_media_id': 501,
            'media': [
              {
                'id': 501,
                'purpose': 'item_photo',
                'content_type': 'image/jpeg',
                'byte_size': 1024,
              },
            ],
          }),
        )
        ..handle('GET', '/api/parcels/12/media/501/url', (_) {
          urlCalls++;
          return const FakeResponse(500, {'detail': 'boom'});
        });
      await _pump(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.photoLoadFailed), findsOneWidget);
      expect(find.text(l.collectPhotoFrom('Sarah')), findsNothing);
      await tester.tap(find.widgetWithText(AppButton, l.actionRetry));
      await tester.pumpAndSettle();
      expect(urlCalls, 2);
    });

    testWidgets('arrived ticket uses updated leg times from tracking', (
      tester,
    ) async {
      final deal =
          _deal(
              sender: false,
              status: 'protection_window',
              pickupConfirmed: true,
              deliveryConfirmed: true,
              protectionEndsAt: DateTime.now()
                  .toUtc()
                  .add(const Duration(hours: 47))
                  .toIso8601String(),
            )
            ..['route'] = {
              'basis': 'funded_snapshot',
              'journey_id': 501,
              'legs': [
                {
                  'leg_id': 101,
                  'position': 0,
                  'mode': 'FLIGHT',
                  'depart_at': '2026-12-22T10:00:00Z',
                  'arrive_at': '2026-12-22T13:00:00Z',
                  'carries_parcel': true,
                  'origin': {
                    'kind': 'locality',
                    'id': 1,
                    'name': 'Paris',
                    'display_label': 'Paris',
                    'time_zone': 'Europe/Paris',
                  },
                  'destination': {
                    'kind': 'locality',
                    'id': 2,
                    'name': 'Algiers',
                    'display_label': 'Algiers',
                    'time_zone': 'Africa/Algiers',
                  },
                },
              ],
              'handover_stops': <Object>[],
            }
            ..['tracking'] = [
              {
                'leg_id': 101,
                'position': 0,
                'mode': 'FLIGHT',
                'events': [
                  {
                    'kind': 'departed',
                    'state': 'pending',
                    'scheduled_at': '2026-12-22T17:00:00Z',
                    'expected_at': '2026-12-22T18:00:00Z',
                    'confirmed_at': null,
                  },
                  {
                    'kind': 'arrived',
                    'state': 'pending',
                    'scheduled_at': '2026-12-22T20:00:00Z',
                    'expected_at': '2026-12-22T21:00:00Z',
                    'confirmed_at': null,
                  },
                ],
              },
            ];
      await _pump(tester, const DeliveryScreen(dealId: 7), _baseBackend(deal));
      // 18:00Z in Paris is 19:00; 21:00Z in Algiers is 22:00.
      expect(find.text('19:00'), findsOneWidget);
      expect(find.text('22:00'), findsOneWidget);
      expect(find.text('11:00'), findsNothing);
    });
  });

  group('delivery, traveller', () {
    testWidgets('the safety lock names the server time and re-reads at zero', (
      tester,
    ) async {
      final availableAt = DateTime.now().toUtc().add(
        const Duration(minutes: 24),
      );
      final backend = _baseBackend(
        _deal(
          sender: false,
          status: 'picked_up',
          pickupConfirmed: true,
          pickupConfirmedAt: '2026-12-17T10:00:00Z',
          inBuffer: true,
          deliveryCodeAvailableAt: availableAt.toIso8601String(),
        ),
      );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(
        find.text(
          l.dealDeliveryConfirmationOpensAt(
            LocaleFormats.time(_en, availableAt.toLocal()),
          ),
        ),
        findsOneWidget,
      );
      expect(find.byType(LockedCodePanel), findsOneWidget);
      expect(find.byType(CodeCountdown), findsOneWidget);
      expect(find.text(l.deliverySafetyWaitingTravelerBody), findsOneWidget);
      expect(find.byType(CodeEntryField), findsNothing);
      expect(
        find.widgetWithText(AppButton, l.deliveryConfirmAction),
        findsNothing,
      );
      expect(
        find.widgetWithText(AppButton, l.deliveryCodeReveal),
        findsNothing,
      );
    });

    testWidgets('an elapsed countdown asks the server instead of unlocking', (
      tester,
    ) async {
      final past = DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 1))
          .toIso8601String();
      var calls = 0;
      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()))
        ..handle('GET', '/api/deals/7', (_) {
          calls++;
          return FakeResponse(
            200,
            calls == 1
                ? _deal(
                    sender: false,
                    status: 'picked_up',
                    pickupConfirmed: true,
                    inBuffer: true,
                    deliveryCodeAvailableAt: past,
                  )
                : _deal(
                    sender: false,
                    status: 'delivery_ready',
                    pickupConfirmed: true,
                    canSubmitDelivery: true,
                    deliveryCodeAvailableAt: past,
                  ),
          );
        });
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);

      expect(calls, greaterThanOrEqualTo(2));
      expect(find.byType(CodeEntryField), findsOneWidget);
      expect(find.byType(LockedCodePanel), findsNothing);
    });

    testWidgets('shows the code entry, instruction and problem access', (
      tester,
    ) async {
      final backend = _baseBackend(
        _deal(
          sender: false,
          status: 'delivery_ready',
          pickupConfirmed: true,
          pickupConfirmedAt: '2026-12-17T10:00:00Z',
          canSubmitDelivery: true,
        ),
        problemKinds: const ['recipient_unavailable'],
      );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.codeAskFor(l.dealTheRecipient)), findsOneWidget);
      expect(find.text(l.deliveryKeepParcelTitle), findsOneWidget);
      expect(find.text(l.deliveryKeepParcelBody), findsOneWidget);
      expect(find.text(l.deliveryStepGive), findsOneWidget);
      expect(find.byType(CodeEntryField), findsOneWidget);
      await tester.drag(_verticalScroll.first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text(l.deliveryCodeTravelerNever), findsOneWidget);
      await tester.drag(_verticalScroll.first, const Offset(0, 500));
      await tester.pumpAndSettle();
      // The button counts what is missing until the code is whole.
      expect(
        find.widgetWithText(AppButton, l.codeMoreToType(8)),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(AppButton, l.deliveryCodeReveal),
        findsNothing,
      );
      expect(find.byType(CodeDisplay), findsNothing);

      await tester.tap(find.text(l.dealHavingProblem));
      await tester.pumpAndSettle();
      expect(find.text(l.problemKindRecipientUnavailable), findsOneWidget);
      expect(find.text(l.problemKindPickupRefused), findsNothing);
    });

    testWidgets('confirming the recipient code shows the success state', (
      tester,
    ) async {
      final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
      var delivered = false;
      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()))
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _deal(
              sender: false,
              status: delivered ? 'protection_window' : 'delivery_ready',
              pickupConfirmed: true,
              pickupConfirmedAt: '2026-12-17T10:00:00Z',
              deliveryConfirmed: delivered,
              canSubmitDelivery: !delivered,
              protectionEndsAt: delivered ? endsAt.toIso8601String() : null,
              canRate: delivered,
            ),
          ),
        )
        ..handle('POST', '/api/deals/7/handover/delivery', (request) {
          expect(request.body, {'code': 'ABCD1234'});
          delivered = true;
          return const FakeResponse(200, {
            'deal_id': 7,
            'kind': 'delivery',
            'status': 'protection_window',
            'changed': true,
          });
        });
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.enterText(find.byType(TextField), 'ABCD1234');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.deliveryConfirmAction));
      await tester.pumpAndSettle();

      expect(find.text(l.codeAcceptedTitle), findsOneWidget);
      expect(find.text(l.codeAcceptedGive(l.dealTheRecipient)), findsOneWidget);
      expect(find.byType(CodeTiles), findsOneWidget);
      expect(tester.widget<CodeTiles>(find.byType(CodeTiles)).text, 'ABCD1234');
      expect(find.byType(CodeEntryField), findsNothing);
      expect(find.widgetWithText(AppButton, l.actionDone), findsOneWidget);
      // The parcel changes hands now; rating waits for the delivery's page.
      expect(find.text(l.nextActionRate), findsNothing);
      expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));
    });
  });

  group('delivery, sender', () {
    testWidgets('the recipient gets the code and the sender may reveal it', (
      tester,
    ) async {
      final backend =
          _baseBackend(
            _deal(
              sender: true,
              status: 'delivery_ready',
              pickupConfirmed: true,
              pickupConfirmedAt: '2026-12-17T10:00:00Z',
              canRevealDelivery: true,
            ),
          )..on(
            'GET',
            '/api/deals/7/handover/delivery-code',
            FakeResponse(200, {
              'code': 'WXYZ5678',
              'formatted': 'WXYZ-5678',
              'kind': 'delivery',
              'available_at': null,
              'rotation': 1,
            }),
          );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.deliveryCodeSenderWarning), findsOneWidget);
      expect(
        find.text(l.deliveryCodeSentToRecipient('recipient@example.invalid')),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(AppButton, l.deliveryCodeReveal),
        findsOneWidget,
      );
      expect(find.byType(CodeDisplay), findsNothing);

      await tester.ensureVisible(
        find.widgetWithText(AppButton, l.deliveryCodeReveal),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, l.deliveryCodeReveal));
      await tester.pumpAndSettle();

      expect(
        backend.to('GET', '/api/deals/7/handover/delivery-code'),
        hasLength(1),
      );
      expect(find.byType(CodeDisplay), findsOneWidget);
      expect(
        tester.widget<CodeDisplay>(find.byType(CodeDisplay)).formatted,
        'WXYZ-5678',
      );
      await tester.drag(_verticalScroll.first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text(l.deliverySenderExplainer), findsOneWidget);
    });

    testWidgets('success gives the sender View delivery, not a trip return', (
      tester,
    ) async {
      final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
      final backend = _baseBackend(
        _deal(
          sender: true,
          status: 'protection_window',
          pickupConfirmed: true,
          deliveryConfirmed: true,
          protectionEndsAt: endsAt.toIso8601String(),
        ),
      );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.arrivedTitle), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.actionDone), findsOneWidget);
      expect(find.text(l.dealDetails), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.handoverBackToTripAction),
        findsNothing,
      );
      expect(find.text(l.moneyTotalYouReceive), findsNothing);
    });
  });

  group('delivery success money and review', () {
    testWidgets('shows earnings and protection wording, never paid now', (
      tester,
    ) async {
      final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
      final backend = _baseBackend(
        _deal(
          sender: false,
          status: 'protection_window',
          pickupConfirmed: true,
          pickupConfirmedAt: '2026-12-17T10:00:00Z',
          deliveryConfirmed: true,
          protectionEndsAt: endsAt.toIso8601String(),
          canRate: true,
          travelerTotalMinor: 3000,
        ),
      );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(find.text(l.arrivedWellDone('Amina')), findsOneWidget);
      expect(find.text('The recipient has the parcel.'), findsOneWidget);
      // Opened later, it never says to give a parcel that is already given.
      expect(find.text(l.codeAcceptedTitle), findsNothing);
      expect(find.text(Money.eurCents(3000).format(_en)), findsWidgets);
      expect(
        find.text(
          l.deliveryPayoutAfterProtection(
            LocaleFormats.dateTime(_en, endsAt.toLocal()),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'after 48 hours of protection, if no problem is reported',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(AppButton, l.handoverBackToTripAction),
        findsOneWidget,
      );
      expect(find.text(l.nextActionRate), findsOneWidget);
      expect(find.text(l.ratingTitle), findsNothing);
      await tester.ensureVisible(find.text(l.dealDetails));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.dealDetails));
      await tester.pumpAndSettle();
      final allSteps = find.byKey(const ValueKey('deal-all-steps'));
      await tester.scrollUntilVisible(
        allSteps,
        200,
        scrollable: _verticalScroll.last,
      );
      await tester.ensureVisible(allSteps);
      await tester.pumpAndSettle();
      await tester.tap(allSteps);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(l.protectionTitle),
        200,
        scrollable: _verticalScroll.last,
      );
      expect(find.text(l.protectionTitle), findsWidgets);
    });

    testWidgets('review link appears only when the server allows it', (
      tester,
    ) async {
      final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
      final backend = _baseBackend(
        _deal(
          sender: false,
          status: 'protection_window',
          pickupConfirmed: true,
          deliveryConfirmed: true,
          protectionEndsAt: endsAt.toIso8601String(),
          canRate: false,
        ),
      );
      await _pump(tester, const DeliveryScreen(dealId: 7), backend);
      final l = lookupL(_en);

      expect(
        find.widgetWithText(AppButton, l.handoverBackToTripAction),
        findsOneWidget,
      );
      expect(find.text(l.nextActionRate), findsNothing);
    });
  });

  group('handover from the trip dashboard', () {
    testWidgets(
      'Back to my trip pops to the same dashboard, refreshes it and keeps '
      'the scroll position',
      (tester) async {
        var pickedUp = false;
        final backend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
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
          ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()))
          ..handle('GET', '/api/deals', (request) {
            if (request.query['scope'] == 'history') {
              return const FakeResponse(200, <Object>[]);
            }
            return FakeResponse(200, [
              for (var i = 0; i < 5; i++)
                if (i == 4)
                  _summaryDeal(pickedUp: pickedUp)
                else
                  {
                    ..._summaryDeal(pickedUp: false),
                    'id': 100 + i,
                    'status': 'completed',
                    'pickup_confirmed_at': '2026-12-10T10:00:00Z',
                    'delivery_confirmed_at': '2026-12-10T12:00:00Z',
                    'parcel': {
                      'title': 'Extra parcel $i',
                      'category': 'other',
                      'weight_kg': 1.0,
                    },
                    'attention': {
                      'can_reveal_pickup_code': false,
                      'can_submit_pickup_code': false,
                      'can_reveal_delivery_code': false,
                      'can_submit_delivery_code': false,
                      'can_rate': false,
                    },
                  },
            ]);
          })
          ..handle(
            'GET',
            '/api/deals/7',
            (_) => FakeResponse(
              200,
              _deal(
                sender: false,
                status: pickedUp ? 'picked_up' : 'pickup_ready',
                pickupConfirmed: pickedUp,
                canSubmitPickup: !pickedUp,
              ),
            ),
          )
          ..handle('POST', '/api/deals/7/handover/pickup', (_) {
            pickedUp = true;
            return const FakeResponse(200, {
              'deal_id': 7,
              'kind': 'pickup',
              'status': 'picked_up',
              'changed': true,
            });
          });
        await _pumpRoutes(
          tester,
          const _StartTrip(),
          backend,
          device: _phone,
          routes: [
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
          ],
        );
        final l = lookupL(_en);

        await tester.tap(find.text('start-trip'));
        await tester.pumpAndSettle();
        expect(find.byType(JourneyDetailScreen), findsOneWidget);
        expect(find.text(l.tripToCollectTitle(1)), findsOneWidget);

        // The way to the code stays on screen wherever the page is scrolled.
        final action = find.widgetWithText(
          AppButton,
          l.tripWithPerson('Sarah'),
        );
        await tester.drag(_verticalScroll.first, const Offset(0, -200));
        await tester.pumpAndSettle();
        final offsetBefore = tester
            .state<ScrollableState>(_verticalScroll.first)
            .position
            .pixels;
        expect(offsetBefore, greaterThan(0));

        await tester.tap(action);
        await tester.pumpAndSettle();
        await _saySame(tester);
        await tester.enterText(find.byType(TextField), 'ABCD1234');
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(AppButton, l.pickupConfirmAction));
        await tester.pumpAndSettle();
        expect(find.byType(PickupScreen), findsOneWidget);
        final journeyCalls = backend.to('GET', '/api/journeys/501').length;
        final dealsCalls = backend.to('GET', '/api/deals').length;

        await tester.tap(
          find.widgetWithText(AppButton, l.handoverBackToTripAction),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PickupScreen), findsNothing);
        expect(find.byType(JourneyDetailScreen), findsOneWidget);
        expect(
          find.byType(JourneyDetailScreen, skipOffstage: false),
          findsOneWidget,
        );
        expect(
          backend.to('GET', '/api/journeys/501').length,
          greaterThan(journeyCalls),
        );
        expect(backend.to('GET', '/api/deals').length, greaterThan(dealsCalls));
        expect(
          tester.state<ScrollableState>(_verticalScroll.first).position.pixels,
          closeTo(offsetBefore, 0.5),
        );
        await tester.drag(_verticalScroll.first, const Offset(0, 3000));
        await tester.pumpAndSettle();
        expect(find.text(l.tripYouHaveTitle(1)), findsOneWidget);
        expect(find.text(l.tripToCollectTitle(1)), findsNothing);
      },
    );
  });

  group('360 x 760, 1.3x text, English and Arabic', () {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets('handover screens fit in ${locale.languageCode}', (
        tester,
      ) async {
        final l = lookupL(locale);
        final rtl = locale.languageCode == 'ar';

        await _pump(
          tester,
          const PickupScreen(dealId: 7),
          _baseBackend(
            _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
          ),
          locale: locale,
          device: _large,
        );
        expect(
          Directionality.of(tester.element(find.byType(PickupScreen))),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.pickupShowTo('Karim')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());

        await _pump(
          tester,
          const PickupScreen(dealId: 7),
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
            problemKinds: const ['pickup_refused'],
          ),
          locale: locale,
          device: _large,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());

        await _pump(
          tester,
          const DeliveryScreen(dealId: 7),
          _baseBackend(
            _deal(
              sender: false,
              status: 'delivery_ready',
              pickupConfirmed: true,
              canSubmitDelivery: true,
            ),
            problemKinds: const ['recipient_unavailable'],
          ),
          locale: locale,
          device: _large,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());

        final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
        await _pump(
          tester,
          const DeliveryScreen(dealId: 7),
          _baseBackend(
            _deal(
              sender: false,
              status: 'protection_window',
              pickupConfirmed: true,
              deliveryConfirmed: true,
              protectionEndsAt: endsAt.toIso8601String(),
              canRate: true,
            ),
          ),
          locale: locale,
          device: _large,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('screenshots', () {
    testWidgets('pickup and delivery handover screens', (tester) async {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        final boundary = GlobalKey();
        await _pump(
          tester,
          const PickupScreen(dealId: 7),
          _baseBackend(
            _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
            problemKinds: const ['pickup_refused', 'parcel_damaged'],
          ),
          locale: locale,
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(
          tester,
          boundary,
          'pickup-traveler-${locale.languageCode}',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }

      final senderBoundary = GlobalKey();
      await _pump(
        tester,
        const PickupScreen(dealId: 7),
        _baseBackend(
          _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
        ),
        device: _phone,
        captureBoundary: senderBoundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, senderBoundary, 'pickup-sender-en');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final collectedBoundary = GlobalKey();
      final availableAt = DateTime.now().toUtc().add(
        const Duration(minutes: 30),
      );
      await _pump(
        tester,
        const PickupScreen(dealId: 7),
        _baseBackend(
          _deal(
            sender: false,
            status: 'picked_up',
            pickupConfirmed: true,
            deliveryCodeAvailableAt: availableAt.toIso8601String(),
          ),
        ),
        device: _phone,
        captureBoundary: collectedBoundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, collectedBoundary, 'collected-en');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final deliveryBoundary = GlobalKey();
      await _pump(
        tester,
        const DeliveryScreen(dealId: 7),
        _baseBackend(
          _deal(
            sender: false,
            status: 'delivery_ready',
            pickupConfirmed: true,
            canSubmitDelivery: true,
          ),
          problemKinds: const ['recipient_unavailable'],
        ),
        locale: const Locale('ar'),
        device: _phone,
        captureBoundary: deliveryBoundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(
        tester,
        deliveryBoundary,
        'delivery-code-traveler-ar',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final deliveredBoundary = GlobalKey();
      final endsAt = DateTime.now().toUtc().add(const Duration(hours: 47));
      await _pump(
        tester,
        const DeliveryScreen(dealId: 7),
        _baseBackend(
          _deal(
            sender: false,
            status: 'protection_window',
            pickupConfirmed: true,
            deliveryConfirmed: true,
            protectionEndsAt: endsAt.toIso8601String(),
            canRate: true,
          ),
        ),
        device: _phone,
        captureBoundary: deliveredBoundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, deliveredBoundary, 'delivered-en');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  group('the code page with the keyboard open', () {
    loadAppFonts();

    for (final locale in L.supportedLocales) {
      for (final (size, keyboard) in const [
        (Size(360, 804), 330.0),
        (Size(360, 640), 260.0),
      ]) {
        for (final delivery in [true, false]) {
          final name =
              '${delivery ? 'delivery' : 'pickup'} ${locale.languageCode} '
              '${size.height.toInt()}';
          testWidgets('$name keeps its title and every box in view', (
            tester,
          ) async {
            final boundary = GlobalKey();
            await pumpDiscovery(
              tester,
              delivery
                  ? const DeliveryScreen(dealId: 7)
                  : const PickupScreen(dealId: 7),
              _baseBackend(
                _deal(
                  sender: false,
                  status: delivery ? 'delivery_ready' : 'pickup_ready',
                  pickupConfirmed: delivery,
                  canSubmitDelivery: delivery,
                  canSubmitPickup: !delivery,
                ),
              ),
              locale: locale,
              device: DeviceProfile(
                name: name,
                size: size,
                viewPadding: const EdgeInsets.only(top: 34),
              ),
              keyboardInset: keyboard,
              captureBoundary: boundary,
            );
            final l = lookupL(locale);
            if (!delivery) {
              await tester.tap(find.text(l.collectYes));
              await tester.pumpAndSettle();
            }
            await tester.showKeyboard(find.byType(TextField));
            await tester.pumpAndSettle();
            await saveUxScreenshot(tester, boundary, 'code_$name');

            final title = tester.renderObject<RenderParagraph>(
              find
                  .descendant(
                    of: find.byType(AppTopBar),
                    matching: find.byType(RichText),
                  )
                  .first,
            );
            expect(title.didExceedMaxLines, isFalse);
            final tiles = tester.getRect(find.byType(CodeTiles));
            expect(
              tiles.top,
              greaterThanOrEqualTo(
                tester.getRect(find.byType(AppTopBar)).bottom,
              ),
            );
            expect(
              tiles.bottom,
              lessThanOrEqualTo(tester.getRect(find.byType(AppFooterBar)).top),
            );
          });
        }
      }
    }
  });
}

/// Pickup and delivery-code handover screens for both sides.
List<UxMatrixScreen> uxHandoverMatrixScreens() => [
  UxMatrixScreen(
    name: 'Pickup sender',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const PickupScreen(dealId: 7),
        _baseBackend(
          _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.pickupSenderReveal),
  ),
  UxMatrixScreen(
    name: 'Pickup traveler',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const PickupScreen(dealId: 7),
        _baseBackend(
          _deal(sender: false, status: 'pickup_ready', canSubmitPickup: true),
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.collectYes),
  ),
  UxMatrixScreen(
    name: 'Delivery-code sender',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const DeliveryScreen(dealId: 7),
        _baseBackend(
          _deal(
            sender: true,
            status: 'delivery_ready',
            pickupConfirmed: true,
            pickupConfirmedAt: '2026-12-17T10:00:00Z',
            canRevealDelivery: true,
          ),
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.deliveryCodeReveal),
  ),
  UxMatrixScreen(
    name: 'Delivery-code traveler',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const DeliveryScreen(dealId: 7),
        _baseBackend(
          _deal(
            sender: false,
            status: 'delivery_ready',
            pickupConfirmed: true,
            pickupConfirmedAt: '2026-12-17T10:00:00Z',
            canSubmitDelivery: true,
          ),
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.codeMoreToType(8)),
  ),
];

/// The traveler looks at the parcel first; the code comes after.
Future<void> _saySame(WidgetTester tester) async {
  await tester.tap(
    find.text(L.of(tester.element(find.byType(PickupScreen))).collectYes),
  );
  await tester.pumpAndSettle();
}
