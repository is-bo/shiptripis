/// The frozen J4 Find Travelers contract.
///
/// `GET /api/matches/find-travelers` supersedes `compatible-journeys` for the
/// Sender's discovery screen. Everything on a row is a **server verdict**: the
/// client does not rank, does not classify fit, does not decide which actions
/// exist and does not price. It renders what arrived.
///
/// Three rules this decoder holds to, because each of them was a real defect
/// somewhere else in the app first:
///
/// * **Fit is a closed vocabulary, not a number.** [RouteFit] and [TimingFit]
///   parse to `unknown` rather than throwing, so a fourth classification added
///   server-side degrades one badge instead of the whole screen.
/// * **Nothing here implies distance.** There is no detour band, no matched
///   distance and no radius in the contract, because canonical V1 matching is
///   locality identity and has no such measurement to report. A card that says
///   "2 km away" would be inventing one.
/// * **A rating is never fabricated.** An unrated Traveler is
///   [TravelerRatingState.unrated], whose [TravelerRating.average] is null. `5.0` for
///   somebody who has never carried anything is a lie the UI must not tell.
library;

import '../core/money/money.dart';
import 'canonical_place.dart';
import 'delivery_request.dart' show ItemCategory;
import 'json.dart';
import 'person_photo.dart';
import 'transport_mode.dart';

/// What the whole page is, before any row is read.
///
/// All three are HTTP 200 and none of them is a failure. A transport or auth
/// failure arrives as an `ApiException` and never as one of these.
enum DiscoveryState {
  /// At least one compatible Traveler.
  results,

  /// The request is live and matchable; nobody is going that way yet.
  noCandidates,

  /// The request itself cannot be matched. See [FindTravelersPage.reason].
  requestIneligible,

  unknown;

  static DiscoveryState parse(Object? raw) =>
      readEnum(raw, DiscoveryState.values, fallback: DiscoveryState.unknown);
}

/// Why a request cannot be matched at all.
///
/// Distinct from "nobody matches" because the sender's next action differs:
/// pay for the request, wait, or nothing at all.
enum IneligibleReason {
  /// The posting payment has not been captured, so the request is unpublished.
  awaitingDeposit,

  /// An offer was accepted; this request already has its Traveler.
  alreadyMatched,

  /// Cancelled or expired.
  closed,

  /// The parcel is already being carried.
  inProgress,

  unknown;

  static IneligibleReason? maybe(Object? raw) {
    if (readString(raw) == null) return null;
    return readEnum(
      raw,
      IneligibleReason.values,
      fallback: IneligibleReason.unknown,
    );
  }
}

/// How much of the Traveler's own trip is the Sender's route.
///
/// Emphatically **not** physical closeness. `excellent` means the parcel rides
/// the whole published Journey; `good` means it shares one end of it;
/// `compatible` means the Traveler passes through. All three passed every hard
/// gate — ShipTrip returns nothing that did not.
enum RouteFit {
  excellent,
  good,
  compatible,
  unknown;

  static RouteFit parse(Object? raw) =>
      readEnum(raw, RouteFit.values, fallback: RouteFit.unknown);
}

/// Margin between the carrying route's published arrival and the deadline.
enum TimingFit {
  /// At least a full day of margin.
  comfortable,

  /// Arrives before the deadline.
  fits,

  unknown;

  static TimingFit? maybe(Object? raw) {
    if (readString(raw) == null) return null;
    return readEnum(raw, TimingFit.values, fallback: TimingFit.unknown);
  }
}

enum TravelerRatingState {
  /// Has revealed ratings.
  rated,

  /// No revealed rating yet. Never render a number for this state.
  unrated,

  unknown;

  static TravelerRatingState parse(Object? raw) => readEnum(
    raw,
    TravelerRatingState.values,
    fallback: TravelerRatingState.unknown,
    // The wire says `new`, which is a Dart keyword and cannot be an enum
    // member name.
    aliases: const {'new': TravelerRatingState.unrated},
  );
}

/// An action the **server** says is available. Never inferred from local state.
enum CandidateAction {
  viewJourney,
  proposeOffer,

  /// The sender already has a waiting request on this trip for this parcel;
  /// [TravelerCandidate.negotiation] says which match to open. Never inferred
  /// from local state.
  viewOffer,

  /// The sender updates their own parcel to fit this trip. Offered on partial
  /// matches only, carrying the exact changes that make the trip a direct fit.
  updateParcel,
  unknown;

  static CandidateAction parse(Object? raw) =>
      readEnum(raw, CandidateAction.values, fallback: CandidateAction.unknown);
}

