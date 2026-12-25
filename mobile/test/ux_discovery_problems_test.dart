/// UX redesign phase 4, part C: discovery, trip posting, problems and disputes.
///
/// The parcel header and card order on Find Travelers, the ask-sent state, the
/// browse card's pickup timing and "I can carry this" outcome, the publication
/// checklist and published screen, the one delivery help sheet for two viewer
/// stages, report confirmation with photo retry, and the dispute explanations
/// and case page. English and Arabic RTL at 360 x 760, text scale 1.3.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/transport_rules.dart' show LegMode;
import 'package:shiptrip/features/common/traveler_candidate_card.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/disputes/dispute_open_screen.dart';
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/features/problems/problem_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/journey_form_walk.dart';
import 'support/photo_rig.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _rtlPhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _tall = DeviceProfile(name: 'tall (360x2200)', size: Size(360, 2200));
const _en = Locale('en');
const _requestId = 5;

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

Map<String, dynamic> _summary() => {
  'id': _requestId,
  'title': 'Winter clothes',
  'category': 'clothing',
  'chosen_reward_eur_cents': 3000,
  'boost_eur_cents': 500,
  'total_offered_reward_eur_cents': 3500,
  'actual_weight_kg': 2.5,
  'chargeable_weight_kg': 2.5,
  'pickup_place': _place(1, 'Paris', 'FR'),
  'delivery_place': _place(2, 'Algiers', 'DZ'),
  'ready_window_start': '2026-12-20T08:00:00Z',
  'ready_window_end': '2026-12-20T12:00:00Z',
  'deadline_at': '2026-12-24T18:00:00Z',
};

Map<String, dynamic> _traveler(int journeyId, String name) => {
  'id': 200 + journeyId,
  'display_name': name,
  'identity_verified': true,
  'rating': {'state': 'rated', 'count': 12, 'average': 4.8},
  'completed_deliveries': 12,
  'photo': null,
};

Map<String, dynamic> _route() => {
  'stops': [
    {
      'place_id': 1,
      'label': 'Paris',
      'country_code': 'FR',
      'airport_iata': 'CDG',
    },
    {
      'place_id': 2,
      'label': 'Algiers',
      'country_code': 'DZ',
      'airport_iata': 'ALG',
    },
  ],
  'segments': [
    {'journey_leg_id': 101, 'mode': 'FLIGHT'},
  ],
  'continues_before': false,
  'continues_after': false,
};

Map<String, dynamic> _directCandidate({
  int journeyId = 101,
  String name = 'Karim',
  Map<String, dynamic>? negotiation,
}) => {
  'journey_id': journeyId,
  'traveler': _traveler(journeyId, name),
  'route': _route(),
  'route_fit': 'excellent',
  'timing_fit': 'comfortable',
  'differences': <String>[],
  'route_difference': null,
  'parcel_update': null,
  'departs_at': '2026-12-20T10:00:00Z',
  'arrives_at': '2026-12-20T14:00:00Z',
  'transfers': 0,
  'primary_mode': 'FLIGHT',
  'match_reasons': [
    {
      'code': 'picks_up_in',
      'params': {'place': 'Paris'},
    },
    {
      'code': 'has_room_for',
      'params': {'weight_kg': '2.5'},
    },
    {'code': 'identity_verified', 'params': <String, dynamic>{}},
  ],
  'caveats': <String>[],
  'proposal': {'journey_id': journeyId, 'start_leg_id': 1, 'end_leg_id': 1},
  'negotiation': negotiation,
  'actions': [
    {'code': 'view_journey', 'available': true},
    {'code': 'propose_offer', 'available': true},
  ],
};

Map<String, dynamic> _partialCandidate({int journeyId = 102}) => {
  'journey_id': journeyId,
  'traveler': _traveler(journeyId, 'Amina'),
  'route': _route(),
  'route_fit': 'good',
  'timing_fit': 'comfortable',
  'differences': ['delivery_city_differs'],
  'route_difference': {
    'pickup': null,
    'delivery': {'place': _place(77, 'Constantine', 'DZ'), 'distance_km': 95},
  },
  'parcel_update': {'delivery_place_id': 77},
  'departs_at': '2026-12-20T10:00:00Z',
  'arrives_at': '2026-12-20T14:00:00Z',
  'transfers': 0,
  'primary_mode': 'FLIGHT',
  'match_reasons': [
    {
      'code': 'has_room_for',
      'params': {'weight_kg': '2.5'},
    },
    {'code': 'identity_verified', 'params': <String, dynamic>{}},
  ],
  'caveats': <String>[],
  'proposal': null,
  'negotiation': null,
  'actions': [
    {'code': 'view_journey', 'available': true},
    {'code': 'propose_offer', 'available': false},
    {'code': 'update_parcel', 'available': true},
  ],
};

Map<String, dynamic> _findTravelersPage({
  List<Map<String, dynamic>>? results,
  int? total,
}) => {
  'state': 'results',
  'sort': 'best_match',
  'request_status': 'open',
  'request': _summary(),
  'page': {
    'limit': 10,
    'offset': 0,
    'total': total ?? results?.length ?? 1,
    'direct_total': 1,
    'has_more': false,
    'next_offset': null,
  },
  'results': results ?? [_directCandidate()],
};

FakeBackend _discoveryBackend({List<Map<String, dynamic>>? results}) =>
    discoveryBackend()..on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(200, _findTravelersPage(results: results)),
    );

Future<void> _openDiscovery(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
}) => pumpDiscovery(
  tester,
  const DiscoveryScreen(requestId: _requestId),
  backend,
  locale: locale,
  device: device,
  captureBoundary: captureBoundary,
);

