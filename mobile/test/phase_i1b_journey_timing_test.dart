/// Phase I1B: Route Visibility & Delivery Lifecycle Mobile UX tests.
///
/// Asserts on:
/// - Route timeline: ordered stops, FLIGHT/DRIVE modes, snapshot basis.
/// - Activity query filtering: active vs completed lists query backend activity endpoints.
/// - Payout floor presentation and explanation.
/// - Localization in EN, FR, AR with RTL layout and zero overflow.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _senderId = 42;
const _travelerId = 99;

class _FixedSession extends SessionController {
  _FixedSession(this._account);
  final Account _account;

  @override
  SessionState build() => SessionSignedIn(_account, sid: 'sid-a');
}

Account _accountFor(int id) => Account.fromJson({
  ...meFixture(),
  'id': id,
  'email': id == _senderId ? 'sender@example.com' : 'traveler@example.com',
  'full_name': id == _senderId ? 'Amina Sender' : 'Yacine Traveler',
});

ProviderContainer _containerForAccount(FakeBackend backend, Account account) {
  final store = FakeTokenStore();
  return ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(store),
      sessionCoreProvider.overrideWithValue(backend.session),
      fakeApiClient(backend),
      sessionProvider.overrideWith(() => _FixedSession(account)),
    ],
  );
}

