/// Phase 8F-F5: post-pickup and protection states follow the server handover
/// permissions without exposing a premature delivery action.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/features/common/parcel_photo.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/deals/pickup_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _viewerId = 42;

Map<String, dynamic> _deal({
  required bool viewerIsSender,
  required String status,
  required bool inBuffer,
  bool canRevealDelivery = false,
  bool canSubmitDelivery = false,
  bool delivered = false,
  bool completed = false,
}) {
  final availableAt = DateTime.now()
      .add(const Duration(minutes: 24))
      .toUtc()
      .toIso8601String();
  final deliveredAt = delivered ? '2026-09-06T10:00:00Z' : null;
  final payload = dealFixture(
    status: status,
    pickupConfirmedAt: '2026-09-06T09:00:00Z',
    recipient: viewerIsSender ? recipientFixture() : null,
  );
  payload
    ..['sender_id'] = viewerIsSender ? _viewerId : 99
    ..['traveler_id'] = viewerIsSender ? 99 : _viewerId
    ..['delivery_code_available_at'] = availableAt
    ..['delivery_code_released_at'] = inBuffer ? null : '2026-09-06T09:30:00Z'
    ..['delivery_confirmed_at'] = deliveredAt
    ..['protection_ends_at'] = delivered
        ? DateTime.now()
              .add(Duration(hours: completed ? -1 : 47))
              .toUtc()
              .toIso8601String()
        : null
    ..['completed_at'] = completed ? '2026-09-08T10:00:00Z' : null
    ..['handover'] = {
      'deal_status': status,
      'pickup_confirmed_at': '2026-09-06T09:00:00Z',
      'delivery_code_available_at': availableAt,
      'delivery_code_released_at': inBuffer ? null : '2026-09-06T09:30:00Z',
      'delivery_confirmed_at': deliveredAt,
      'in_delivery_code_buffer': inBuffer,
      'pickup': {'exists': false, 'status': 'used'},
      'delivery': {
        'exists': !delivered,
        'status': delivered ? 'used' : (inBuffer ? 'buffered' : 'active'),
      },
      'can_reveal_pickup_code': false,
      'can_reveal_delivery_code': canRevealDelivery,
      'traveler_can_view_delivery_code': false,
      'can_submit_pickup_code': false,
      'can_submit_delivery_code': canSubmitDelivery,
    };
  if (delivered) {
    payload['protection'] = {
      'delivery_confirmed_at': deliveredAt,
      'protection_ends_at': payload['protection_ends_at'],
      'payout': {
        'status': completed ? 'paid' : 'pending',
        'method': 'manual',
        'amount_eur_cents': 3000,
        'eligible_at': payload['protection_ends_at'],
        'paid_at': completed ? '2026-09-08T10:00:00Z' : null,
      },
    };
  }
  return payload;
}