// ---------------------------------------------------------------------------
// Trip publication fixtures
// ---------------------------------------------------------------------------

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

Map<String, dynamic> _legJson({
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
  bool autoPublish = false,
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
    'auto_publish': autoPublish,
    'published_at': status == 'active' ? '2026-12-01T08:00:00Z' : null,
    'start_place': jijel,
    'destination_place': paris,
    'start_location': null,
    'destination_location': null,
    'legs': [
      _legJson(
        id: 101,
        position: 0,
        mode: 'DRIVE',
        from: jijel,
        to: algiers,
        depart: '2027-03-01T08:00:00Z',
        arrive: '2027-03-01T10:00:00Z',
      ),
      _legJson(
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

FakeBackend _publishBackend({
  required bool verified,
  required Map<String, dynamic> created,
}) => FakeBackend()
  ..on(
    'GET',
    '/api/me',
    FakeResponse(200, {
      ...meFixture(),
      'is_kyc_verified': verified,
      'kyc_status': verified ? 'verified' : 'unverified',
    }),
  )
  ..on(
    'GET',
    '/api/geography/sea-crossings',
    const FakeResponse(200, {'enabled': false, 'crossings': <Object>[]}),
  )
  ..on('POST', '/api/journeys', FakeResponse(201, created))
  ..on('GET', '/api/journeys/7', FakeResponse(200, created))
  ..on('GET', '/api/parcels', const FakeResponse(200, <Object>[]));

Future<void> _saveJourney(
  WidgetTester tester,
  FakeBackend backend, {
  bool captureBoundary = false,
  GlobalKey? boundary,
  Locale locale = _en,
  DeviceProfile device = _phone,
}) async {
  final container = discoveryContainer(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    JourneyCreateScreen(
      debugDraft: _flightDraft(),
      debugNow: () => DateTime(2026, 9, 1),
    ),
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      ...discoveryMarkers(),
      marker(Routes.kyc, '/kyc'),
      marker(Routes.legProof, '/journeys/:id/legs/:legId/proof'),
    ],
    captureBoundary: boundary,
  );
  await tester.pumpAndSettle();
  final l = L.of(tester.element(find.byType(JourneyCreateScreen)));
  await journeyWalkTo(tester, l, 3);
  final more = find.text(l.routeCapacityMore);
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
  expect(find.text(l.routeParcelsLabel), findsOneWidget);
  await journeyNext(tester, l);
  await journeyOpenPickup(tester);
  await journeyAddNote(tester, l);
  expect(find.text(l.routeHandoverNoteLabel), findsWidgets);
  await journeySubmit(tester, l.actionSave);
  await journeyAddNote(tester, l);
  expect(find.text(l.journeyNotesLabel), findsOneWidget);
  if (locale.languageCode == 'en') {
    for (final label in [
      l.routeParcelsLabel,
      l.routeHandoverNoteLabel,
      l.journeyNotesLabel,
    ]) {
      expect(label.toLowerCase(), contains('optional'));
    }
  }
  await journeySubmit(tester, l.journeySaveDraft);
}

// ---------------------------------------------------------------------------
// Delivery help fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _problem(
  int id,
  String kind, {
  String status = 'open',
  bool mine = true,
  String note = '',
}) => {
  'id': id,
  'kind': kind,
  'status': status,
  'reporter_role': 'sender',
  'reported_by_me': mine,
  'note': note,
  'escalated': status == 'escalated',
  'created_at': '2026-12-02T10:30:00Z',
  'acknowledged_at': null,
  'closed_at': null,
};

Map<String, dynamic> _problems({
  required String role,
  bool canNoShow = false,
  List<String> kinds = const [],
  List<String> claimable = const [],
  List<String> photoKinds = const [],
  List<Map<String, dynamic>> results = const [],
}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': role,
  'no_show_kind': role == 'sender' ? 'traveler_no_show' : 'sender_unavailable',
  'can_report_no_show': canNoShow,
  'no_show_reason': canNoShow ? '' : 'pickup_time_not_reached',
  'no_show_available_at': '2026-12-02T10:00:00Z',
  'reportable_kinds': [
    if (canNoShow) role == 'sender' ? 'traveler_no_show' : 'sender_unavailable',
    ...kinds,
  ],
  'claimable_kinds': claimable,
  'photo_kinds': photoKinds,
  'results': results,
};

Map<String, dynamic> _deal({
  required bool sender,
  required String status,
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  List<String> availableActions = const [],
  Map<String, dynamic>? cancellation,
  String? publicProfileId,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  return {
    'id': 7,
    'match_id': 77,
    'delivery_request_id': 55,
    'journey_id': 9,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'status': status,
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'activity_state': 'active',
    'pickup_city': 'Paris',
    'delivery_city': 'Algiers',
    'pickup_confirmed_at': pickupConfirmedAt,
    'delivery_confirmed_at': deliveryConfirmedAt,
    'funded_at': '2026-12-17T09:00:00Z',
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': false,
    'available_actions': availableActions,
    'cancellation': ?cancellation,
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Karim' : 'Sarah',
      'photo': null,
      'public_profile_id': publicProfileId,
    },
    'parcel': {
      'title': 'Winter clothes',
      'category': 'clothing',
      'weight_kg': 2.5,
    },
    'recipient': sender
        ? {
            'full_name': 'Amina Recipient',
            'email': 'recipient@example.invalid',
            'phone': '+213555000111',
            'revision': 1,
            'updated_at': '2026-12-17T09:10:00Z',
          }
        : {'recorded': true},
    'handover': {
      'deal_status': status,
      'in_delivery_code_buffer': false,
      'pickup': {'exists': false, 'status': 'unknown'},
      'delivery': {'exists': false, 'status': 'unknown'},
      'can_reveal_pickup_code': false,
      'can_submit_pickup_code': false,
      'can_reveal_delivery_code': false,
      'can_submit_delivery_code': false,
      'traveler_can_view_delivery_code': false,
      'delivery_code_available_at': null,
      'pickup_confirmed_at': pickupConfirmedAt,
      'delivery_confirmed_at': deliveryConfirmedAt,
    },
  };
}

FakeBackend _dealBackend({
  required Map<String, dynamic> deal,
  required Map<String, dynamic> problems,
  String? supportEmail = 'help@example.test',
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on('GET', '/api/deals/7/problems', FakeResponse(200, problems))
  ..on(
    'GET',
    '/api/deals/7/schedule-change',
    const FakeResponse(200, {
      'deal_id': 7,
      'tracking_number': null,
      'change': null,
    }),
  )
  ..on('GET', '/api/support', FakeResponse(200, {'email': supportEmail}));

void main() {
  setUpAll(LocaleFormats.ensureInitialized);
  loadUxScreenshotFonts();

  group('Find travelers', () {
    testWidgets('names who can take it, then the card, then the others', (
      tester,
    ) async {
      final backend = _discoveryBackend(
        results: [_directCandidate(), _partialCandidate()],
      );
      await _openDiscovery(tester, backend);
      final l = L.of(tester.element(find.byType(DiscoveryScreen)));

      expect(find.text(l.findTravelersCanTakeIt('Karim')), findsOneWidget);
      expect(find.text(l.findTravelersAsk('Karim')), findsOneWidget);
      expect(
        find.text(l.findTravelersAsAsked('Paris → Algiers')),
        findsOneWidget,
      );

      // Card order: traveler, route and dates, room.
      final name = find.text('Karim');
      final from = find.descendant(
        of: find.byType(BestMatchCard),
        matching: find.text('Paris'),
      );
      final room = find.text(l.findTravelersRoomTitle);
      expect(name, findsOneWidget);
      expect(from, findsOneWidget);
      expect(room, findsOneWidget);
      expect(find.text(l.findTravelersYouNeed('2.5')), findsOneWidget);
      expect(
        find.textContaining(l.findTravelersRouteFitExcellent),
        findsNothing,
      );
      expect(
        tester.getTopLeft(from).dy,
        greaterThan(tester.getTopLeft(name).dy),
      );
      expect(
        tester.getTopLeft(room).dy,
        greaterThan(tester.getTopLeft(from).dy),
      );

      // A partial trip says what does not fit, without a route-fixed label.
      await tester.scrollUntilVisible(
        find.text('Amina'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(l.findTravelersToAnotherCity), findsOneWidget);
      expect(
        find.text(l.partialDeliveryMoves('Constantine', 95)),
        findsOneWidget,
      );
      expect(find.text('Route fixed'), findsNothing);
    });

    testWidgets('renders in English and Arabic RTL at 360 px and 1.3 text', (
      tester,
    ) async {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        final backend = _discoveryBackend(
          results: [_directCandidate(), _partialCandidate()],
        );
        await _openDiscovery(
          tester,
          backend,
          locale: locale,
          device: _rtlPhone,
        );
        final screen = find.byType(DiscoveryScreen);
        expect(tester.takeException(), isNull);
        expect(
          Directionality.of(tester.element(screen)),
          locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        final l = L.of(tester.element(screen));
        expect(find.text(l.findTravelersCanTakeIt('Karim')), findsOneWidget);
        expect(find.byIcon(Icons.verified_rounded), findsWidgets);
        expect(find.text(l.findTravelersYouNeed('2.5')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('asking a traveler shows who was asked and by when', (
      tester,
    ) async {
      var reads = 0;
      final backend = _discoveryBackend();
      backend.handle('GET', '/api/matches/find-travelers', (_) {
        reads++;
        return FakeResponse(
          200,
          _findTravelersPage(
            results: [
              reads == 1
                  ? _directCandidate()
                  : _directCandidate(
                      negotiation: {
                        'match_id': 77,
                        'state': 'offer_sent',
                        'amount_eur_cents': 3000,
                      },
                    ),
            ],
          ),
        );
      });
      backend.on(
        'POST',
        '/api/matches/propose',
        const FakeResponse(201, {
          'id': 51,
          'match': 77,
          'expires_at': '2026-12-20T18:00:00Z',
        }),
      );
      await pumpDiscovery(
        tester,
        const DiscoveryScreen(requestId: _requestId),
        backend,
        extraRoutes: [marker(Routes.negotiation, '/matches/:id')],
      );
      final l = L.of(tester.element(find.byType(DiscoveryScreen)));

      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.offerProposeTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.discoveryAskToCarry('Karim')));
      await tester.pumpAndSettle();

      final deadline = DateTime.parse('2026-12-20T18:00:00Z').toLocal();
      expect(
        find.text(
          l.findTravelersAskSent(
            'Karim',
            LocaleFormats.dateTime(_en, deadline),
          ),
        ),
        findsOneWidget,
      );
      expect(reads, greaterThanOrEqualTo(2));
      expect(find.text(l.findTravelersOfferSent('€30')), findsOneWidget);
      expect(find.textContaining('at negotiation'), findsNothing);
      final sent = backend.lastTo('POST', '/api/matches/propose')!;
      expect(sent.body, {
        'parcel_id': _requestId,
        'journey_id': 101,
        'start_leg_id': 1,
        'end_leg_id': 1,
        'note': '',
      });
    });
  });

  group('Browse parcels', () {
    testWidgets('card shows pickup timing and "I can carry this" outcome', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([
            requestCardFixture(
              31,
              title: 'Passport photos',
              from: 'Algiers',
              to: 'Paris',
            ),
          ]),
        )
        ..on('GET', '/api/journeys', FakeResponse(200, [liveJourneyFixture(3)]))
        ..on(
          'POST',
          '/api/discovery/requests/31/interest',
          const FakeResponse(201, {
            'request_id': 31,
            'journey_id': 3,
            'created': true,
            'differences': <String>[],
          }),
        );
      await pumpDiscovery(
        tester,
        const BrowseRequestsScreen(),
        backend,
        device: _phone,
      );
      final l = L.of(tester.element(find.byType(BrowseRequestsScreen)));
      final card = requestCardFixture(
        31,
        title: 'Passport photos',
        from: 'Algiers',
        to: 'Paris',
      );

      expect(find.text('Passport photos'), findsOneWidget);
      expect(find.text('Algiers'), findsWidgets);
      expect(find.text('Paris'), findsWidgets);
      expect(find.text('€25'), findsOneWidget);
      final start = DateTime.parse(
        card['ready_window_start'] as String,
      ).toLocal();
      final end = DateTime.parse(card['ready_window_end'] as String).toLocal();
      final deadline = DateTime.parse(card['deadline_at'] as String).toLocal();
      final by = LocaleFormats.dayMonth(_en, deadline);
      final range = LocaleFormats.range(_en, start, end);
      // What it is and by when; the pickup window is on the parcel's page, and
      // read out with the card.
      expect(find.text('Documents · ${l.browseByDay(by)}'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('${l.requestReadyWindow}: $range')),
        findsOneWidget,
      );

      await tester.tap(find.text('Passport photos'));
      await tester.pumpAndSettle();
      expect(find.textContaining(l.previewDeliverBy(by)), findsOneWidget);
      expect(
        find.textContaining(LocaleFormats.dayMonth(_en, start)),
        findsWidgets,
      );
      expect(find.textContaining(LocaleFormats.time(_en, start)), findsWidgets);
      await tester.tap(find.text(l.requestCarryAction));
      await tester.pumpAndSettle();
      expect(
        find.text('We let the sender know. They can ask you to carry it.'),
        findsOneWidget,
      );
    });
  });

  group('Trip posting', () {
    testWidgets('saved trip shows the checklist, open actions and Publish', (
      tester,
    ) async {
      final backend = _publishBackend(verified: false, created: _journeyJson());
      await _saveJourney(tester, backend);
      final l = L.of(tester.element(find.byType(JourneyCreateScreen)));

      expect(find.text(l.tripPublishChecklistTitle), findsOneWidget);
      expect(find.text(l.tripPublishTripDetails), findsOneWidget);
      expect(find.text(l.tripPublishIdentityCheck), findsOneWidget);
      expect(find.text(l.kycRequiredForJourney), findsOneWidget);
      expect(find.text(l.proofStatusMissing), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.kycStartAction), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.tripPublishTicketAction),
        findsOneWidget,
      );
      final publish = find.widgetWithText(AppButton, l.journeyPublish);
      expect(tester.widget<AppButton>(publish).onPressed, isNull);

      // Each open line opens its action.
      final ticket = find.text(l.tripPublishTicketAction);
      await tester.ensureVisible(ticket);
      await tester.pumpAndSettle();
      await tester.tap(ticket);
      await tester.pumpAndSettle();
      expect(find.textContaining('at leg-proof'), findsOneWidget);
      expect(find.textContaining('102'), findsOneWidget);
      backend.on(
        'GET',
        '/api/journeys/7',
        FakeResponse(200, _journeyJson(proofState: 'pending')),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(l.proofStatusPending), findsOneWidget);

      final identity = find.text(l.kycStartAction);
      await tester.ensureVisible(identity);
      await tester.pumpAndSettle();
      await tester.tap(identity);
      await tester.pumpAndSettle();
      expect(find.textContaining('at kyc'), findsOneWidget);
    });

    testWidgets('a new trip goes live by itself, and the traveler can choose '
        'to publish it later', (tester) async {
      final backend = _publishBackend(
        verified: false,
        created: _journeyJson(autoPublish: true),
      );
      backend.handle('POST', '/api/journeys/7/auto-publish', (request) {
        final enabled = (request.body as Map)['enabled'] == true;
        final answer = FakeResponse(200, _journeyJson(autoPublish: enabled));
        backend.on('GET', '/api/journeys/7', answer);
        return answer;
      });
      await _saveJourney(tester, backend);
      final l = L.of(tester.element(find.byType(JourneyCreateScreen)));
      final created = backend.lastTo('POST', '/api/journeys')!.body as Map;
      expect(created['auto_publish'], isTrue);

      final choice = find.byKey(const ValueKey('trip-auto-publish'));
      final publish = find.widgetWithText(AppButton, l.journeyPublish);
      expect(find.text(l.tripAutoPublishChecklistBody), findsOneWidget);
      expect(publish, findsNothing);
      await tester.scrollUntilVisible(
        choice,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(choice).value, isTrue);
      expect(find.text(l.tripAutoPublishOn), findsOneWidget);

      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(backend.lastTo('POST', '/api/journeys/7/auto-publish')!.body, {
        'enabled': false,
      });
      expect(tester.widget<SwitchListTile>(choice).value, isFalse);
      expect(find.text(l.tripAutoPublishOff), findsOneWidget);
      expect(find.text(l.tripPublishChecklistBody), findsOneWidget);
      expect(tester.widget<AppButton>(publish).onPressed, isNull);

      // A choice the server did not save is not shown as saved.
      backend.on(
        'POST',
        '/api/journeys/7/auto-publish',
        const FakeResponse(500, {'code': 'server_error'}),
      );
      await tester.scrollUntilVisible(
        choice,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(choice).value, isFalse);
      expect(publish, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the checklist becomes the published page when the last '
        'approval posts the trip', (tester) async {
      final backend = _publishBackend(
        verified: true,
        created: _journeyJson(proofState: 'pending', autoPublish: true),
      )..emptyDiscovery();
      await _saveJourney(tester, backend);
      final page = tester.element(find.byType(JourneyCreateScreen));
      final l = L.of(page);
      expect(find.text(l.tripAutoPublishChecklistBody), findsOneWidget);

      backend.on(
        'GET',
        '/api/journeys/7',
        FakeResponse(
          200,
          _journeyJson(
            status: 'active',
            proofState: 'approved',
            autoPublish: true,
          ),
        ),
      );
      ProviderScope.containerOf(page).invalidate(journeyDetailProvider(7));
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(l.tripPublishedTitle), findsWidgets);
      expect(find.widgetWithText(AppButton, l.tripFindParcels), findsOneWidget);
      expect(backend.to('POST', '/api/journeys/7/publish'), isEmpty);
    });

    testWidgets('every check approved and still not live: the traveler '
        'publishes it', (tester) async {
      await _saveJourney(
        tester,
        _publishBackend(
          verified: true,
          created: _journeyJson(proofState: 'approved', autoPublish: true),
        ),
      );
      final l = L.of(tester.element(find.byType(JourneyCreateScreen)));
      final publish = find.widgetWithText(AppButton, l.journeyPublish);
      expect(tester.widget<AppButton>(publish).onPressed, isNotNull);
      expect(find.text(l.tripPublishChecklistBody), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-auto-publish')), findsNothing);
    });

    testWidgets('published trip confirms and offers the next two places', (
      tester,
    ) async {
      final boundary = GlobalKey();
      final backend =
          _publishBackend(
              verified: true,
              created: _journeyJson(proofState: 'approved'),
            )
            ..emptyDiscovery()
            ..on(
              'POST',
              '/api/journeys/7/publish',
              FakeResponse(
                200,
                _journeyJson(status: 'active', proofState: 'approved'),
              ),
            );
      await _saveJourney(
        tester,
        backend,
        captureBoundary: true,
        boundary: boundary,
      );
      final l = L.of(tester.element(find.byType(JourneyCreateScreen)));

      expect(find.text(l.tripPublishDone), findsNWidgets(2));
      expect(find.text(l.proofStatusApproved), findsOneWidget);
      final publish = find.widgetWithText(AppButton, l.journeyPublish);
      await tester.scrollUntilVisible(
        publish,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<AppButton>(publish).onPressed, isNotNull);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(backend.to('POST', '/api/journeys/7/publish'), hasLength(1));
      expect(find.text(l.tripPublishedTitle), findsWidgets);
      expect(find.text(l.tripPublishedBody), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.tripFindParcels), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.tripPublishedManage),
        findsOneWidget,
      );
      expect(find.text(l.setupRequestsTitle), findsOneWidget);
      expect(find.text(l.setupRequestsBody), findsOneWidget);
      expect(backend.to('POST', '/api/discovery/alerts'), isEmpty);
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'trip-published-en');

      await tester.tap(find.widgetWithText(AppButton, l.tripFindParcels));
      await tester.pumpAndSettle();
      expect(find.textContaining('at browse-requests'), findsOneWidget);
      expect(find.textContaining('journey: 7'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(AppButton, l.tripPublishedManage));
      await tester.pumpAndSettle();
      expect(find.textContaining('at journey-detail'), findsOneWidget);
    });
  });

  group('Having a problem?', () {
    testWidgets('offers the sender before pickup their allowed groups', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'funded',
        publicProfileId: 'prof-karim',
        cancellation: const {
          'allowed': true,
          'mode': 'pre_funding',
          'refusal_code': '',
        },
      );
      final problems = _problems(
        role: 'sender',
        canNoShow: true,
        kinds: ['parcel_mismatch', 'other'],
        photoKinds: ['parcel_mismatch'],
      );
      final backend = _dealBackend(deal: deal, problems: problems);
      await pumpDiscovery(
        tester,
        const DealScreen(dealId: 7),
        backend,
        device: _tall,
      );
      final l = L.of(tester.element(find.byType(DealScreen)));
      await tester.scrollUntilVisible(
        find.text(l.dealHavingProblem),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(l.dealHavingProblem));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(inSheet(l.deliveryHelpWhatHappened), findsOneWidget);
      expect(inSheet(l.deliveryHelpHandover), findsOneWidget);
      expect(inSheet(l.problemKindTravelerNoShow), findsOneWidget);
      expect(inSheet(l.problemKindParcelMismatch), findsOneWidget);
      expect(inSheet(l.deliveryHelpPayment), findsOneWidget);
      expect(inSheet(l.dealActionCancel), findsOneWidget);
      expect(inSheet(l.deliveryHelpUnsafe), findsOneWidget);
      expect(inSheet(l.deliveryHelpReportPerson), findsOneWidget);
      expect(inSheet(l.deliveryHelpOther), findsOneWidget);
      expect(inSheet(l.deliveryHelpOtherProblem), findsOneWidget);
      expect(inSheet(l.supportWriteTitle), findsOneWidget);
      expect(inSheet(l.supportDeliveryAttached), findsOneWidget);

      // Not offered before pickup or not allowed by this delivery.
      expect(inSheet(l.dealActionDispute), findsNothing);
      expect(inSheet(l.problemKindRecipientUnavailable), findsNothing);
      expect(inSheet(l.problemKindParcelDamaged), findsNothing);
      expect(inSheet(l.deliveryHelpTravel), findsNothing);
    });

    testWidgets('offers the traveler after pickup their allowed groups', (
      tester,
    ) async {
      final deal = _deal(
        sender: false,
        status: 'picked_up',
        pickupConfirmedAt: '2026-12-20T10:00:00Z',
        availableActions: const ['open_dispute'],
        cancellation: const {
          'allowed': false,
          'mode': 'after_funding',
          'refusal_code': 'cancellation_not_available_after_pickup',
        },
        publicProfileId: 'prof-sarah',
      );
      final problems = _problems(
        role: 'traveler',
        kinds: [
          'recipient_unavailable',
          'parcel_damaged',
          'trip_disrupted',
          'customs_delay',
          'other',
        ],
        photoKinds: ['parcel_damaged'],
      );
      final backend = _dealBackend(deal: deal, problems: problems);
      await pumpDiscovery(
        tester,
        const DealScreen(dealId: 7),
        backend,
        device: _tall,
      );
      final l = L.of(tester.element(find.byType(DealScreen)));
      await tester.scrollUntilVisible(
        find.text(l.dealHavingProblem),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(l.dealHavingProblem));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(inSheet(l.problemKindRecipientUnavailable), findsOneWidget);
      expect(inSheet(l.problemKindParcelDamaged), findsOneWidget);
      expect(inSheet(l.problemKindTripDisrupted), findsOneWidget);
      expect(inSheet(l.problemKindCustomsDelay), findsOneWidget);
      expect(inSheet(l.deliveryHelpPayment), findsOneWidget);
      expect(inSheet(l.dealActionDispute), findsOneWidget);
      expect(inSheet(l.deliveryHelpOtherProblem), findsOneWidget);

      // The no-show and cancel flows are not allowed after pickup.
      expect(inSheet(l.problemKindSenderUnavailable), findsNothing);
      expect(inSheet(l.dealActionCancel), findsNothing);
    });

    testWidgets('report saves, retries only the photo, then confirms', (
      tester,
    ) async {
      const reportPath = '/api/deals/7/problems';
      const photoPath = '$reportPath/18/photo';
      final report = {
        ..._problem(18, 'parcel_lost'),
        'reporter_role': 'sender',
        'stage': 'in_transit',
        'claim_eur_cents': 1234,
        'claim_outcome': 'pending',
      };
      final deal = _deal(
        sender: true,
        status: 'picked_up',
        pickupConfirmedAt: '2026-12-20T10:00:00Z',
      );
      var photoCalls = 0;
      final backend =
          _dealBackend(
            deal: deal,
            problems: _problems(
              role: 'sender',
              kinds: ['parcel_lost'],
              claimable: ['parcel_lost'],
              photoKinds: ['parcel_lost'],
            ),
          )..on(
            'POST',
            reportPath,
            FakeResponse(201, {'problem': report, 'created': true}),
          );
      backend.handle('POST', photoPath, (_) {
        photoCalls++;
        if (photoCalls == 1) return const FakeResponse(503);
        return FakeResponse(201, {
          'problem': {...report, 'has_photo': true},
        });
      });
      backend.on(
        'GET',
        reportPath,
        FakeResponse(
          200,
          _problems(
            role: 'sender',
            kinds: ['parcel_lost'],
            claimable: ['parcel_lost'],
            photoKinds: ['parcel_lost'],
            results: [report],
          ),
        ),
      );
      final picker = FakeImagePicker(
        onPick: (_) async => XFile.fromData(jpegBytes, path: 'parcel.jpg'),
      );
      final rig = PhotoRig(backend, imagePicker: picker);
      await rig.start(tester);
      await pumpApp(
        tester,
        const DealScreen(dealId: 7),
        container: rig.container,
        device: _tall,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(DealScreen)));
      await tester.scrollUntilVisible(
        find.text(l.dealHavingProblem),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(l.dealHavingProblem));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(l.problemKindParcelLost),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'This records the problem for Wassla to review. It does not cancel '
          'the delivery or refund anyone by itself.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).last, '12,34');
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(l.disputeAddPhoto),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.requestItemPhotoFromGallery));
      await tester.pumpAndSettle();
      expect(find.text(l.problemPhotoReady), findsOneWidget);

      await tester.tap(find.text(l.problemSendAction));
      await tester.pumpAndSettle();
      expect(backend.to('POST', reportPath), hasLength(1));
      expect(backend.to('POST', photoPath), hasLength(1));
      expect(find.text(l.problemPhotoPartial), findsOneWidget);
      expect(find.text(l.problemSendPhoto), findsOneWidget);

      // Retrying sends only the photo; the report is not created twice.
      await tester.tap(find.text(l.problemSendPhoto));
      await tester.pumpAndSettle();
      expect(backend.to('POST', reportPath), hasLength(1));
      expect(backend.to('POST', photoPath), hasLength(2));
      expect(find.text(l.problemReportedTitle), findsOneWidget);
      expect(find.text(l.problemReportedBody), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(l.problemStatusOpen),
        ),
        findsOneWidget,
      );
      expect(find.text(l.problemBackToDelivery), findsOneWidget);
    });
  });

  group('Disputes', () {
    testWidgets(
      'not allowed explains why and offers problem report and support',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/support',
            const FakeResponse(200, {'email': 'help@example.test'}),
          )
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(200, _deal(sender: true, status: 'funded')),
          );
        await pumpDiscovery(
          tester,
          const DisputeOpenScreen(dealId: 7),
          backend,
          device: _phone,
        );
        final l = L.of(tester.element(find.byType(DisputeOpenScreen)));

        expect(find.text(l.disputeNotAvailableTitle), findsOneWidget);
        expect(find.text(l.disputeNotAvailableBody), findsOneWidget);
        expect(find.text(l.disputeNotAllowedReportHint), findsOneWidget);
        expect(find.text(l.dealHavingProblem), findsOneWidget);
        expect(find.text(l.actionContactSupport), findsOneWidget);
      },
    );

    testWidgets(
      'allowed explains why, the deadline, what is needed and the limit',
      (tester) async {
        final boundary = GlobalKey();
        final deal = _deal(
          sender: true,
          status: 'picked_up',
          pickupConfirmedAt: '2026-12-20T10:00:00Z',
          availableActions: const ['open_dispute'],
        )..['protection_ends_at'] = '2026-12-22T10:00:00Z';
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on('GET', '/api/support', const FakeResponse(200, {'email': null}))
          ..on('GET', '/api/deals/7', FakeResponse(200, deal));
        await pumpDiscovery(
          tester,
          const DisputeOpenScreen(dealId: 7),
          backend,
          device: _phone,
          captureBoundary: boundary,
        );
        final l = L.of(tester.element(find.byType(DisputeOpenScreen)));
        final ends = DateTime.parse('2026-12-22T10:00:00Z').toLocal();

        expect(find.text(l.disputeOpenWhy), findsOneWidget);
        expect(
          find.text(l.disputePossibleUntil(LocaleFormats.dateTime(_en, ends))),
          findsOneWidget,
        );
        expect(find.text(l.disputePauses('Karim')), findsOneWidget);
        expect(l.disputePauses('Karim'), contains('isn’t guaranteed'));
        expect(find.text(l.disputeSubmit), findsOneWidget);
        expect(
          find.text(l.disputeAbout('Winter clothes', 'Karim')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'dispute-en');
      },
    );

    testWidgets('case page shows parcel, reference, next steps and decision', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'completed',
        pickupConfirmedAt: '2026-12-20T10:00:00Z',
        deliveryConfirmedAt: '2026-12-21T10:00:00Z',
      );
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/deals/7', FakeResponse(200, deal))
        ..on(
          'GET',
          '/api/disputes/9',
          FakeResponse(200, {
            'id': 9,
            'public_reference': 'DS-108',
            'deal_id': 7,
            'tracking_number': 'WSL-7K3M9QXD',
            'deal_status': 'completed',
            'status': 'resolved',
            'category': 'damaged',
            'reason_text': 'The box arrived crushed.',
            'opened_by_id': 42,
            'opened_by_role': 'sender',
            'opened_at': '2026-12-21T12:00:00Z',
            'protection_ends_at': '2026-12-23T10:00:00Z',
            'resolution': 'full_sender_refund',
            'sender_refund_eur_cents': 3500,
            'traveler_payout_eur_cents': 0,
            'platform_fee_eur_cents': 0,
            'collected_total_eur_cents': 3500,
            'resolution_note': null,
            'resolved_at': '2026-12-22T12:00:00Z',
            'closed_at': null,
            'payout_frozen': true,
            'payout_already_settled': false,
            'evidence': [
              {
                'id': 1,
                'dispute_id': 9,
                'kind': 'text',
                'text': 'Photos of the box.',
                'has_file': false,
                'created_at': '2026-12-21T13:00:00Z',
              },
            ],
            'events': [
              {
                'id': 1,
                'kind': 'opened',
                'payload': <String, dynamic>{},
                'created_at': '2026-12-21T12:00:00Z',
              },
              {
                'id': 2,
                'kind': 'resolved',
                'payload': {'status': 'resolved'},
                'created_at': '2026-12-22T12:00:00Z',
              },
            ],
          }),
        );
      await pumpDiscovery(
        tester,
        const DisputeDetailScreen(disputeId: 9),
        backend,
        device: _tall,
      );
      final l = L.of(tester.element(find.byType(DisputeDetailScreen)));

      expect(find.text('Winter clothes'), findsOneWidget);
      expect(find.text(l.disputeViewDelivery), findsOneWidget);
      expect(find.text(l.disputeCaseReference), findsOneWidget);
      expect(find.text('DS-108'), findsOneWidget);
      expect(find.text(l.disputeWhatHappensNext), findsOneWidget);
      expect(find.text(l.disputeNextResolved), findsOneWidget);
      expect(find.text(l.disputeRequiredActions), findsOneWidget);
      expect(find.text(l.disputeDecidedTitle), findsWidgets);
      expect(find.text(l.disputeDecisionNotReceipt), findsOneWidget);
      expect(find.text(l.disputeOutcomeRefundedSender), findsOneWidget);
      expect(find.text(l.disputeEventOpened), findsOneWidget);
      expect(find.text(l.disputeEventResolved), findsWidgets);
    });
  });

  group('screenshots and RTL', () {
    for (final language in const ['en', 'ar']) {
      testWidgets('find travelers $language', (tester) async {
        final boundary = GlobalKey();
        await _openDiscovery(
          tester,
          _discoveryBackend(results: [_directCandidate(), _partialCandidate()]),
          locale: Locale(language),
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'find-travelers-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('help sheet $language', (tester) async {
        final boundary = GlobalKey();
        final deal = _deal(
          sender: false,
          status: 'picked_up',
          pickupConfirmedAt: '2026-12-20T10:00:00Z',
          availableActions: const ['open_dispute'],
          publicProfileId: 'prof-sarah',
        );
        final backend = _dealBackend(
          deal: deal,
          problems: _problems(
            role: 'traveler',
            kinds: [
              'recipient_unavailable',
              'parcel_damaged',
              'trip_disrupted',
              'other',
            ],
          ),
        );
        await pumpDiscovery(
          tester,
          const DealScreen(dealId: 7),
          backend,
          locale: Locale(language),
          device: _phone,
          captureBoundary: boundary,
        );
        final l = L.of(tester.element(find.byType(DealScreen)));
        await tester.scrollUntilVisible(
          find.text(l.dealHavingProblem),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text(l.dealHavingProblem));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'help-sheet-$language');
        if (language == 'ar') {
          expect(
            Directionality.of(tester.element(find.byType(BottomSheet))),
            TextDirection.rtl,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('Arabic RTL at 360 px and 1.3 text holds the help sheet', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'funded',
        publicProfileId: 'prof-karim',
      );
      final backend = _dealBackend(
        deal: deal,
        problems: _problems(
          role: 'sender',
          canNoShow: true,
          kinds: ['parcel_mismatch', 'other'],
        ),
      );
      await pumpDiscovery(
        tester,
        const DealScreen(dealId: 7),
        backend,
        locale: const Locale('ar'),
        device: _rtlPhone,
      );
      final l = L.of(tester.element(find.byType(DealScreen)));
      // Large text folds the words into the icon.
      await tester.tap(find.byTooltip(l.dealHavingProblem));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        Directionality.of(tester.element(find.byType(BottomSheet))),
        TextDirection.rtl,
      );
      expect(find.text(l.deliveryHelpWhatHappened), findsOneWidget);
    });
  });
}

Future<void> _openHelpSheet(
  WidgetTester tester,
  DeviceProfile device,
  Locale locale,
) async {
  final deal = _deal(
    sender: true,
    status: 'funded',
    publicProfileId: 'prof-karim',
    cancellation: const {
      'allowed': true,
      'mode': 'pre_funding',
      'refusal_code': '',
    },
  );
  final problems = _problems(
    role: 'sender',
    canNoShow: true,
    kinds: ['parcel_mismatch', 'other'],
    photoKinds: ['parcel_mismatch'],
  );
  final backend = _dealBackend(deal: deal, problems: problems);
  await pumpDiscovery(
    tester,
    const DealScreen(dealId: 7),
    backend,
    locale: locale,
    device: device,
  );
  await tester.tap(find.byType(DeliveryHelpLink));
  await tester.pumpAndSettle();
}

FakeBackend _disputeDetailBackend() {
  final deal = _deal(
    sender: true,
    status: 'completed',
    pickupConfirmedAt: '2026-12-20T10:00:00Z',
    deliveryConfirmedAt: '2026-12-21T10:00:00Z',
  );
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/deals/7', FakeResponse(200, deal))
    ..on(
      'GET',
      '/api/disputes/9',
      FakeResponse(200, {
        'id': 9,
        'public_reference': 'DS-108',
        'deal_id': 7,
        'tracking_number': 'WSL-7K3M9QXD',
        'deal_status': 'completed',
        'status': 'resolved',
        'category': 'damaged',
        'reason_text': 'The box arrived crushed.',
        'opened_by_id': 42,
        'opened_by_role': 'sender',
        'opened_at': '2026-12-21T12:00:00Z',
        'protection_ends_at': '2026-12-23T10:00:00Z',
        'resolution': 'full_sender_refund',
        'sender_refund_eur_cents': 3500,
        'traveler_payout_eur_cents': 0,
        'platform_fee_eur_cents': 0,
        'collected_total_eur_cents': 3500,
        'resolution_note': null,
        'resolved_at': '2026-12-22T12:00:00Z',
        'closed_at': null,
        'payout_frozen': true,
        'payout_already_settled': false,
        'evidence': [
          {
            'id': 1,
            'dispute_id': 9,
            'kind': 'text',
            'text': 'Photos of the box.',
            'has_file': false,
            'created_at': '2026-12-21T13:00:00Z',
          },
        ],
        'events': [
          {
            'id': 1,
            'kind': 'opened',
            'payload': <String, dynamic>{},
            'created_at': '2026-12-21T12:00:00Z',
          },
          {
            'id': 2,
            'kind': 'resolved',
            'payload': {'status': 'resolved'},
            'created_at': '2026-12-22T12:00:00Z',
          },
        ],
      }),
    );
}

/// Find travelers, the trip publication checklist, the help sheet and the
/// dispute case page.
List<UxMatrixScreen> uxDiscoveryProblemsMatrixScreens() => [
  UxMatrixScreen(
    name: 'Find travelers',
    pump: (tester, device, locale) => _openDiscovery(
      tester,
      _discoveryBackend(results: [_directCandidate(), _partialCandidate()]),
      locale: locale,
      device: device,
    ),
    primary: (_, _, _) => find.text('Karim'),
  ),
  UxMatrixScreen(
    name: 'Trip publication checklist',
    pump: (tester, device, locale) async {
      final backend = _publishBackend(verified: false, created: _journeyJson());
      await _saveJourney(tester, backend, locale: locale, device: device);
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.journeyPublish),
  ),
  UxMatrixScreen(
    name: 'Trip that goes live by itself',
    pump: (tester, device, locale) async {
      final backend = _publishBackend(
        verified: false,
        created: _journeyJson(autoPublish: true),
      );
      await _saveJourney(tester, backend, locale: locale, device: device);
    },
    primary: (_, _, _) => find.descendant(
      of: find.byKey(const ValueKey('trip-auto-publish')),
      matching: find.byType(Switch),
    ),
  ),
  UxMatrixScreen(
    name: 'Help sheet',
    pump: _openHelpSheet,
    primary: (_, _, _) => find.byKey(const ValueKey('help-support')),
  ),
  UxMatrixScreen(
    name: 'Dispute page',
    pump: (tester, device, locale) => pumpDiscovery(
      tester,
      const DisputeDetailScreen(disputeId: 9),
      _disputeDetailBackend(),
      locale: locale,
      device: device,
    ),
    primary: (_, l, _) => find.widgetWithText(AppButton, l.disputeViewDelivery),
  ),
];