Map<String, dynamic> _i1bDeal({
  int id = 7,
  int senderId = _senderId,
  int travelerId = _travelerId,
  String status = 'in_transit',
  String activityState = 'active',
  DateTime? fundedScheduledArrivalAt,
  DateTime? deliveryConfirmedAt,
  Map<String, dynamic>? route,
  Map<String, dynamic>? payoutFloor,
  bool delivered = false,
  bool inBuffer = false,
  bool canRevealDelivery = false,
  bool canSubmitDelivery = false,
}) {
  final scheduledStr =
      (fundedScheduledArrivalAt ?? DateTime.parse('2026-09-10T14:00:00Z'))
          .toUtc()
          .toIso8601String();
  final deliveryConfirmedStr = deliveryConfirmedAt?.toUtc().toIso8601String();

  return {
    'id': id,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'status': status,
    'activity_state': activityState,
    'funded_scheduled_arrival_floor_at': scheduledStr,
    'pickup_confirmed_at': '2026-09-06T09:00:00Z',
    'delivery_confirmed_at': deliveryConfirmedStr,
    'created_at': '2026-09-05T10:00:00Z',
    'funded_at': '2026-09-05T11:00:00Z',
    'route':
        route ??
        {
          'basis': 'funded_snapshot',
          'journey_id': 12,
          'legs': [
            {
              'leg_id': 101,
              'position': 0,
              'mode': 'FLIGHT',
              'depart_at': '2026-09-06T08:00:00Z',
              'arrive_at': '2026-09-06T10:30:00Z',
              'carries_parcel': true,
              'origin': {
                'kind': 'journey_leg_endpoint',
                'id': 1,
                'name': 'Paris Charles de Gaulle',
                'display_label': 'Paris (CDG)',
                'iata_code': 'CDG',
                'place_type': 'airport',
                'country_code': 'FR',
                'parent_name': 'Paris',
                'time_zone': 'Europe/Paris',
              },
              'destination': {
                'kind': 'journey_leg_endpoint',
                'id': 2,
                'name': 'Houari Boumediene Airport',
                'display_label': 'Algiers (ALG)',
                'iata_code': 'ALG',
                'place_type': 'airport',
                'country_code': 'DZ',
                'parent_name': 'Algiers',
                'time_zone': 'Africa/Algiers',
              },
            },
            {
              'leg_id': 102,
              'position': 1,
              'mode': 'DRIVE',
              'depart_at': '2026-09-06T12:00:00Z',
              'arrive_at': '2026-09-06T16:00:00Z',
              'carries_parcel': true,
              'origin': {
                'kind': 'journey_leg_endpoint',
                'id': 2,
                'name': 'Algiers Central',
                'display_label': 'Algiers',
                'place_type': 'city',
                'country_code': 'DZ',
                'parent_name': 'Algiers',
                'time_zone': 'Africa/Algiers',
              },
              'destination': {
                'kind': 'journey_leg_endpoint',
                'id': 3,
                'name': 'Oran Central',
                'display_label': 'Oran',
                'place_type': 'city',
                'country_code': 'DZ',
                'parent_name': 'Algeria',
                'time_zone': 'Africa/Algiers',
              },
            },
          ],
        },
    'protection_ends_at': delivered ? '2026-09-08T10:00:00Z' : null,
    'protection': {
      'protection_ends_at': delivered ? '2026-09-08T10:00:00Z' : null,
      'delivery_confirmed_at': deliveryConfirmedStr,
      'payout_floor':
          payoutFloor ??
          {
            'protection_ends_at': delivered ? '2026-09-08T10:00:00Z' : null,
            'funded_scheduled_arrival_floor_at': scheduledStr,
            'payout_eligible_from': scheduledStr,
            'basis': 'schedule_floor',
            'gate_open': false,
            'server_time': '2026-09-06T12:00:00Z',
          },
      'payout': {
        'status': 'pending',
        'method': 'manual',
        'amount_eur_cents': 3500,
        'eligible_at': scheduledStr,
      },
    },
    'handover': {
      'deal_status': status,
      'pickup_confirmed_at': '2026-09-06T09:00:00Z',
      'delivery_code_available_at': '2026-09-06T09:30:00Z',
      'delivery_code_released_at': inBuffer ? null : '2026-09-06T09:30:00Z',
      'delivery_confirmed_at': deliveryConfirmedStr,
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
    },
    'terms': {
      'currency': 'EUR',
      'traveler_reward_minor': 3500,
      'platform_fee_minor': 500,
      'sender_total_minor': 4000,
      'traveler_total_minor': 3500,
      'sender_total_with_boost_minor': 4000,
      'commission_rate_bps': 1250,
      'is_legacy': false,
    },
    'recipient': {
      'full_name': 'Karim Hadj',
      'phone': '+213555999888',
      'email': 'karim@example.com',
      'recorded': true,
      'updated_at': '2026-09-05T10:00:00Z',
    },
  };
}

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  group('Phase I1B — Route Visibility', () {
    test('a route endpoint keeps the clock of its own city', () {
      final route = DealRoute.fromJson(
        _i1bDeal()['route']! as Map<String, dynamic>,
      );
      expect(route.legs.first.origin?.timeZone, 'Europe/Paris');
      expect(route.legs.first.destination?.timeZone, 'Africa/Algiers');
      expect(route.legs.last.destination?.timeZone, 'Africa/Algiers');
    });

    testWidgets(
      'Route timeline displays ordered stops, modes, and snapshot basis',
      (tester) async {
        final backend = FakeBackend();
        backend.handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(200, _i1bDeal(id: 7)),
        );

        final container = _containerForAccount(backend, _accountFor(_senderId));

        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          container: container,
        );
        await tester.pumpAndSettle();

        // Route title and snapshot badge
        expect(find.text('Route'), findsWidgets);
        expect(find.text('Frozen at booking'), findsOneWidget);

        // Stops
        expect(find.text('Paris (CDG)'), findsOneWidget);
        expect(find.text('Algiers (ALG)'), findsOneWidget);
        expect(find.text('Oran'), findsWidgets);

        // Mode labels
        expect(find.textContaining('Flight'), findsOneWidget);
        expect(find.textContaining('Drive'), findsOneWidget);

        // Times are read on the clock of the city they happen in: 08:00 UTC
        // departs Paris at 10:00, and lands in Algiers at 11:30.
        expect(find.text('Sep 6, 10:00'), findsOneWidget);
        expect(find.text('Sep 6, 11:30'), findsOneWidget);
      },
    );
  });

  group('Phase I1B — Activity Lists & Backend Queries', () {
    test('DealRepository list passes activity parameter to backend', () async {
      final backend = FakeBackend();
      backend.handle('GET', '/api/deals', (request) {
        final activity = request.query['activity'];
        if (activity == 'active') {
          return FakeResponse(200, {
            'count': 1,
            'next': null,
            'previous': null,
            'results': [
              _i1bDeal(id: 7, status: 'in_transit', activityState: 'active'),
            ],
          });
        } else if (activity == 'completed') {
          return FakeResponse(200, {
            'count': 1,
            'next': null,
            'previous': null,
            'results': [
              _i1bDeal(
                id: 8,
                status: 'completed',
                activityState: 'completed',
                delivered: true,
              ),
            ],
          });
        }
        return const FakeResponse(400, {'detail': 'Invalid query'});
      });

      final container = _containerForAccount(backend, _accountFor(_senderId));
      final repo = container.read(dealRepositoryProvider);

      // Query active deals via repository
      final activeList = await repo.list(activity: ActivityState.active);
      expect(activeList.length, 1);
      expect(activeList.first.id, 7);
      expect(activeList.first.activityState, ActivityState.active);

      // Query history deals via repository
      final historyList = await repo.list(activity: ActivityState.completed);
      expect(historyList.length, 1);
      expect(historyList.first.id, 8);
      expect(historyList.first.activityState, ActivityState.completed);

      // Verify queries sent with exact wire values
      final queries = backend.requests
          .where((r) => r.path == '/api/deals')
          .map((r) => r.query['activity'])
          .toList();
      expect(queries, containsAll(['active', 'completed']));
    });
  });

  group('Phase I1B — Payout Floor Presentation', () {
    testWidgets(
      'Protection section displays scheduled arrival floor and payout floor explanation',
      (tester) async {
        final backend = FakeBackend();
        backend.handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _i1bDeal(
              id: 7,
              fundedScheduledArrivalAt: DateTime.parse('2026-09-10T14:00:00Z'),
              delivered: true,
            ),
          ),
        );

        final container = _containerForAccount(
          backend,
          _accountFor(_travelerId),
        );

        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          container: container,
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(DealDetailsScreen)));
        final moneyHeader = find.text(l.dealMoneySection);
        await tester.scrollUntilVisible(
          moneyHeader,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(moneyHeader);
        await tester.pumpAndSettle();

        final explanationFinder = find.text(
          'Arriving early does not make the payout available earlier than the protected payout date for this delivery.',
        );
        await tester.scrollUntilVisible(explanationFinder, 200);

        // Payout floor explanation notice
        expect(explanationFinder, findsOneWidget);
        expect(
          find.textContaining('Scheduled arrival for this delivery:'),
          findsOneWidget,
        );
        expect(find.textContaining('Payout eligible from:'), findsOneWidget);
      },
    );
  });

  group('Phase I1B — Localization & Arabic RTL', () {
    for (final locale in [
      const Locale('en'),
      const Locale('fr'),
      const Locale('ar'),
    ]) {
      testWidgets(
        '${locale.languageCode}: DealDetailsScreen renders route and payout floor without overflow',
        (tester) async {
          final backend = FakeBackend();
          backend.handle(
            'GET',
            '/api/deals/7',
            (_) => FakeResponse(200, _i1bDeal(id: 7, delivered: true)),
          );

          final container = _containerForAccount(
            backend,
            _accountFor(_senderId),
          );

          await pumpApp(
            tester,
            const DealDetailsScreen(dealId: 7),
            locale: locale,
            container: container,
            device: DeviceProfile.iphone,
          );
          await tester.pumpAndSettle();

          // Check for any Flutter error or overflow
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