class AuthorizedAction {
  const AuthorizedAction({
    required this.code,
    required this.available,
    this.reason,
  });

  factory AuthorizedAction.fromJson(Map<String, dynamic> json) =>
      AuthorizedAction(
        code: CandidateAction.parse(json['code']),
        available: readBool(json['available']),
        reason: readString(json['reason']),
      );

  final CandidateAction code;
  final bool available;

  /// A machine code when [available] is false. Rendered through the client's
  /// own copy, never printed raw.
  final String? reason;
}

/// What the sender already did with this trip for this parcel.
enum NegotiationState {
  /// The sender's own offer waits for the Traveler.
  offerSent,

  /// A Traveler declined; the row is closed, not an open request.
  declined,

  unknown;

  static NegotiationState parse(Object? raw) => readEnum(
    raw,
    NegotiationState.values,
    fallback: NegotiationState.unknown,
  );
}

/// The request the sender already made on this trip for this parcel, or the
/// decline that closed it. A different parcel or trip is a fresh start, which
/// is why this is read per row and nothing is remembered here.
class CandidateNegotiation {
  const CandidateNegotiation({
    required this.matchId,
    required this.state,
    this.amount,
  });

  /// Reads the row's `negotiation` block, or null when it is absent or
  /// unusable: a state the client cannot name is not one it may act on.
  static CandidateNegotiation? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final state = NegotiationState.parse(json['state']);
    if (state == NegotiationState.unknown) return null;
    return CandidateNegotiation(
      matchId: readInt(json['match_id']),
      state: state,
      amount: Money.eurCentsOrNull(json['amount_eur_cents']),
    );
  }

  /// The request to open. Null on a [declined] row.
  final int? matchId;
  final NegotiationState state;

  /// The waiting request's reward. Never the trip's own price.
  final Money? amount;

  /// A request waits; the sender may view it, not propose again.
  bool get isOpen => state == NegotiationState.offerSent;

  /// Declined for good: no propose action.
  bool get isClosed => state == NegotiationState.declined;
}

/// A Traveler's rating, or the honest absence of one.
class TravelerRating {
  const TravelerRating({
    required this.state,
    required this.count,
    this.average,
  });

  factory TravelerRating.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const TravelerRating(state: TravelerRatingState.unrated, count: 0);
    }
    return TravelerRating(
      state: TravelerRatingState.parse(json['state']),
      count: readInt(json['count']) ?? 0,
      average: readDouble(json['average']),
    );
  }

  final TravelerRatingState state;
  final int count;

  /// One decimal, and **null** for an unrated Traveler. The UI shows "New".
  final double? average;

  bool get hasScore => state == TravelerRatingState.rated && average != null;
}

/// Only enough of a person to decide whether to trust them with a parcel.
class CandidateTraveler {
  const CandidateTraveler({
    required this.id,
    required this.displayName,
    required this.identityVerified,
    required this.rating,
    required this.completedDeliveries,
    this.photo,
  });

  factory CandidateTraveler.fromJson(Map<String, dynamic>? json) {
    final data = json ?? const <String, dynamic>{};
    return CandidateTraveler(
      id: readInt(data['id']) ?? 0,
      displayName: readText(data['display_name']),
      // KYC is a hard compatibility gate, so this is true of every row in the
      // list. It belongs in the match explanation, not on a per-card badge
      // where a universal truth reads as a distinction.
      identityVerified: readBool(data['identity_verified']),
      rating: TravelerRating.fromJson(readObject(data['rating'])),
      completedDeliveries: readInt(data['completed_deliveries']) ?? 0,
      photo: PersonPhoto.maybe(data['photo']),
    );
  }

  final int id;

  /// First name only. Empty when the Traveler has no name on file — in which
  /// case the UI shows an anonymous Traveler, never an email local part.
  final String displayName;

  final bool identityVerified;
  final TravelerRating rating;
  final int completedDeliveries;

  /// Null when they have none, and when Wassla removed it.
  final PersonPhoto? photo;
}

/// One node on the carrying route.
///
/// An airport is a **facet** of a stop, not a stop of its own: the label is the
/// city and [airportIata] rides beside it, so a route reads `Algiers · ALG`.
class RouteStopNode {
  const RouteStopNode({
    required this.placeId,
    required this.label,
    this.countryCode,
    this.airportIata,
    this.timeZone,
    this.arriveAt,
    this.departAt,
  });