Future<void> _emitAvailability(
  WidgetTester tester,
  ProviderContainer container,
) async {
  final live = container.read(liveUpdatesProvider)..bindAccount(_viewerId);
  live.ingest({
    'type': 'handover.delivery_code_available',
    'event_id': 'f5-code-ready',
    'deal_id': 7,
  }, source: LiveEventSource.websocket);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _pickupDeal({
  required bool viewerIsSender,
  required bool recipientRecorded,
  String status = 'funded',
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
}) {
  final payload = dealFixture(
    status: status,
    recipient: recipientRecorded
        ? (viewerIsSender ? recipientFixture() : {'recorded': true})
        : null,
  );
  payload['sender_id'] = viewerIsSender ? _viewerId : 99;
  payload['traveler_id'] = viewerIsSender ? 99 : _viewerId;
  payload['handover'] = {
    'deal_status': status,
    'pickup': {'exists': true, 'status': 'active', 'rotation': 1},
    'delivery': {'exists': false, 'status': 'unknown'},
    'can_reveal_pickup_code': canRevealPickup,
    'can_reveal_delivery_code': false,
    'traveler_can_view_delivery_code': false,
    'can_submit_pickup_code': canSubmitPickup,
    'can_submit_delivery_code': false,
    'in_delivery_code_buffer': false,
  };
  return payload;
}

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

void main() {
  for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
    testWidgets('${locale.languageCode}: safety wait has no delivery action', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _deal(viewerIsSender: true, status: 'picked_up', inBuffer: true),
          ),
        );

      await pumpApp(
        tester,
        const DealScreen(dealId: 7),
        locale: locale,
        device: locale.languageCode == 'fr'
            ? DeviceProfile.largeText
            : DeviceProfile.smallAndroid,
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DealScreen)));

      expect(find.byIcon(Icons.lock_clock_outlined), findsOneWidget);
      expect(find.text(l.wayCodeAtDelivery), findsNothing);
      expect(find.text(l.dealActionDelivery), findsNothing);
      expect(tester.takeException(), isNull);
      if (locale.languageCode == 'ar') {
        expect(
          Directionality.of(tester.element(find.byType(DealScreen))),
          TextDirection.rtl,
        );
      }
    });
  }

  testWidgets(
    'traveler receives delivery action only after live authorization',
    (tester) async {
      var available = false;
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _deal(
              viewerIsSender: false,
              status: available ? 'delivery_ready' : 'picked_up',
              inBuffer: !available,
              canSubmitDelivery: available,
            ),
          ),
        );
      final container = containerFor(backend);

      await pumpApp(
        tester,
        const DeliveryScreen(dealId: 7),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DeliveryScreen)));
      expect(find.text(l.deliverySafetyWaitingTravelerBody), findsOneWidget);
      expect(find.byType(CodeEntryField), findsNothing);
      expect(find.text(l.deliveryCodeTravelerNever), findsOneWidget);
      expect(find.text(l.deliverySenderTitle), findsNothing);
      expect(find.text(l.deliverySenderExplainer), findsNothing);
      expect(find.text(l.deliveryCodeSenderWarning), findsNothing);

      available = true;
      await _emitAvailability(tester, container);

      expect(find.byType(CodeEntryField), findsOneWidget);
      expect(find.text(l.deliverySafetyWaitingTravelerBody), findsNothing);
      expect(find.text(l.deliveryKeepParcelTitle), findsOneWidget);
      expect(find.text(l.deliverySenderExplainer), findsNothing);
      expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));
    },
  );

  testWidgets(
    'a recipient conflict after pickup points the sender to support',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _deal(
              viewerIsSender: true,
              status: 'delivery_ready',
              inBuffer: false,
              canRevealDelivery: true,
            ),
          ),
        )
        ..on(
          'GET',
          '/api/support',
          const FakeResponse(200, {'email': 'help@example.com'}),
        )
        ..on(
          'GET',
          '/api/deals/7/handover/delivery-code',
          const FakeResponse(409, {'code': 'recipient_email_unavailable'}),
        );

      await pumpApp(
        tester,
        const DeliveryScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DeliveryScreen)));
      await tester.ensureVisible(find.text(l.deliveryCodeReveal));
      await tester.tap(find.text(l.deliveryCodeReveal));
      await tester.pumpAndSettle();
      expect(find.text(l.recipientEmailConflictAfterPickup), findsOneWidget);
      expect(find.text(l.recipientEmailUnavailable), findsNothing);
      expect(find.text(l.actionContactSupport), findsOneWidget);
      expect(find.text(l.deliveryCodeReveal), findsNothing);
    },
  );

  testWidgets('delivery confirmation shows protection and no obsolete CTA', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(
          200,
          _deal(
            viewerIsSender: false,
            status: 'protection_window',
            inBuffer: false,
            delivered: true,
          ),
        ),
      );

    await pumpApp(
      tester,
      const DeliveryScreen(dealId: 7),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DeliveryScreen)));

    expect(find.text(l.arrivedWellDone('Amina')), findsOneWidget);
    expect(find.textContaining('48 hours of protection'), findsOneWidget);
    expect(find.text(l.deliveryConfirmAction), findsNothing);
    expect(find.textContaining('fcm-token'), findsNothing);
  });

  testWidgets('completed deal leaves no handover action behind', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(
          200,
          _deal(
            viewerIsSender: true,
            status: 'completed',
            inBuffer: false,
            delivered: true,
            completed: true,
          ),
        ),
      );

    await pumpApp(
      tester,
      const DealScreen(dealId: 7),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DealScreen)));

    expect(find.text(l.arrivedTitle), findsOneWidget);
    expect(find.text(l.dealActionDelivery), findsNothing);
    expect(find.byIcon(Icons.lock_clock_outlined), findsNothing);
  });

  testWidgets('sender deal screen asks for the recipient before the code', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(
          200,
          _pickupDeal(
            viewerIsSender: true,
            recipientRecorded: false,
            status: 'funded',
          ),
        ),
      );

    await pumpApp(
      tester,
      const DealScreen(dealId: 7),
      container: containerFor(backend),
      device: _tall,
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DealScreen)));

    expect(find.text(l.recipientRequiredBody), findsOneWidget);
    expect(find.text(l.dealActionRecipient), findsWidgets);
    expect(find.text(l.dealActionPickup), findsNothing);
    expect(find.text(l.pickupAwaitingSenderBody), findsNothing);
  });

  testWidgets(
    'traveler deal screen explains the missing recipient in their words',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _pickupDeal(
              viewerIsSender: false,
              recipientRecorded: false,
              status: 'funded',
            ),
          ),
        );

      await pumpApp(
        tester,
        const DealScreen(dealId: 7),
        container: containerFor(backend),
        device: _tall,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DealScreen)));

      expect(find.text(l.recipientRequiredTravelerBody), findsOneWidget);
      expect(find.text(l.pickupAwaitingSenderBody), findsNothing);
      expect(find.text(l.dealActionRecipient), findsNothing);
    },
  );

  testWidgets('sender pickup screen sends them to add the recipient first', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(
          200,
          _pickupDeal(
            viewerIsSender: true,
            recipientRecorded: false,
            status: 'funded',
          ),
        ),
      );

    await pumpApp(
      tester,
      const PickupScreen(dealId: 7),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(PickupScreen)));

    expect(find.text(l.recipientRequiredBody), findsOneWidget);
    expect(find.text(l.dealActionRecipient), findsOneWidget);
    expect(find.text(l.pickupSenderReveal), findsNothing);
  });

  testWidgets(
    'traveler pickup screen waits for the sender to add the recipient',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _pickupDeal(
              viewerIsSender: false,
              recipientRecorded: false,
              status: 'funded',
            ),
          ),
        );

      await pumpApp(
        tester,
        const PickupScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(PickupScreen)));

      expect(find.text(l.recipientRequiredTravelerBody), findsOneWidget);
      expect(find.text(l.pickupAwaitingTravelerBody), findsNothing);
    },
  );

  testWidgets(
    'traveler pickup screen can enter the code once recipient exists',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _pickupDeal(
              viewerIsSender: false,
              recipientRecorded: true,
              status: 'pickup_ready',
              canSubmitPickup: true,
            ),
          ),
        );

      await pumpApp(
        tester,
        const PickupScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(PickupScreen)));

      await tester.tap(find.text(l.collectYes));
      await tester.pumpAndSettle();
      expect(find.byType(CodeEntryField), findsOneWidget);
      expect(find.text(l.recipientRequiredTravelerBody), findsNothing);
    },
  );

  testWidgets('the traveler compares the parcel with the sender’s item photo '
      'before the code', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(200, {
          ..._pickupDeal(
            viewerIsSender: false,
            recipientRecorded: true,
            status: 'pickup_ready',
            canSubmitPickup: true,
          ),
          'delivery_request_id': 12,
        }),
      )
      ..on(
        'GET',
        '/api/parcels/12',
        FakeResponse(200, {
          ...ownRequestFixture(12),
          'item_photo_media_id': 501,
          // A later attachment is never the picture to compare with.
          'media': [
            {'id': 501, 'content_type': 'image/jpeg', 'purpose': 'item_photo'},
            {'id': 502, 'content_type': 'image/jpeg', 'purpose': 'attachment'},
          ],
        }),
      )
      ..on(
        'GET',
        '/api/parcels/12/media/501/url',
        const FakeResponse(200, {'url': 'https://storage.invalid/item.jpg'}),
      );
    await pumpApp(
      tester,
      const PickupScreen(dealId: 7),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(PickupScreen)));

    expect(find.text(l.collectTitle), findsOneWidget);
    expect(find.byType(ParcelPhotoHead), findsOneWidget);
    expect(find.text(l.collectPhotoProtects), findsOneWidget);
    expect(backend.to('GET', '/api/parcels/12/media/501/url'), hasLength(1));
    expect(backend.to('GET', '/api/parcels/12/media/502/url'), isEmpty);
    expect(find.byTooltip(l.dealHavingProblem), findsOneWidget);

    await tester.tap(find.text(l.collectYes));
    await tester.pumpAndSettle();
    expect(find.byType(CodeEntryField), findsOneWidget);
  });

  testWidgets(
    'sender reveal refused until the recipient exists uses the clear reason',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _pickupDeal(
              viewerIsSender: true,
              recipientRecorded: false,
              status: 'funded',
              canRevealPickup: true,
            ),
          ),
        )
        ..on(
          'GET',
          '/api/deals/7/handover/pickup-code',
          const FakeResponse(409, {
            'code': 'recipient_required',
            'detail': 'Add the recipient to get your pickup code.',
          }),
        );

      await pumpApp(
        tester,
        const PickupScreen(dealId: 7),
        container: containerFor(backend),
        device: _tall,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(PickupScreen)));

      await tester.tap(find.text(l.pickupSenderReveal));
      await tester.pumpAndSettle();

      expect(find.text(l.recipientRequiredBody), findsOneWidget);
    },
  );

  testWidgets('Home needs-you asks the sender to add the recipient', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/deals',
        FakeResponse(200, {
          'count': 1,
          'next': null,
          'previous': null,
          'results': [
            {
              'id': 7,
              'match_id': 77,
              'delivery_request_id': 88,
              'sender_id': 42,
              'traveler_id': 99,
              'status': 'funded',
              'activity_state': 'active',
              'is_legacy': false,
              'leg_allocations': <Object>[],
              'created_at': '2026-12-16T10:00:00Z',
              'funded_at': '2026-12-16T10:05:00Z',
              'attention': {
                'can_reveal_pickup_code': false,
                'can_submit_pickup_code': false,
                'can_reveal_delivery_code': false,
                'can_submit_delivery_code': false,
                'can_rate': false,
              },
            },
          ],
        }),
      );

    await pumpDiscovery(tester, const HomeScreen(), backend, device: _tall);
    final l = lookupL(const Locale('en'));

    // Once on the parcel's card, once with its button under "Needs your
    // attention".
    expect(
      find.descendant(
        of: find.byType(HomeParcelTrip),
        matching: find.text(l.situationRecipientNeeded),
      ),
      findsOneWidget,
    );
    expect(find.text(l.situationRecipientNeeded), findsNWidgets(2));
    expect(find.text(l.nextActionAddRecipient), findsOneWidget);
    expect(find.text(l.nextActionShowPickupCode), findsNothing);
  });
}