  factory RouteStopNode.fromJson(Map<String, dynamic> json) => RouteStopNode(
    placeId: readInt(json['place_id']),
    label: readText(json['label']),
    countryCode: readString(json['country_code']),
    airportIata: readString(json['airport_iata']),
    timeZone: readString(json['time_zone']),
    arriveAt: readDate(json['arrive_at']),
    departAt: readDate(json['depart_at']),
  );

  final int? placeId;
  final String label;
  final String? countryCode;
  final String? airportIata;

  /// The city's IANA zone; times at this stop read on its clock.
  final String? timeZone;

  /// Null on the first stop — nothing has arrived there yet.
  final DateTime? arriveAt;

  /// Null on the last stop — the parcel gets off.
  final DateTime? departAt;
}

class RouteSegmentLeg {
  const RouteSegmentLeg({
    required this.journeyLegId,
    required this.mode,
    this.departAt,
    this.arriveAt,
  });

  factory RouteSegmentLeg.fromJson(Map<String, dynamic> json) =>
      RouteSegmentLeg(
        journeyLegId: readInt(json['journey_leg_id']) ?? 0,
        mode: TransportMode.parse(json['mode']),
        departAt: readDate(json['depart_at']),
        arriveAt: readDate(json['arrive_at']),
      );

  final int journeyLegId;
  final TransportMode mode;
  final DateTime? departAt;
  final DateTime? arriveAt;
}

/// The carrying sub-route only — not the Traveler's whole itinerary.
class CandidateRoute {
  const CandidateRoute({
    required this.stops,
    required this.segments,
    required this.continuesBefore,
    required this.continuesAfter,
  });

  factory CandidateRoute.fromJson(Map<String, dynamic>? json) {
    final data = json ?? const <String, dynamic>{};
    return CandidateRoute(
      stops: readObjectList(
        data['stops'],
      ).map(RouteStopNode.fromJson).toList(growable: false),
      segments: readObjectList(
        data['segments'],
      ).map(RouteSegmentLeg.fromJson).toList(growable: false),
      continuesBefore: readBool(data['continues_before']),
      continuesAfter: readBool(data['continues_after']),
    );
  }

  /// N segments make N+1 stops, which is what a route line draws.
  final List<RouteStopNode> stops;
  final List<RouteSegmentLeg> segments;

  /// The Traveler's trip starts before this parcel joins it. Says *that* it
  /// continues, deliberately not *where*.
  final bool continuesBefore;

  /// The Traveler's trip carries on after the parcel gets off.
  final bool continuesAfter;
}

/// One claim in "Why this trip fits".
///
/// A code and its parameters, never an English sentence: the server does not
/// know the reader's language and the client does not parse prose.
class MatchReason {
  const MatchReason({required this.code, required this.params});

  factory MatchReason.fromJson(Map<String, dynamic> json) => MatchReason(
    code: readText(json['code']),
    params: readObject(json['params']) ?? const <String, dynamic>{},
  );

  final String code;
  final Map<String, dynamic> params;

  String? get place => readString(params['place']);
  int? get count => readInt(params['count']);
  String? get weightKg => readString(params['weight_kg']);
  DateTime? get arrivesAt => readDate(params['arrives_at']);
  DateTime? get deadlineAt => readDate(params['deadline_at']);
}

/// Everything `POST /api/matches/propose` needs, echoed back unchanged.
///
/// The server recomputes the sub-route and refuses a mismatch with
/// `invalid_leg_range`, which is not an error to apologise for but a signal
/// that the list is stale.
class ProposalTarget {
  const ProposalTarget({
    required this.journeyId,
    required this.startLegId,
    required this.endLegId,
  });

  static ProposalTarget? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final journeyId = readInt(json['journey_id']);
    final start = readInt(json['start_leg_id']);
    final end = readInt(json['end_leg_id']);
    if (journeyId == null || start == null || end == null) return null;
    return ProposalTarget(
      journeyId: journeyId,
      startLegId: start,
      endLegId: end,
    );
  }

  final int journeyId;
  final int startLegId;
  final int endLegId;
}

/// One side of a [RouteDifference]: the trip's own stop the parcel moves to,
/// and the straight-line gap between the two cities.
class RouteDifferenceSide {
  const RouteDifferenceSide({required this.place, required this.distanceKm});

  static RouteDifferenceSide? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final placeJson = readObject(json['place']);
    if (placeJson == null) return null;
    return RouteDifferenceSide(
      place: CanonicalPlace.fromJson(placeJson),
      distanceKm: readInt(json['distance_km']) ?? 0,
    );
  }

  final CanonicalPlace place;

  /// Straight-line kilometre gap. Never a driving distance.
  final int distanceKm;
}

/// Where a partial match asks the sender's parcel to move: the pickup city,
/// the delivery city, or both.
class RouteDifference {
  const RouteDifference({this.pickup, this.delivery});

  static RouteDifference? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final pickup = RouteDifferenceSide.maybe(json['pickup']);
    final delivery = RouteDifferenceSide.maybe(json['delivery']);
    if (pickup == null && delivery == null) return null;
    return RouteDifference(pickup: pickup, delivery: delivery);
  }

  final RouteDifferenceSide? pickup;
  final RouteDifferenceSide? delivery;
}

/// A catalogue place under the card projection, or null.
CanonicalPlace? _canonicalPlace(Object? raw) {
  final json = readObject(raw);
  return json == null ? null : CanonicalPlace.fromJson(json);
}

/// One row on Find Travelers. Route and fit first, person second, money last.
class TravelerCandidate {
  const TravelerCandidate({
    required this.journeyId,
    required this.traveler,
    required this.route,
    required this.routeFit,
    required this.transfers,
    required this.matchReasons,
    required this.caveats,
    required this.actions,
    this.timingFit,
    this.differences = const [],
    this.routeDifference,
    this.parcelUpdate,
    this.departsAt,
    this.arrivesAt,
    this.primaryMode = TransportMode.unknown,
    this.proposal,
    this.negotiation,
  });

  factory TravelerCandidate.fromJson(Map<String, dynamic> json) =>
      TravelerCandidate(
        journeyId: readInt(json['journey_id']) ?? 0,
        traveler: CandidateTraveler.fromJson(readObject(json['traveler'])),
        route: CandidateRoute.fromJson(readObject(json['route'])),
        routeFit: RouteFit.parse(json['route_fit']),
        timingFit: TimingFit.maybe(json['timing_fit']),
        differences: readStringList(json['differences']),
        routeDifference: RouteDifference.maybe(json['route_difference']),
        parcelUpdate: readObject(json['parcel_update']),
        departsAt: readDate(json['departs_at']),
        arrivesAt: readDate(json['arrives_at']),
        transfers: readInt(json['transfers']) ?? 0,
        primaryMode: TransportMode.parse(json['primary_mode']),
        matchReasons: readObjectList(
          json['match_reasons'],
        ).map(MatchReason.fromJson).toList(growable: false),
        caveats: readStringList(json['caveats']),
        proposal: ProposalTarget.maybe(json['proposal']),
        negotiation: CandidateNegotiation.maybe(json['negotiation']),
        actions: readObjectList(
          json['actions'],
        ).map(AuthorizedAction.fromJson).toList(growable: false),
      );

  final int journeyId;
  final CandidateTraveler traveler;
  final CandidateRoute route;
  final RouteFit routeFit;
  final TimingFit? timingFit;

  /// The adjustable differences that make this a partial match, in the
  /// server's order of importance. Empty on a direct fit.
  final List<String> differences;

  /// The stops the parcel changes to, for the city differences.
  final RouteDifference? routeDifference;

  /// The sender's parcel fields that make this trip a direct fit, sent back
  /// unchanged to update the parcel.
  final Map<String, dynamic>? parcelUpdate;

  final DateTime? departsAt;
  final DateTime? arrivesAt;

  /// Times the parcel changes leg. Zero is a direct carry.
  final int transfers;

  /// `FLIGHT` whenever any covered leg flies.
  final TransportMode primaryMode;

  final List<MatchReason> matchReasons;

  /// Machine codes for anything the matching verdict qualified. Empty on a
  /// canonical candidate.
  final List<String> caveats;

  final ProposalTarget? proposal;

  /// What the sender already did with this trip for this parcel. Null on a
  /// fresh row.
  final CandidateNegotiation? negotiation;

  final List<AuthorizedAction> actions;

  /// Whether the **server** says this action can be taken. A missing action is
  /// unavailable: the client never fills a gap in the contract with a guess.
  bool can(CandidateAction action) => actions.any(
    (candidate) => candidate.code == action && candidate.available,
  );

  /// A direct fit: the trip already fits the parcel as posted.
  bool get isDirect => differences.isEmpty;
}

/// The sender's own request, sent once per page rather than on every row.
class DiscoveryRequestSummary {
  const DiscoveryRequestSummary({
    required this.id,
    required this.fixedRewardEurCents,
    this.title = '',
    this.category = ItemCategory.unknown,
    required this.boostEurCents,
    required this.totalOfferedRewardEurCents,
    this.pickupPlace,
    this.deliveryPlace,
    this.actualWeightKg,
    this.volumetricWeightKg,
    this.chargeableWeightKg,
    this.readyWindowStart,
    this.readyWindowEnd,
    this.deadlineAt,
    this.travelerAlerts,
  });

  static DiscoveryRequestSummary? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return DiscoveryRequestSummary(
      id: readInt(json['id']) ?? 0,
      title: readText(json['title']),
      category: readEnum(
        json['category'],
        ItemCategory.values,
        fallback: ItemCategory.unknown,
      ),
      pickupPlace: _canonicalPlace(json['pickup_place']),
      deliveryPlace: _canonicalPlace(json['delivery_place']),
      actualWeightKg: readDouble(json['actual_weight_kg']),
      volumetricWeightKg: readDouble(json['volumetric_weight_kg']),
      chargeableWeightKg: readDouble(json['chargeable_weight_kg']),
      readyWindowStart: readDate(json['ready_window_start']),
      readyWindowEnd: readDate(json['ready_window_end']),
      deadlineAt: readDate(json['deadline_at']),
      travelerAlerts: json['traveler_alerts'] is bool
          ? json['traveler_alerts'] as bool
          : null,
      fixedRewardEurCents: readInt(json['chosen_reward_eur_cents']) ?? 0,
      boostEurCents: readInt(json['boost_eur_cents']) ?? 0,
      totalOfferedRewardEurCents:
          readInt(json['total_offered_reward_eur_cents']) ?? 0,
    );
  }

  final int id;

  /// The parcel's identity as the sender posted it.
  final String title;
  final ItemCategory category;

  /// The sender's own pickup and delivery cities, as card places.
  final CanonicalPlace? pickupPlace;
  final CanonicalPlace? deliveryPlace;

  final double? actualWeightKg;
  final double? volumetricWeightKg;
  final double? chargeableWeightKg;
  final DateTime? readyWindowStart;
  final DateTime? readyWindowEnd;
  final DateTime? deadlineAt;

  /// Whether alerts for matching travelers are on; null hides the switch.
  final bool? travelerAlerts;

  /// The sender's own posted economics. Belongs in the propose sheet, not on a
  /// browse row: a sender already knows what they paid. The base reward is
  /// null when the payload carries none; the total is always what is shown.
  final int? fixedRewardEurCents;
  final int boostEurCents;
  final int totalOfferedRewardEurCents;
}

/// Real pagination: the server bounds the page and says whether there is more.
class DiscoveryPageInfo {
  const DiscoveryPageInfo({
    required this.limit,
    required this.offset,
    required this.total,
    required this.directTotal,
    required this.hasMore,
    this.nextOffset,
  });

  static DiscoveryPageInfo fromJson(Map<String, dynamic>? json) {
    final data = json ?? const <String, dynamic>{};
    return DiscoveryPageInfo(
      limit: readInt(data['limit']) ?? 0,
      offset: readInt(data['offset']) ?? 0,
      total: readInt(data['total']) ?? 0,
      directTotal: readInt(data['direct_total']) ?? 0,
      hasMore: readBool(data['has_more']),
      nextOffset: readInt(data['next_offset']),
    );
  }

  final int limit;
  final int offset;
  final int total;

  /// How many of [total] are direct fits; the rest are partial.
  final int directTotal;
  final bool hasMore;

  /// Where the next read starts. Null on the last page — the client does not
  /// compute it, because a client that computes an offset can skip a row.
  final int? nextOffset;
}

/// One page of Find Travelers.
class FindTravelersPage {
  const FindTravelersPage({
    required this.state,
    required this.sort,
    required this.page,
    required this.candidates,
    this.reason,
    this.requestStatus,
    this.request,
  });

  factory FindTravelersPage.fromJson(Map<String, dynamic> json) =>
      FindTravelersPage(
        state: DiscoveryState.parse(json['state']),
        sort: readText(json['sort']),
        reason: IneligibleReason.maybe(json['reason']),
        requestStatus: readString(json['request_status']),
        request: DiscoveryRequestSummary.maybe(json['request']),
        page: DiscoveryPageInfo.fromJson(readObject(json['page'])),
        candidates: readObjectList(
          json['results'],
        ).map(TravelerCandidate.fromJson).toList(growable: false),
      );

  final DiscoveryState state;
  final String sort;
  final DiscoveryPageInfo page;
  final List<TravelerCandidate> candidates;

  /// Present only when [state] is [DiscoveryState.requestIneligible].
  final IneligibleReason? reason;
  final String? requestStatus;

  /// Absent when the request is ineligible — there is nothing to browse for.
  final DiscoveryRequestSummary? request;
}
