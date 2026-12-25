/// Every repository, and the providers that expose them.
///
/// Repositories are thin: a path, a body, a parse. They hold no state, do no
/// caching and make no product decisions. Everything a screen needs to know
/// about *what a failure means* comes from [ApiException]; everything it needs
/// to know about *what is allowed* comes from the server fields the models
/// already carry.
///
/// One rule runs through the whole file and is worth stating once: **no method
/// here computes money, eligibility, ordering or timing.** Where a screen
/// seems to need such a value, the corresponding server field exists; if it
/// does not, that is a backend finding, not a place to improvise.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/api/api_exception.dart';
import '../core/api/error_codes.dart';
import '../core/env/app_config.dart';
import '../core/media/photo_prepare.dart'
    show extensionFor, readHead, sniffImageType;
import '../core/money/local_prices.dart';
import '../core/money/money.dart';
import '../core/session/session.dart';
import '../domain/boost.dart';
import '../domain/cancellation.dart';
import '../domain/canonical_place.dart';
import '../domain/chat.dart';
import '../domain/communication_language.dart';
import '../domain/deal.dart';
import '../domain/delivery_request.dart';
import '../domain/discovery.dart';
import '../domain/dispute.dart';
import '../domain/find_travelers.dart';
import '../domain/handover.dart';
import '../domain/journey.dart';
import '../domain/json.dart';
import '../domain/kyc.dart';
import '../domain/notification.dart';
import '../domain/offer.dart';
import '../domain/payment.dart';
import '../domain/parcel_catalogue.dart';
import '../domain/payout.dart';
import '../domain/pricing.dart';
import '../domain/problems.dart';
import '../domain/progress.dart';
import '../domain/public_discovery.dart' show ListingTarget;
import '../domain/schedule_change.dart';
import '../domain/push.dart';
import '../domain/rating.dart';
import '../domain/reviews.dart';
import '../domain/sea_crossings.dart';
import '../domain/support.dart';

class GeographyRepository {
  const GeographyRepository(this._api);

  final ApiClient _api;

  Future<List<GeographyCountry>> countries({CancelToken? cancelToken}) async {
    final rows = await _api.getList(
      '/api/geography/countries',
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((row) => GeographyCountry.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  /// The ferry lines a sea leg may use, and whether sea legs are switched on.
  ///
  /// Public and cacheable. A failure here must never block editing flight or
  /// road legs, so callers treat it as "Sea is not offered right now".
  Future<SeaCrossings> seaCrossings({CancelToken? cancelToken}) async =>
      SeaCrossings.fromJson(
        await _api.getObject(
          '/api/geography/sea-crossings',
          cancelToken: cancelToken,
        ),
      );

  Future<List<CanonicalPlace>> searchPlaces({
    required String countryCode,
    String query = '',
    bool airportOnly = false,
    CancelToken? cancelToken,
  }) async {
    final rows = await _api.getList(
      '/api/geography/places',
      query: {
        'country': countryCode.toUpperCase(),
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'place_type': airportOnly ? 'airport' : 'locality,airport',
        'page_size': '25',
      },
      cancelToken: cancelToken,
    );
    final seenIds = <int>{};
    return rows
        .whereType<Map>()
        .map((row) => CanonicalPlace.fromJson(Map<String, dynamic>.from(row)))
        .where(
          (place) =>
              place.type == CanonicalPlaceType.locality || place.isAirport,
        )
        .where((place) => place.availableForMatching)
        .where((place) => seenIds.add(place.id))
        .toList(growable: false);
  }
}

// ---------------------------------------------------------------------------
// Journeys
// ---------------------------------------------------------------------------

/// One leg as the create and edit endpoints want it.
class JourneyLegDraft {
  const JourneyLegDraft({
    required this.position,
    required this.mode,
    this.id,
    this.originId,
    this.destinationId,
    this.originPlaceId,
    this.destinationPlaceId,
    required this.departAt,
    required this.capacityKg,
    this.arriveAt,
    this.flightNumber = '',
    this.capacityParcels,
  });

  /// The server's id for a leg this edit is *keeping*, and null for one it is
  /// creating. Identity is what lets an unchanged flight leg carry its
  /// reviewed proof across a route edit instead of being rebuilt without it.
  /// Ignored on create.
  final int? id;

  final int position;
  final TransportModeDraft mode;
  final int? originId;
  final int? destinationId;
  final int? originPlaceId;
  final int? destinationPlaceId;
  final DateTime departAt;
  final DateTime? arriveAt;
  final double capacityKg;

  /// Required and non-empty for a flight leg; must be empty for a road or sea
  /// leg.
  final String flightNumber;

  /// Optional parcel-count limit for the leg; null means "not limited".
  final int? capacityParcels;

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    'position': position,
    'mode': mode.wire,
    if (originPlaceId != null) 'origin_place_id': originPlaceId,
    if (destinationPlaceId != null) 'destination_place_id': destinationPlaceId,
    if (originId != null) 'origin': originId,
    if (destinationId != null) 'destination': destinationId,
    'depart_at': departAt.toUtc().toIso8601String(),
    if (arriveAt != null) 'arrive_at': arriveAt!.toUtc().toIso8601String(),
    'capacity_kg': capacityKg.toStringAsFixed(2),
    // Explicit nulls: an edit rewrites the whole chain, so a limit the
    // traveller removed has to be sent as removed.
    'capacity_parcels': capacityParcels,
    'flight_number': flightNumber,
  };
}

/// The modes a draft leg may declare. Deliberately not the parsed
/// [TransportMode], which has an `unknown` member that must never be sent.
enum TransportModeDraft {
  flight,
  drive,
  sea;

  String get wire => switch (this) {
    flight => 'FLIGHT',
    drive => 'DRIVE',
    sea => 'SEA',
  };
}

/// The handover detail of one stop, as the create and edit endpoints want it.
///
/// Only stops that differ from the default (no window, no note) need to be
/// sent; the server stores nothing for the rest.
class JourneyStopDraft {
  const JourneyStopDraft({
    required this.position,
    this.handoverNote = '',
    this.windowStart,
    this.windowEnd,
  });

  final int position;
  final String handoverNote;
  final DateTime? windowStart;
  final DateTime? windowEnd;

  Map<String, dynamic> toJson() => {
    'position': position,
    'handover_note': handoverNote,
    'window_start': windowStart?.toUtc().toIso8601String(),
    'window_end': windowEnd?.toUtc().toIso8601String(),
  };
}

class JourneyRepository {
  const JourneyRepository(this._api);

  final ApiClient _api;

  Future<List<Journey>> mine({
    JourneyStatus? status,
    CancelToken? cancelToken,
  }) async {
    // Every page: a traveller's own journeys and a sender's own requests are
    // what Home and Deliveries are built from, and stopping at the first page
    // hid everything older (K5).
    final rows = await _api.getAllPages(
      '/api/journeys',
      query: {if (status != null) 'status': _statusWire(status)},
      cancelToken: cancelToken,
    );
    return _parseJourneys(rows);
  }

  Future<Journey> byId(int id, {CancelToken? cancelToken}) async =>
      Journey.fromJson(
        await _api.getObject('/api/journeys/$id', cancelToken: cancelToken),
      );

  Future<Journey> create({
    int? startLocationId,
    int? destinationLocationId,
    int? startPlaceId,
    int? destinationPlaceId,
    required List<JourneyLegDraft> legs,
    List<JourneyStopDraft> stops = const [],
    List<Map<String, int>> excludedRoutes = const [],
    List<String> refusedCategories = const [],
    Map<String, bool> categoryExceptions = const {},
    bool acceptsFragile = true,
    ParcelSizeLimit maxParcelSize = ParcelSizeLimit.any,
    String notes = '',
  }) async => Journey.fromJson(
    await _api.postObject(
      '/api/journeys',
      body: {
        'start_place_id': ?startPlaceId,
        'destination_place_id': ?destinationPlaceId,
        'start_location': ?startLocationId,
        'destination_location': ?destinationLocationId,
        'notes': notes,
        'legs': legs.map((l) => l.toJson()).toList(growable: false),
        'stops': stops.map((s) => s.toJson()).toList(growable: false),
        'excluded_routes': excludedRoutes,
        'refused_categories': refusedCategories,
        'category_exceptions': categoryExceptions,
        'accepts_fragile': acceptsFragile,
        'max_parcel_size': maxParcelSize.wire,
        // The screen after this one shows the choice, before any ticket is
        // sent, with the switch that turns it off.
        'auto_publish': true,
      },
    ),
  );

  /// Rewrites an editable journey's whole route.
  ///
  /// The whole chain goes every time, exactly as on create: a route only
  /// means anything as a whole, and a stop inserted in the middle changes two
  /// segments at once. Legs the client is *keeping* carry their `id`, which
  /// is what lets an unchanged flight leg keep its reviewed proof.
  ///
  /// Returns the rebuilt journey alongside what the edit cost — most
  /// importantly, how much approved proof went back for review because the
  /// flight it evidenced changed.
  Future<({Journey journey, JourneyRouteChange change})> update({
    required int id,
    required int startPlaceId,
    required int destinationPlaceId,
    required List<JourneyLegDraft> legs,
    List<JourneyStopDraft> stops = const [],
    List<Map<String, int>> excludedRoutes = const [],
    List<String> refusedCategories = const [],
    Map<String, bool> categoryExceptions = const {},
    bool acceptsFragile = true,
    ParcelSizeLimit maxParcelSize = ParcelSizeLimit.any,
    String notes = '',
    int? startLocationId,
    int? destinationLocationId,
  }) async {
    final body = await _api.patchObject(
      '/api/journeys/$id',
      body: {
        'start_place_id': startPlaceId,
        'destination_place_id': destinationPlaceId,
        'start_location': ?startLocationId,
        'destination_location': ?destinationLocationId,
        'notes': notes,
        'legs': legs.map((l) => l.toJson()).toList(growable: false),
        // An edit replaces the stop options as a whole, so the list always
        // goes, even when it is empty.
        'stops': stops.map((s) => s.toJson()).toList(growable: false),
        'excluded_routes': excludedRoutes,
        'refused_categories': refusedCategories,
        'category_exceptions': categoryExceptions,
        'accepts_fragile': acceptsFragile,
        'max_parcel_size': maxParcelSize.wire,
      },
    );
    return (
      journey: Journey.fromJson(body),
      change: JourneyRouteChange.fromJson(
        Map<String, dynamic>.from(body['route_change'] as Map? ?? const {}),
      ),
    );
  }

  /// The owner takes the journey out of discovery. Idempotent. Funded deals
  /// are untouched, and a pending offer stays pending but cannot be accepted
  /// until the journey is resumed.
  Future<Journey> pause(int id) async =>
      Journey.fromJson(await _api.postObject('/api/journeys/$id/pause'));

  /// Idempotent. A staff pause cannot be lifted here (`journey_paused_by_staff`).
  Future<Journey> resume(int id) async =>
      Journey.fromJson(await _api.postObject('/api/journeys/$id/resume'));

  /// Each leg's reports and the buttons the server offers for it.
  Future<JourneyProgress> progress(int id, {CancelToken? cancelToken}) async =>
      JourneyProgress.fromJson(
        await _api.getObject(
          '/api/journeys/$id/progress',
          cancelToken: cancelToken,
        ),
      );

  /// The questions due for this traveler now. Empty when reminders are off.
  Future<List<PendingProgressQuestion>> pendingProgress({
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/journeys/progress/pending',
      cancelToken: cancelToken,
    );
    return readObjectList(
      body['results'],
    ).map(PendingProgressQuestion.maybe).nonNulls.toList(growable: false);
  }

  /// A statement about one leg. Repeating the same one is harmless (the
  /// server answers 200 with the existing report). Needs the network; it is
  /// never queued.
  Future<void> reportProgress({
    required int journeyId,
    required int legId,
    required ProgressKind kind,
  }) => _api.postVoid(
    '/api/journeys/$journeyId/legs/$legId/progress',
    body: {'kind': kind.wire},
  );

  /// Takes a report back within the server's 10-minute window.
  Future<void> retractProgress({
    required int journeyId,
    required int progressId,
  }) => _api.postVoid('/api/journeys/$journeyId/progress/$progressId/retract');

  /// The traveler's new expected time for a leg. Before departure both times
  /// are sent so the arrival follows the departure; afterwards only the
  /// arrival. Answers with the whole progress view.
  Future<JourneyProgress> reportEstimate({
    required int journeyId,
    required int legId,
    DateTime? expectedDepartAt,
    DateTime? expectedArriveAt,
  }) async => JourneyProgress.fromJson(
    await _api.postObject(
      '/api/journeys/$journeyId/legs/$legId/estimate',
      body: {
        if (expectedDepartAt != null)
          'expected_depart_at': expectedDepartAt.toUtc().toIso8601String(),
        if (expectedArriveAt != null)
          'expected_arrive_at': expectedArriveAt.toUtc().toIso8601String(),
      },
    ),
  );

  /// Stops the reminder for one step until the server asks again. Answers with
  /// the whole progress view; `current_question.snoozed_until` says when.
  Future<JourneyProgress> snoozeQuestion({
    required int journeyId,
    required int legId,
    required ProgressKind kind,
  }) async => JourneyProgress.fromJson(
    await _api.postObject(
      '/api/journeys/$journeyId/legs/$legId/progress/snooze',
      body: {'kind': kind.wire},
    ),
  );

  // New times on a live journey (L9A). Needs the network; nothing is queued.

  Map<String, Object?> _changeBody(List<LegTimesInput> legs, String? reason) =>
      {
        'legs': [for (final leg in legs) leg.toJson()],
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      };

  /// Every change on the journey, newest first. Owner only.
  Future<List<ScheduleChange>> scheduleChanges(
    int journeyId, {
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/journeys/$journeyId/schedule-changes',
      cancelToken: cancelToken,
    );
    return readObjectList(
      body['results'],
    ).map(ScheduleChange.maybe).nonNulls.toList(growable: false);
  }

  /// What these times would do, writing nothing: the review step.
  Future<SchedulePreview> previewScheduleChange(
    int journeyId,
    List<LegTimesInput> legs,
  ) async => SchedulePreview.fromJson(
    await _api.postObject(
      '/api/journeys/$journeyId/schedule-changes/preview',
      body: _changeBody(legs, null),
    ),
  );

  /// Applies at once when no sender must agree, otherwise waits for them.
  Future<ScheduleChange?> proposeScheduleChange(
    int journeyId,
    List<LegTimesInput> legs, {
    String? reason,
  }) async => ScheduleChange.maybe(
    await _api.postObject(
      '/api/journeys/$journeyId/schedule-changes',
      body: _changeBody(legs, reason),
    ),
  );

  Future<ScheduleChange?> withdrawScheduleChange(
    int journeyId,
    int changeId,
  ) async => ScheduleChange.maybe(
    await _api.postObject(
      '/api/journeys/$journeyId/schedule-changes/$changeId/withdraw',
    ),
  );

  /// Idempotent: publishing an already-active journey returns it unchanged.
  Future<Journey> publish(int id) async =>
      Journey.fromJson(await _api.postObject('/api/journeys/$id/publish'));

  /// Whether the trip goes live by itself. Turning it on posts a trip whose
  /// last check is already approved, so the returned journey may be live.
  Future<Journey> setAutoPublish(int id, {required bool enabled}) async =>
      Journey.fromJson(
        await _api.postObject(
          '/api/journeys/$id/auto-publish',
          body: {'enabled': enabled},
        ),
      );

  /// Returns the journey plus how many pending reservations were released.
  Future<({Journey journey, int releasedAllocations, bool changed})> cancel(
    int id,
  ) async {
    final body = await _api.postObject('/api/journeys/$id/cancel');
    return (
      journey: Journey.fromJson(
        Map<String, dynamic>.from(body['journey'] as Map? ?? const {}),
      ),
      releasedAllocations: (body['released_allocations'] as num?)?.toInt() ?? 0,
      changed: body['changed'] == true,
    );
  }

  /// Uploads the ticket for one leg. Only accepted before publication, and
  /// only on a flight or sea leg.
  /// [idempotencyKey] identifies the *file*, not the attempt. A phone that
  /// times out mid-upload retries, and without a key each retry would leave a
  /// reviewer another copy of the same boarding pass; with one, the server
  /// hands back the row the first attempt already created.
  ///
  /// The content type is stated rather than left to the transport. Dio infers
  /// it from the filename, which is right until a gallery hands back a path
  /// with no extension.
  Future<JourneyLegProof> uploadProof({
    required int journeyId,
    required int legId,
    required String filePath,
    required String fileName,
    String kind = 'ticket',
    String? contentType,
    String? idempotencyKey,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async => JourneyLegProof.fromJson(
    await _api.upload(
      '/api/journeys/$journeyId/legs/$legId/proof',
      form: FormData.fromMap({
        'kind': kind,
        'idempotency_key': ?idempotencyKey,
        'photo': await MultipartFile.fromFile(
          filePath,
          filename: fileName,
          contentType: contentType == null
              ? null
              : DioMediaType.parse(contentType),
        ),
      }),
      onProgress: onProgress,
      cancelToken: cancelToken,
    ),
  );

  static List<Journey> _parseJourneys(List<dynamic> rows) => rows
      .whereType<Map>()
      .map((r) => Journey.fromJson(Map<String, dynamic>.from(r)))
      .toList(growable: false);

  static String _statusWire(JourneyStatus status) => switch (status) {
    JourneyStatus.pendingVerification => 'pending_verification',
    JourneyStatus.inProgress => 'in_progress',
    _ => status.name,
  };
}

// ---------------------------------------------------------------------------
// Delivery requests
// ---------------------------------------------------------------------------

/// The V1 create body. Strict: the server rejects any field it does not know,
/// so this carries exactly the accepted set and nothing else.
class DeliveryRequestDraft {
  const DeliveryRequestDraft({
    this.pickupPlaceId,
    this.deliveryPlaceId,
    required this.readyWindowStart,
    required this.readyWindowEnd,
    required this.deadlineAt,
    required this.products,
    required this.title,
    required this.acknowledgements,
    required this.itemPhotoMediaId,
    this.lengthCm,
    this.widthCm,
    this.heightCm,
    this.handlingNotes = '',
    this.fragile = false,
    this.targetTravelerId,
  });

  final int? pickupPlaceId;
  final int? deliveryPlaceId;
  final DateTime readyWindowStart;
  final DateTime readyWindowEnd;
  final DateTime deadlineAt;

  /// The product lines, 1 to 20. The server sums their weights and values
  /// once and freezes each line's labels; parcel totals are never sent.
  final List<ParcelProduct> products;

  /// All three together or none — the server refuses a partial set, because a
  /// volume needs three sides. Required for an electronics line and refused
  /// for a documents-only parcel.
  final double? lengthCm;
  final double? widthCm;
  final double? heightCm;

  final String title;
  final String handlingNotes;
  final bool fragile;
  final int? targetTravelerId;
  final SafetyAcknowledgements acknowledgements;

  /// The staged item photo this request will own, from
  /// [RequestRepository.stageItemPhoto]. Required: the server refuses a
  /// request without one, and the photo is uploaded first precisely so a
  /// failed upload can never leave a live request with nothing to show.
  final int itemPhotoMediaId;

  Map<String, dynamic> toJson() => {
    if (pickupPlaceId != null) 'pickup_place_id': pickupPlaceId,
    if (deliveryPlaceId != null) 'delivery_place_id': deliveryPlaceId,
    'ready_window_start': readyWindowStart.toUtc().toIso8601String(),
    'ready_window_end': readyWindowEnd.toUtc().toIso8601String(),
    'deadline_at': deadlineAt.toUtc().toIso8601String(),
    // The create body carries each envelope line's staged proof id; the
    // quote below calls the default toJson() and never sends it.
    'products': products
        .map((p) => p.toJson(includeProof: true))
        .toList(growable: false),
    if (lengthCm != null) 'length_cm': lengthCm!.toStringAsFixed(2),
    if (widthCm != null) 'width_cm': widthCm!.toStringAsFixed(2),
    if (heightCm != null) 'height_cm': heightCm!.toStringAsFixed(2),
    'title': title,
    'handling_notes': handlingNotes,
    'fragile': fragile,
    'item_photo_media_id': itemPhotoMediaId,
    if (targetTravelerId != null) 'target_traveler_id': targetTravelerId,
    ...acknowledgements.toJson(),
  };
}

/// A created request, plus the posting payment obligation that came with it.
class CreatedRequest {
  const CreatedRequest({
    required this.request,
    this.postingDeposit,
    this.pricing,
  });

  final DeliveryRequest request;

  /// The posting payment order summary. This key exists **only** on the create
  /// response.
  final PaymentOrder? postingDeposit;

  /// The fixed posting price frozen with the order.
  final PostingPrice? pricing;
}

class RequestRepository {
  const RequestRepository(this._api);

  final ApiClient _api;

  Future<List<DeliveryRequest>> mine({
    RequestStatus? status,
    CancelToken? cancelToken,
  }) async {
    // Every page: a traveller's own journeys and a sender's own requests are
    // what Home and Deliveries are built from, and stopping at the first page
    // hid everything older (K5).
    final rows = await _api.getAllPages(
      '/api/parcels',
      query: {if (status != null) 'status': _statusWire(status)},
      cancelToken: cancelToken,
    );
    return _parse(rows);
  }

  Future<DeliveryRequest> byId(int id, {CancelToken? cancelToken}) async =>
      DeliveryRequest.fromJson(
        await _api.getObject('/api/parcels/$id', cancelToken: cancelToken),
      );

  /// The public parcel category tree, optionally filtered to the destination
  /// country of an active delivery place.
  ///
  /// Public: a guest's client reads it with no bearer, like a member's.
  Future<List<ParcelCategory>> categories({
    int? deliveryPlaceId,
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/parcels/categories',
      query: {'delivery_place_id': ?deliveryPlaceId},
      cancelToken: cancelToken,
    );
    return readObjectList(
      body['categories'],
    ).map(ParcelCategory.fromJson).toList(growable: false);
  }

  /// Prices a draft parcel's fixed posting price.
  Future<PostingPrice> quotePricingDraft({
    required int pickupPlaceId,
    required int deliveryPlaceId,
    required List<ParcelProduct> products,
    double? lengthCm,
    double? widthCm,
    double? heightCm,
    required DateTime readyWindowEnd,
    required DateTime deadlineAt,
    CancelToken? cancelToken,
  }) async => PostingPrice.fromJson(
    await _api.postObject(
      '/api/parcels/pricing-quote',
      body: {
        'pickup_place_id': pickupPlaceId,
        'delivery_place_id': deliveryPlaceId,
        'products': products.map((p) => p.toJson()).toList(growable: false),
        if (lengthCm != null) 'length_cm': lengthCm.toStringAsFixed(2),
        if (widthCm != null) 'width_cm': widthCm.toStringAsFixed(2),
        if (heightCm != null) 'height_cm': heightCm.toStringAsFixed(2),
        'ready_window_end': readyWindowEnd.toUtc().toIso8601String(),
        'deadline_at': deadlineAt.toUtc().toIso8601String(),
      },
      cancelToken: cancelToken,
    ),
  );

  /// Fetches the frozen price, boost, payment, deadline state and permitted
  /// actions for an existing request.
  Future<RequestPricing> requestPricing(
    int requestId, {
    CancelToken? cancelToken,
  }) async => RequestPricing.fromJson(
    await _api.getObject(
      '/api/parcels/$requestId/pricing',
      cancelToken: cancelToken,
    ),
  );

  Future<CreatedRequest> create(
    DeliveryRequestDraft draft, {
    required String idempotencyKey,
  }) async {
    final body = await _api.postObject(
      '/api/parcels/delivery/v1',
      body: {...draft.toJson(), 'idempotency_key': idempotencyKey},
    );
    final deposit = readObject(body['posting_deposit']);
    final pricing = readObject(body['pricing']);
    return CreatedRequest(
      request: DeliveryRequest.fromJson(body),
      postingDeposit: deposit == null ? null : PaymentOrder.fromJson(deposit),
      pricing: pricing == null ? null : PostingPrice.fromJson(pricing),
    );
  }

  Future<DeliveryRequest> cancel(int id) async => DeliveryRequest.fromJson(
    await _api.postObject('/api/parcels/$id/cancel'),
  );

  /// The sender changes their open parcel's cities, pickup window or deadline.
  /// The server re-validates every field and keeps the price paid.
  Future<DeliveryRequest> update(int id, Map<String, dynamic> changes) async =>
      DeliveryRequest.fromJson(
        await _api.patchObject('/api/parcels/$id', body: changes),
      );

  /// Switches traveler-fit alerts for this open parcel.
  Future<bool> setTravelerAlerts(int requestId, {required bool on}) async {
    final body = await _api.putObject(
      '/api/parcels/$requestId/traveler-alerts',
      body: {'on': on},
    );
    return readBool(body['traveler_alerts']);
  }

  /// Uploads the required item photo *before* the request exists.
  ///
  /// The order is the guarantee. Creating the request first and uploading
  /// afterwards would leave a live, discoverable request with no photo every
  /// time the second call failed — and on this corridor the second call fails
  /// often. Staging first means a failed upload costs the sender a retry and
  /// nothing else: there is no request yet to be broken.
  ///
  /// [idempotencyKey] identifies the *file*, not the attempt, so a retry after
  /// a timeout re-attaches to the row the first attempt may already have
  /// written instead of leaving an orphan behind for every dropped
  /// connection. The content type is stated rather than inferred, because a
  /// gallery can hand back a path with no extension at all.
  Future<ParcelMedia> stageItemPhoto({
    required String filePath,
    required String fileName,
    String? contentType,
    String? idempotencyKey,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async => ParcelMedia.fromJson(
    await _api.upload(
      '/api/parcels/media',
      form: FormData.fromMap({
        'idempotency_key': ?idempotencyKey,
        'photo': await MultipartFile.fromFile(
          filePath,
          filename: fileName,
          contentType: contentType == null
              ? null
              : DioMediaType.parse(contentType),
        ),
      }),
      onProgress: onProgress,
      cancelToken: cancelToken,
    ),
  );

  /// The largest product proof the server accepts (10 MiB).
  static const _maxProductProofBytes = 10 * 1024 * 1024;

  /// Stages the proof file for one envelope product *before* the request
  /// exists, and returns only its id for [ParcelProduct.proofId].
  ///
  /// The server accepts JPEG, PNG and PDF up to 10 MiB. The type is sniffed
  /// from the bytes and the upload is declared by that, never by the file
  /// name; nothing about the file or its storage is logged or returned.
  Future<int> stageProductProof({
    required XFile file,
    CancelToken? cancelToken,
  }) async {
    if (await file.length() > _maxProductProofBytes) {
      throw ApiException(
        kind: ApiFailureKind.validation,
        code: ApiErrorCode.proofFileTooLarge,
      );
    }
    final bytes = await file.readAsBytes();
    final mediaType = _productProofMediaType(bytes);
    if (mediaType == null) {
      throw ApiException(
        kind: ApiFailureKind.validation,
        code: ApiErrorCode.proofMediaTypeUnsupported,
      );
    }
    final body = await _api.upload(
      '/api/parcels/proofs',
      form: FormData.fromMap({
        'file': MultipartFile.fromBytes(
          bytes,
          filename: _productProofName(mediaType),
          contentType: DioMediaType.parse(mediaType),
        ),
      }),
      cancelToken: cancelToken,
    );
    final id = readInt(body['id']) ?? readInt(body['proof_id']);
    if (id == null || id <= 0) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'POST /api/parcels/proofs returned no valid id.',
      );
    }
    return id;
  }

  static String? _productProofMediaType(List<int> bytes) {
    final image = sniffImageType(bytes);
    if (image == 'image/jpeg' || image == 'image/png') return image;
    const pdf = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
    if (bytes.length >= pdf.length) {
      var matches = true;
      for (var i = 0; i < pdf.length && matches; i++) {
        matches = bytes[i] == pdf[i];
      }
      if (matches) return 'application/pdf';
    }
    return null;
  }

  static String _productProofName(String mediaType) => switch (mediaType) {
    'image/png' => 'proof.png',
    'application/pdf' => 'proof.pdf',
    _ => 'proof.jpg',
  };

  /// A short-lived signed URL for one parcel photo.
  ///
  /// The bucket is private and its object keys never leave the server, so
  /// this is the only route to the bytes. The URL expires in minutes, which
  /// is why it is fetched when the image is about to be shown rather than
  /// cached alongside the request. [small] asks for the copy lists draw.
  Future<String> photoUrl({
    required int requestId,
    required int mediaId,
    bool small = false,
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/parcels/$requestId/media/$mediaId/url',
      query: small ? const {'size': 'small'} : null,
      cancelToken: cancelToken,
    );
    return (body['url'] as String?) ?? '';
  }

  static List<DeliveryRequest> _parse(List<dynamic> rows) => rows
      .whereType<Map>()
      .map((r) => DeliveryRequest.fromJson(Map<String, dynamic>.from(r)))
      .toList(growable: false);

  static String _statusWire(RequestStatus status) => switch (status) {
    RequestStatus.awaitingDeposit => 'awaiting_deposit',
    RequestStatus.pendingApproval => 'pending_approval',
    RequestStatus.inTransit => 'in_transit',
    _ => status.name,
  };
}

// ---------------------------------------------------------------------------
// Matching: discovery, quoting, negotiation
// ---------------------------------------------------------------------------

class MatchingRepository {
  const MatchingRepository(this._api);

  final ApiClient _api;

  /// One page of Find Travelers — the frozen J4 contract.
  ///
  /// Every row already carries the Traveler's name, rating and delivery history, so
  /// rendering a list costs exactly one request no matter how many candidates
  /// come back.
  ///
  /// `sort` and `offset` are the server's vocabulary, not the client's: an
  /// unrecognised sort is a `400` rather than a silent reorder, and the next
  /// offset comes from the response instead of being computed here.
  Future<FindTravelersPage> findTravelers({
    required int parcelId,
    int? limit,
    int? offset,
    String? sort,
    CancelToken? cancelToken,
  }) async => FindTravelersPage.fromJson(
    await _api.getObject(
      '/api/matches/find-travelers',
      query: {
        'parcel_id': parcelId,
        'limit': ?limit,
        'offset': ?offset,
        'sort': ?sort,
      },
      cancelToken: cancelToken,
    ),
  );

  /// Requests compatible with one of my journeys. Traveller-only. Carries the
  /// minimum reward but deliberately **no** recommendation.
  Future<DiscoveryResults> compatibleRequests({
    required int journeyId,
    CancelToken? cancelToken,
  }) async => DiscoveryResults.fromJson(
    await _api.getObject(
      '/api/matches/compatible-requests',
      query: {'journey_id': journeyId},
      cancelToken: cancelToken,
    ),
  );

  /// A price for one request/journey pair. Sender-only.
  ///
  /// An incompatible pair is a `409` carrying `rejection_codes`, surfaced as an
  /// [ApiException] rather than as a null return, so the caller can explain
  /// *why* rather than showing an empty screen.
  Future<DiscoveryCandidate> quote({
    required int parcelId,
    required int journeyId,
  }) async => DiscoveryCandidate.fromJson(
    await _api.postObject(
      '/api/matches/quote',
      body: {'parcel_id': parcelId, 'journey_id': journeyId},
    ),
  );

  /// The sender proposes at the fixed price. Always the first move in V1.
  ///
  /// The leg range must be exactly what discovery returned — the server
  /// recomputes it and refuses a mismatch with `invalid_leg_range` rather than
  /// silently accepting a different sub-route. The server sets the reward.
  Future<Offer> propose({
    required int parcelId,
    required int journeyId,
    required int startLegId,
    required int endLegId,
    String note = '',
  }) async => Offer.fromJson(
    await _api.postObject(
      '/api/matches/propose',
      body: {
        'parcel_id': parcelId,
        'journey_id': journeyId,
        'start_leg_id': startLegId,
        'end_leg_id': endLegId,
        'note': note,
      },
    ),
  );

  /// Confirm only the projected payout the traveler just saw.
  Future<void> confirmTotal(int offerId, Money shownTotal) async {
    await _api.postObject(
      '/api/offers/$offerId/confirm-total',
      body: {'traveler_total_minor': shownTotal.minorUnits},
    );
  }

  /// Accepting creates the Deal, which arrives in `payment_required`.
  ///
  /// Idempotent server-side: accepting an already-accepted offer returns the
  /// existing Deal rather than failing.
  ///
  /// The total this side was shown goes back with the request. A pending
  /// offer's Boost is not frozen until acceptance, so the server re-derives
  /// that side's total under lock and refuses with `offer_economics_changed`
  /// if it moved — the Deal can only ever freeze the number on screen.
  Future<Deal> accept(
    int offerId, {
    Money? shownTravelerTotal,
    Money? shownSenderTotal,
  }) async => Deal.fromJson(
    await _api.postObject(
      '/api/offers/$offerId/accept',
      body: {
        if (shownTravelerTotal != null)
          'traveler_total_minor': shownTravelerTotal.minorUnits,
        if (shownSenderTotal != null)
          'sender_total_with_boost_minor': shownSenderTotal.minorUnits,
      },
    ),
  );

  /// Declines a waiting offer. A decline closes this parcel and trip.
  Future<Offer> decline(int offerId) async =>
      Offer.fromJson(await _api.postObject('/api/offers/$offerId/decline'));

  Future<Offer> withdraw(int offerId) async =>
      Offer.fromJson(await _api.postObject('/api/offers/$offerId/withdraw'));

  Future<List<Match>> matches({
    String? role,
    MatchStatus? status,
    CancelToken? cancelToken,
  }) async {
    final rows = await _api.getAllPages(
      '/api/matches',
      query: {
        'role': ?role,
        if (status != null) 'status': _matchStatusWire(status),
      },
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Match.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  Future<Match> match(int id, {CancelToken? cancelToken}) async =>
      Match.fromJson(
        await _api.getObject('/api/matches/$id', cancelToken: cancelToken),
      );

  static String _matchStatusWire(MatchStatus status) => switch (status) {
    MatchStatus.inTransit => 'in_transit',
    _ => status.name,
  };
}

// ---------------------------------------------------------------------------
// Deals
// ---------------------------------------------------------------------------

class DealRepository {
  const DealRepository(this._api);

  final ApiClient _api;

  /// Paginated, 20 per page.
  Future<List<Deal>> list({
    DealStatus? status,
    ActivityState? activity,
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    final rows = await _api.getList(
      '/api/deals',
      query: {
        if (status != null) 'status': dealStatusWire(status),
        if (activity != null && activity != ActivityState.unknown)
          'activity': activity.wire,
        if (page > 1) 'page': page,
      },
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Deal.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// Every Deal that is still live, plus delivered ones whose review window
  /// may be open: the bounded set Home, "needs you" and active Deliveries are
  /// derived from. Each row carries the server's `attention` flags, so no
  /// per-Deal detail read is needed to know what waits on this user (K5).
  Future<List<Deal>> current({CancelToken? cancelToken}) async {
    final rows = await _api.getAllPages(
      '/api/deals',
      query: {'scope': 'current'},
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Deal.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// One page of finished Deals — completed or cancelled — newest first.
  ///
  /// History grows without bound, so it is read a page at a time as the user
  /// scrolls rather than all at once.
  Future<DealPage> historyPage({
    required int page,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    final result = await _api.getListPage(
      '/api/deals',
      query: {
        'scope': 'history',
        'page_size': pageSize,
        if (page > 1) 'page': page,
      },
      cancelToken: cancelToken,
    );
    return DealPage(
      deals: result.rows
          .whereType<Map>()
          .map((r) => Deal.fromJson(Map<String, dynamic>.from(r)))
          .toList(growable: false),
      hasNext: result.hasNext,
    );
  }

  /// Exact server-side count for a filtered Deal set. Unlike [list], this
  /// keeps the paginated envelope's authoritative `count` instead of
  /// inferring activity from the first 20 rows.
  Future<int> count({
    DealStatus? status,
    ActivityState? activity,
    CancelToken? cancelToken,
  }) async {
    final page = await _api.getObject(
      '/api/deals',
      query: {
        if (status != null) 'status': dealStatusWire(status),
        if (activity != null && activity != ActivityState.unknown)
          'activity': activity.wire,
      },
      cancelToken: cancelToken,
    );
    final count = readInt(page['count']);
    if (count == null || count < 0) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'GET /api/deals returned no valid count.',
      );
    }
    return count;
  }

  /// The aggregate: terms, allocations, recipient, handover, protection,
  /// dispute, cancellation availability and ratings in one call.
  Future<Deal> byId(int id, {CancelToken? cancelToken}) async => Deal.fromJson(
    await _api.getObject('/api/deals/$id', cancelToken: cancelToken),
  );

  /// Sender-only, and only while funded and before pickup.
  ///
  /// [communicationLanguage] is the language of the recipient's delivery-code
  /// email. Omitting it is meaningful on the server, not merely tolerated: a
  /// new recipient inherits the sender's stored preference and an existing one
  /// keeps whatever is already stored. The screen therefore sends a value only
  /// when it has an authoritative one to send.
  Future<Deal> setRecipient({
    required int dealId,
    required String fullName,
    required String email,
    String phone = '',
    String deliveryNote = '',
    CommunicationLanguage? communicationLanguage,
  }) async {
    final body = await _api.putObject(
      '/api/deals/$dealId/recipient',
      body: {
        'full_name': fullName.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'delivery_note': deliveryNote,
        if (communicationLanguage != null)
          'communication_language': communicationLanguage.wire,
      },
    );
    return Deal.fromJson(
      Map<String, dynamic>.from(body['deal'] as Map? ?? const {}),
    );
  }

  /// The latest new times that touched this parcel, for its sender. `null`
  /// when none ever did.
  Future<SenderScheduleChange?> scheduleChange(
    int dealId, {
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/deals/$dealId/schedule-change',
      cancelToken: cancelToken,
    );
    return SenderScheduleChange.maybe(dealId, body['change']);
  }

  /// The sender's answer. May be changed while the change waits.
  Future<SenderScheduleChange?> answerScheduleChange(
    int dealId, {
    required bool accept,
  }) async {
    final body = await _api.postObject(
      '/api/deals/$dealId/schedule-change/${accept ? 'accept' : 'decline'}',
    );
    return SenderScheduleChange.maybe(dealId, body['change']);
  }

  /// What cancelling would cost, before the user commits to it.
  ///
  /// Returns `200` even when cancellation is refused — the refusal is the
  /// thing the user needs to read.
  Future<CancellationQuote> cancellationQuote(
    int dealId, {
    CancelToken? cancelToken,
  }) async => CancellationQuote.fromJson(
    await _api.getObject(
      '/api/deals/$dealId/cancellation',
      cancelToken: cancelToken,
    ),
  );

  /// One endpoint, two policies. The server decides which applies from the
  /// Deal's own status; the client does not choose.
  Future<({Deal deal, CancellationOutcome outcome})> cancel({
    required int dealId,
    String? reason,
  }) async {
    final body = await _api.postObject(
      '/api/deals/$dealId/cancel',
      body: {if (reason != null && reason.isNotEmpty) 'reason': reason},
    );
    return (
      deal: Deal.fromJson(
        Map<String, dynamic>.from(body['deal'] as Map? ?? const {}),
      ),
      outcome: CancellationOutcome.fromJson(body),
    );
  }
}

String dealStatusWire(DealStatus status) => switch (status) {
  DealStatus.offerAccepted => 'offer_accepted',
  DealStatus.paymentRequired => 'payment_required',
  DealStatus.pickupReady => 'pickup_ready',
  DealStatus.pickedUp => 'picked_up',
  DealStatus.inTransit => 'in_transit',
  DealStatus.deliveryReady => 'delivery_ready',
  DealStatus.deliveryConfirmed => 'delivery_confirmed',
  DealStatus.protectionWindow => 'protection_window',
  DealStatus.paymentFailed => 'payment_failed',
  DealStatus.partiallyRefunded => 'partially_refunded',
  _ => status.name,
};

// ---------------------------------------------------------------------------
// Handover
// ---------------------------------------------------------------------------

class HandoverRepository {
  const HandoverRepository(this._api);

  final ApiClient _api;

  /// The same shape reaches both parties; only the permission booleans differ.
  Future<HandoverState> state(int dealId, {CancelToken? cancelToken}) async {
    final json = await _api.getObject(
      '/api/deals/$dealId/handover',
      cancelToken: cancelToken,
    );
    return HandoverState.maybe(json)!;
  }

  /// **Sender only.** A traveller calling this receives `403 not_authorized`.
  ///
  /// The returned plaintext is transient: it belongs in screen state for as
  /// long as the sender is looking at it and nowhere else. Never persist it,
  /// never log it, never put it in an analytics event.
  Future<RevealedCode> revealPickupCode(int dealId) async =>
      RevealedCode.fromJson(
        await _api.getObject('/api/deals/$dealId/handover/pickup-code'),
      );

  /// **Sender only**, and refused with `delivery_code_buffer_open` until the
  /// server's own 30-minute window has elapsed.
  ///
  /// There is no traveller equivalent of this method anywhere in the app, and
  /// there must never be one.
  Future<RevealedCode> revealDeliveryCode(int dealId) async =>
      RevealedCode.fromJson(
        await _api.getObject('/api/deals/$dealId/handover/delivery-code'),
      );

  Future<RevealedCode> rotatePickupCode(int dealId) async =>
      RevealedCode.fromJson(
        await _api.postObject('/api/deals/$dealId/handover/pickup-code/rotate'),
      );

  Future<RevealedCode> rotateDeliveryCode(int dealId) async =>
      RevealedCode.fromJson(
        await _api.postObject(
          '/api/deals/$dealId/handover/delivery-code/rotate',
        ),
      );

  /// **Traveller only.** The code came from the sender, in person.
  Future<HandoverSubmission> submitPickupCode({
    required int dealId,
    required String code,
  }) async => HandoverSubmission.fromJson(
    await _api.postObject(
      '/api/deals/$dealId/handover/pickup',
      body: {'code': code},
    ),
  );

  /// **Traveller only.** The code came from the recipient, at the door.
  Future<HandoverSubmission> submitDeliveryCode({
    required int dealId,
    required String code,
  }) async => HandoverSubmission.fromJson(
    await _api.postObject(
      '/api/deals/$dealId/handover/delivery',
      body: {'code': code},
    ),
  );

  /// **Traveller only.** Declares a different parcel at pickup with a new photo
  /// and only the fields that changed.
  Future<PickupDifference> declareDifference({
    required int dealId,
    required String photoPath,
    String? photoFileName,
    bool packaging = false,
    int? items,
    double? weightKg,
    String? category,
    String? subcategory,
    CancelToken? cancelToken,
  }) async {
    final contentType =
        sniffImageType(await readHead(photoPath)) ?? 'image/jpeg';
    final name = (photoFileName != null && photoFileName.isNotEmpty)
        ? photoFileName
        : 'photo.${extensionFor(contentType)}';
    final form = FormData.fromMap({
      'photo': await MultipartFile.fromFile(
        photoPath,
        filename: name,
        contentType: DioMediaType.parse(contentType),
      ),
      if (packaging) 'packaging': 'true',
      if (items != null) 'items': '$items',
      if (weightKg != null) 'weight_kg': weightKg.toStringAsFixed(2),
      if (category != null && category.isNotEmpty) 'category': category,
      if (subcategory != null && subcategory.isNotEmpty)
        'subcategory': subcategory,
      'agreed': 'true',
    });
    final body = await _api.upload(
      '/api/deals/$dealId/handover/difference',
      form: form,
      cancelToken: cancelToken,
    );
    final diff = PickupDifference.maybe(body['difference']);
    if (diff == null) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'The pickup difference was not returned.',
      );
    }
    return diff;
  }

  /// **Sender only.** Confirms or declines the parcel in the traveler's photo.
  Future<PickupDifference> answerDifference({
    required int dealId,
    required int differenceId,
    required bool confirm,
  }) async {
    final body = await _api.postObject(
      '/api/deals/$dealId/handover/difference/$differenceId/answer',
      body: {'confirm': confirm},
    );
    final diff = PickupDifference.maybe(body['difference']);
    if (diff == null) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'The pickup difference was not returned.',
      );
    }
    return diff;
  }

  /// **Traveller only.** Withdraws a waiting different-parcel declaration.
  Future<PickupDifference?> withdrawDifference({
    required int dealId,
    required int differenceId,
  }) async {
    final body = await _api.postObject(
      '/api/deals/$dealId/handover/difference/$differenceId/withdraw',
    );
    return PickupDifference.maybe(body['difference']);
  }

  /// Short-lived signed URL for the difference photo. Never stored or logged.
  Future<String> differencePhotoUrl({
    required int dealId,
    required int differenceId,
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/deals/$dealId/handover/difference/$differenceId/photo',
      cancelToken: cancelToken,
    );
    final url = body['url'];
    if (url is! String || url.isEmpty) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'The difference photo URL was missing.',
      );
    }
    return url;
  }
}

// ---------------------------------------------------------------------------
// Payments
// ---------------------------------------------------------------------------

class PaymentRepository {
  const PaymentRepository(this._api);

  final ApiClient _api;

  Future<ProvidersView> providers({CancelToken? cancelToken}) async =>
      ProvidersView.fromJson(
        await _api.getObject(
          '/api/payments/providers',
          cancelToken: cancelToken,
        ),
      );

  Future<List<PaymentOrder>> orders({
    PaymentPurpose? purpose,
    PaymentOrderStatus? status,
    CancelToken? cancelToken,
  }) async {
    final rows = await _api.getList(
      '/api/payments/orders',
      query: {
        if (purpose != null) 'purpose': _purposeWire(purpose),
        if (status != null) 'status': _orderStatusWire(status),
      },
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => PaymentOrder.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// The authoritative post-redirect poll.
  ///
  /// A provider's return URL proves nothing. This is what a "confirming your
  /// payment" screen reads until `status` flips or the attempt dies.
  Future<PaymentOrder> order(
    String reference, {
    CancelToken? cancelToken,
  }) async => PaymentOrder.fromJson(
    await _api.getObject(
      '/api/payments/orders/$reference',
      cancelToken: cancelToken,
    ),
  );

  /// Opens a hosted checkout. The response carries a `checkout_url` and
  /// nothing else usable — there is no client secret and no embedded form.
  ///
  /// Amounts, currencies and rates are **not** sent: the server rejects the
  /// whole request if any of them appear. It is told where the phone is, which
  /// decides the money a card is charged in, and [payInEuros] when this payer
  /// reads prices in euros.
  ///
  /// [restart] asks the server to close the payer's open checkout at its
  /// provider and open a fresh one, or refuse — the payer's explicit way out
  /// of a session they cannot finish.
  Future<PaymentAttempt> checkout({
    required String reference,
    required PaymentProviderId provider,
    required bool payInEuros,
    bool restart = false,
  }) async => PaymentAttempt.fromJson(
    await _api.postObject(
      '/api/payments/orders/$reference/checkout',
      body: {
        'provider': provider.wire,
        'time_zone': await deviceTimeZone(),
        'pay_in_euros': payInEuros,
        if (restart) 'restart': true,
      },
    ),
    includeCheckoutUrl: true,
  );

  /// The sender's current "someone else can pay" link for this obligation.
  ///
  /// A read: it issues nothing and changes nothing. This is what the sheet
  /// opens on, so looking at the link again can never break the one a relative
  /// is already holding.
  Future<GuestPaymentLink> guestLink(
    String reference, {
    CancelToken? cancelToken,
  }) async => GuestPaymentLink.fromJson(
    await _api.getObject(
      '/api/payments/orders/$reference/guest-link',
      cancelToken: cancelToken,
    ),
  );

  /// Shares a link so somebody else can pay this obligation.
  ///
  /// Hands back the live link when there is one the server can show again
  /// (`reused`), and issues a new one otherwise — which retires any previous
  /// link (`reissued`). The server refuses while a payer is mid-checkout.
  ///
  /// [communicationLanguage] is the language of the guest payer's receipt. The
  /// server snapshots it onto the link at issue time, so a later change to the
  /// owner's own preference cannot rewrite a message already owed. Omitting it
  /// tells the server to snapshot the owner's resolved preference, which is
  /// the correct behaviour when the caller has no more specific instruction.
  Future<GuestPaymentLink> createGuestLink({
    required String reference,
    String label = '',
    CommunicationLanguage? communicationLanguage,
  }) async => GuestPaymentLink.fromJson(
    await _api.postObject(
      '/api/payments/orders/$reference/guest-link',
      body: {
        if (label.isNotEmpty) 'label': label,
        if (communicationLanguage != null)
          'communication_language': communicationLanguage.wire,
      },
    ),
  );

  /// Stops the live link. Answers with the link's state afterwards; refused
  /// with `guest_checkout_in_progress` while someone is paying with it.
  Future<GuestPaymentLink> revokeGuestLink(String reference) async =>
      GuestPaymentLink.fromJson(
        await _api.postObject(
          '/api/payments/orders/$reference/guest-link/revoke',
        ),
      );

  /// The same status and checkout options as the public guest payment page.
  Future<GuestPaymentView> guestView(String token) async =>
      GuestPaymentView.fromJson(
        await _api.getObject('/pay/guest/$token', query: {'format': 'json'}),
      );

  /// Starts the anonymous hosted checkout. The email is a receipt destination
  /// only; it never becomes a ShipTrip identity and does not expand guest
  /// permissions. The server requires it when transactional email is enabled.
  ///
  /// `accept_terms` is the screen's required box: it records the payer's
  /// 18-or-older declaration and acceptance of the published Terms for this
  /// link, and the server refuses the checkout without it.
  Future<GuestCheckout> guestCheckout({
    required String token,
    required PaymentProviderId provider,
    required bool payInEuros,
    String? email,
  }) async => GuestCheckout.fromJson(
    await _api.postObject(
      '/api/payments/guest/$token/checkout',
      body: {
        'provider': provider.wire,
        'time_zone': await deviceTimeZone(),
        'pay_in_euros': payInEuros,
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        'accept_terms': true,
      },
    ),
  );

  Future<PostingPaymentState> postingPayment(
    int requestId, {
    CancelToken? cancelToken,
  }) async => PostingPaymentState.fromJson(
    await _api.getObject(
      '/api/parcels/$requestId/posting-deposit',
      cancelToken: cancelToken,
    ),
  );

  /// The Deal's balance obligation.
  ///
  /// There is no POST here: paying goes through [checkout] against the
  /// returned order's reference. The traveller's copy is deliberately reduced
  /// to a status only, which [viewerIsTraveler] records so no screen misreads
  /// the absence of attempts as "never attempted".
  Future<DealPaymentState> dealPayment(
    int dealId, {
    required bool viewerIsTraveler,
    CancelToken? cancelToken,
  }) async => DealPaymentState.fromJson(
    await _api.getObject(
      '/api/deals/$dealId/payment',
      cancelToken: cancelToken,
    ),
    viewerIsTraveler: viewerIsTraveler,
  );

  Future<List<Payout>> payouts({
    PayoutStatus? status,
    CancelToken? cancelToken,
  }) async {
    final rows = await _api.getList(
      '/api/payouts',
      query: {if (status != null) 'status': _payoutStatusWire(status)},
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Payout.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// H6A Payout Methods summary.
  Future<PayoutMethodsSummary> payoutMethods({
    CancelToken? cancelToken,
  }) async => PayoutMethodsSummary.fromJson(
    await _api.getObject('/api/payouts/methods', cancelToken: cancelToken),
  );

  /// Atomic preference update (EUR only, DZD only, both).
  Future<PayoutMethodsSummary> updatePayoutPreference({
    required PayoutPreference preference,
    required int eurRevision,
    required int dzdRevision,
    String? country,
    String consentPolicy = 'payout_profile_v1',
  }) async => PayoutMethodsSummary.fromJson(
    await _api.patchObject(
      '/api/payouts/methods',
      body: {
        'preference': preference.wire,
        'eur_revision': eurRevision,
        'dzd_revision': dzdRevision,
        if (country != null && country.isNotEmpty) 'country': country,
        'consent_policy': consentPolicy,
      },
    ),
  );

  /// Stripe Connect onboarding / resume link.
  Future<({String onboardingUrl, DateTime? expiresAt, EurPayoutMethod? method})>
  startStripeOnboarding({String? country}) async {
    final body = await _api.postObject(
      '/api/payouts/methods/stripe/onboarding',
      body: {if (country != null && country.isNotEmpty) 'country': country},
    );
    return (
      onboardingUrl: readText(body['onboarding_url']),
      expiresAt: readDate(body['expires_at']),
      method: EurPayoutMethod.maybe(readObject(body['method'])?['mobile']),
    );
  }

  /// Stripe Express Dashboard single-use access.
  Future<String> openStripeDashboard() async {
    final body = await _api.postObject(
      '/api/payouts/methods/stripe/dashboard',
      body: const {},
    );
    return readText(body['dashboard_url']);
  }

  /// Re-reads authoritative account state from Stripe.
  Future<EurPayoutMethod?> refreshStripeReadiness() async {
    final body = await _api.postObject(
      '/api/payouts/methods/stripe/refresh',
      body: const {},
    );
    return EurPayoutMethod.maybe(readObject(body['method'])?['mobile']);
  }

  /// Upload crossed-cheque proof image.
  Future<String> uploadPayoutProof({
    required String filePath,
    required String fileName,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final form = FormData.fromMap({
      'image': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    final body = await _api.upload(
      '/api/payouts/proofs',
      form: form,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    return readText(body['reference']);
  }

  /// Upload a PDF bank document for the manual EUR payout profile.
  ///
  /// The caller holds the validated bytes until submit; the content type is
  /// stated explicitly and the server sniffs the contents itself.
  Future<String> uploadEurBankPdf(Uint8List bytes) async {
    final body = await _api.upload(
      '/api/payouts/proofs',
      form: FormData.fromMap({
        'image': MultipartFile.fromBytes(
          bytes,
          filename: 'bank_document.pdf',
          contentType: DioMediaType('application', 'pdf'),
        ),
      }),
    );
    return readText(body['reference']);
  }

  /// Submit DZD profile configuration or replacement.
  /// Exactly six product inputs: firstName, lastName, ccpNumber, ccpKey, rip, proofReference.
  /// NO NIP.
  Future<Map<String, dynamic>> submitDzdProfile({
    required int expectedRevision,
    required String firstName,
    required String lastName,
    required String ccpNumber,
    required String ccpKey,
    required String rip,
    required String proofReference,
    String consentPolicy = 'payout_profile_v1',
  }) async {
    return await _api.postObject(
      '/api/payouts/profiles/dzd',
      body: {
        'expected_revision': expectedRevision,
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'ccp_number': ccpNumber.trim(),
        'ccp_key': ccpKey.trim(),
        'rip': rip.trim(),
        'proof_reference': proofReference.trim(),
        'consent_policy': consentPolicy,
      },
    );
  }

  /// Submit manual EUR bank details for review.
  Future<Map<String, dynamic>> submitEurManualProfile({
    required int expectedRevision,
    required String firstName,
    required String lastName,
    required String bankCountry,
    required String iban,
    required String bic,
    required String bankName,
    required String proofReference,
    String consentPolicy = 'payout_profile_v1',
  }) async {
    return await _api.postObject(
      '/api/payouts/profiles/eur-manual',
      body: {
        'expected_revision': expectedRevision,
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'bank_country': bankCountry.trim().toUpperCase(),
        'iban': iban.trim(),
        'bic': bic.trim(),
        'bank_name': bankName.trim(),
        'proof_reference': proofReference.trim(),
        'consent_policy': consentPolicy,
      },
    );
  }

  /// Paginated payout history list using H6A bounded pagination.
  Future<PayoutHistoryPage> payoutHistoryPaginated({
    int page = 1,
    int pageSize = 30,
    PayoutStatus? status,
    CancelToken? cancelToken,
  }) async {
    final body = await _api.getObject(
      '/api/payouts',
      query: {
        'page': page,
        'page_size': pageSize,
        if (status != null) 'status': _payoutStatusWire(status),
      },
      cancelToken: cancelToken,
    );
    return PayoutHistoryPage.fromJson(body);
  }

  Future<void> confirmPayoutDestination(
    String reference,
    PayoutDestinationChange change,
  ) async {
    await _api.postObject(
      '/api/payouts/$reference/confirm-destination',
      body: {
        'version_id': change.versionId,
        'expected_state_version': change.expectedStateVersion,
      },
    );
  }

  /// Single payout detail from `GET /api/payouts/<public UUID>`.
  Future<PayoutMobile> payoutDetail(
    String reference, {
    CancelToken? cancelToken,
  }) async => PayoutMobile.fromJson(
    await _api.getObject('/api/payouts/$reference', cancelToken: cancelToken),
  );

  static String _purposeWire(PaymentPurpose purpose) => switch (purpose) {
    PaymentPurpose.postingDeposit => 'posting_deposit',
    PaymentPurpose.dealBalance => 'deal_balance',
    PaymentPurpose.boost => 'boost',
    PaymentPurpose.unknown => '',
  };

  static String _orderStatusWire(PaymentOrderStatus status) => switch (status) {
    PaymentOrderStatus.partiallyPaid => 'partially_paid',
    PaymentOrderStatus.refundPending => 'refund_pending',
    PaymentOrderStatus.partiallyRefunded => 'partially_refunded',
    _ => status.name,
  };

  static String _payoutStatusWire(PayoutStatus status) => switch (status) {
    PayoutStatus.notEligible => 'not_eligible',
    _ => status.name,
  };
}

// ---------------------------------------------------------------------------
// Problem reports
// ---------------------------------------------------------------------------

class ProblemRepository {
  const ProblemRepository(this._api);

  final ApiClient _api;

  /// Both people read every report on their delivery, and the server says
  /// which kinds can be reported now.
  Future<DealProblems> forDeal(int dealId, {CancelToken? cancelToken}) async {
    final body = await _api.getObject(
      '/api/deals/$dealId/problems',
      cancelToken: cancelToken,
    );
    final problems = DealProblems.fromJson(body);
    // The sheet uses the deal ID from this read for both report and photo.
    if (problems.dealId != dealId) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'The problem list did not match the delivery.',
      );
    }
    return problems;
  }

  /// Repeating a report returns the existing one. A different claim or
  /// refusal reason must be reviewed instead of overwriting the first.
  Future<ShipmentProblem?> report({
    required int dealId,
    required ProblemKind kind,
    String note = '',
    int? claimEurCents,
    RefusalReason? refusalReason,
  }) async {
    final body = await _api.postObject(
      '/api/deals/$dealId/problems',
      body: {
        'kind': kind.wire,
        'note': note.trim(),
        'claim_eur_cents': ?claimEurCents,
        if (refusalReason != null) 'refusal_reason': refusalReason.wire,
      },
    );
    final row = readObject(body['problem']);
    return row == null ? null : ShipmentProblem.maybe(row);
  }

  Future<void> addPhoto({
    required int dealId,
    required int problemId,
    required Uint8List bytes,
    required String type,
  }) async {
    final body = await _api.upload(
      '/api/deals/$dealId/problems/$problemId/photo',
      form: FormData.fromMap({
        'photo': MultipartFile.fromBytes(
          bytes,
          filename: 'photo.${extensionFor(type)}',
          contentType: DioMediaType.parse(type),
        ),
      }),
    );
    _checkPhotoReceipt(body, problemId);
  }

  /// Uploads a problem photo straight from disk so large camera files are not
  /// buffered in Dart memory.
  Future<void> addPhotoFile({
    required int dealId,
    required int problemId,
    required String filePath,
    String? fileName,
  }) async {
    final type = sniffImageType(await readHead(filePath)) ?? 'image/jpeg';
    final name = (fileName != null && fileName.isNotEmpty)
        ? fileName
        : 'photo.${extensionFor(type)}';
    final body = await _api.upload(
      '/api/deals/$dealId/problems/$problemId/photo',
      form: FormData.fromMap({
        'photo': await MultipartFile.fromFile(
          filePath,
          filename: name,
          contentType: DioMediaType.parse(type),
        ),
      }),
    );
    _checkPhotoReceipt(body, problemId);
  }

  static void _checkPhotoReceipt(Map<String, dynamic> body, int problemId) {
    final receipt = readObject(body['problem']);
    if (receipt?['id'] != problemId ||
        receipt?['reported_by_me'] != true ||
        receipt?['has_photo'] != true) {
      throw ApiException(
        kind: ApiFailureKind.malformed,
        code: ApiErrorCode.unknown,
        serverDetail: 'The incident photo was not confirmed.',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Disputes
// ---------------------------------------------------------------------------

class DisputeRepository {
  const DisputeRepository(this._api);

  final ApiClient _api;

  /// Idempotent: a party who already has an active dispute gets that one back.
  Future<Dispute> open({
    required int dealId,
    required DisputeCategory category,
    required String reasonText,
  }) async => Dispute.fromJson(
    await _api.postObject(
      '/api/deals/$dealId/disputes',
      body: {'category': category.wire, 'reason_text': reasonText},
    ),
  );

  /// Both parties see every dispute on the deal — a frozen payout is a fact
  /// about both of them.
  Future<List<Dispute>> forDeal(int dealId, {CancelToken? cancelToken}) async {
    final rows = await _api.getList(
      '/api/deals/$dealId/disputes',
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Dispute.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  Future<Dispute> byId(int id, {CancelToken? cancelToken}) async =>
      Dispute.fromJson(
        await _api.getObject('/api/disputes/$id', cancelToken: cancelToken),
      );

  Future<DisputeEvidence> addText({
    required int disputeId,
    required String text,
  }) async => DisputeEvidence.fromJson(
    await _api.upload(
      '/api/disputes/$disputeId/evidence',
      form: FormData.fromMap({'kind': 'text', 'text': text}),
    ),
  );

  /// The multipart field is literally `file`.
  Future<DisputeEvidence> addPhoto({
    required int disputeId,
    required String filePath,
    required String fileName,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async => DisputeEvidence.fromJson(
    await _api.upload(
      '/api/disputes/$disputeId/evidence',
      form: FormData.fromMap({
        'kind': 'photo',
        'file': await MultipartFile.fromFile(filePath, filename: fileName),
      }),
      onProgress: onProgress,
      cancelToken: cancelToken,
    ),
  );

  /// A signed URL that expires in minutes. Fetched at view time and never
  /// cached.
  Future<EvidenceLink> evidenceUrl({
    required int disputeId,
    required int evidenceId,
  }) async => EvidenceLink.fromJson(
    await _api.getObject('/api/disputes/$disputeId/evidence/$evidenceId/url'),
  );
}

// ---------------------------------------------------------------------------
// Ratings
// ---------------------------------------------------------------------------

class RatingRepository {
  const RatingRepository(this._api);

  final ApiClient _api;

  /// Role, rater and ratee are all derived server-side from the Deal — the
  /// client sends only the review itself.
  Future<Rating> submit({
    required int dealId,
    required int score,
    List<String> tags = const [],
    String comment = '',
  }) async => Rating.fromJson(
    await _api.postObject(
      '/api/deals/$dealId/ratings',
      body: {
        'score': score,
        'tags': tags,
        if (comment.isNotEmpty) 'comment': comment,
      },
    ),
  );

  Future<RatingState> forDeal(int dealId, {CancelToken? cancelToken}) async {
    final json = await _api.getObject(
      '/api/deals/$dealId/ratings',
      cancelToken: cancelToken,
    );
    return RatingState.maybe(json)!;
  }

  /// Ratings I have received, revealed ones only.
  Future<List<Rating>> received({CancelToken? cancelToken}) async {
    final rows = await _api.getList(
      '/api/users/me/ratings',
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => Rating.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// My own rating as the server counts it: the all-time figure on my public
  /// card, with ratings staff removed already left out. The app does no
  /// arithmetic of its own.
  Future<TravelerRating> ownSummary({CancelToken? cancelToken}) async =>
      TravelerRating.fromJson(
        await _api.getObject(
          '/api/users/me/ratings/summary',
          cancelToken: cancelToken,
        ),
      );

  /// Reports a review. A second report of the same review is answered with the
  /// first one's state, so a double tap or a retry is harmless.
  ///
  /// [journeyId] and [requestId] are the Find Travelers context (together or
  /// not at all): they let a sender report a traveler's review while public
  /// listings are off, under the same rule that lets them read it.
  Future<ReportReceipt> report({
    required int ratingId,
    required ReviewReason reason,
    String note = '',
    int? journeyId,
    int? requestId,
  }) async => ReportReceipt.fromJson(
    await _api.postObject(
      '/api/ratings/$ratingId/reports',
      body: {
        'reason': reason.wire,
        if (note.trim().isNotEmpty) 'note': note.trim(),
        if (journeyId != null && requestId != null) ...{
          'journey': journeyId,
          'request': requestId,
        },
      },
    ),
  );
}

// ---------------------------------------------------------------------------
// Support
// ---------------------------------------------------------------------------

class SupportRepository {
  const SupportRepository(this._api);

  final ApiClient _api;

  /// The address the emails already use, or null while the server has none.
  /// A null answer means no support action is shown anywhere.
  Future<String?> email({CancelToken? cancelToken}) async {
    final json = await _api.getObject('/api/support', cancelToken: cancelToken);
    final raw = json['email'];
    final value = raw is String ? raw.trim() : '';
    return value.isEmpty ? null : value;
  }

  /// Summary for the Messages row and support screen header. Marks nothing read.
  Future<SupportChatSummary> chat({CancelToken? cancelToken}) async =>
      SupportChatSummary.fromJson(
        await _api.getObject('/api/support/chat', cancelToken: cancelToken),
      );

  /// One page of support history, oldest first within the page. Reading marks
  /// staff messages as read server-side.
  Future<ChatMessagePage> messages({
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  }) async {
    assert(
      [latest, afterId != null, beforeId != null].where((v) => v).length <= 1,
      'latest, afterId and beforeId are mutually exclusive',
    );
    return ChatMessagePage.fromSupportJson(
      await _api.getObject(
        '/api/support/messages',
        query: {
          if (page > 1 && !latest && afterId == null && beforeId == null)
            'page': page,
          'page_size': pageSize,
          if (latest) 'latest': 1,
          'after_id': ?afterId,
          'before_id': ?beforeId,
        },
        cancelToken: cancelToken,
      ),
    );
  }

  /// Sends JSON for text-only messages and `multipart/form-data` when
  /// [photoPath] is supplied.
  Future<ChatMessage> send({
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    int? dealId,
    CancelToken? cancelToken,
  }) async {
    const path = '/api/support/messages';
    if (photoPath == null) {
      return parseSupportMessage(
        await _api.postObject(
          path,
          body: {
            'body': body,
            'client_message_id': ?clientMessageId,
            'deal_id': ?dealId,
          },
          cancelToken: cancelToken,
        ),
      );
    }
    final contentType =
        sniffImageType(await readHead(photoPath)) ?? 'image/jpeg';
    final name = (photoFileName != null && photoFileName.isNotEmpty)
        ? photoFileName
        : 'photo.${extensionFor(contentType)}';
    final form = FormData.fromMap({
      'photo': await MultipartFile.fromFile(
        photoPath,
        filename: name,
        contentType: DioMediaType.parse(contentType),
      ),
      if (body.isNotEmpty) 'body': body,
      'client_message_id': ?clientMessageId,
      if (dealId != null) 'deal_id': '$dealId',
    });
    return parseSupportMessage(
      await _api.upload(path, form: form, cancelToken: cancelToken),
    );
  }

  /// Answers an evidence offer on the member's own photo message.
  Future<ChatMessage> decideEvidence({
    required int messageId,
    required bool add,
    CancelToken? cancelToken,
  }) async => parseSupportMessage(
    await _api.postObject(
      '/api/support/messages/$messageId/evidence',
      body: {'add': add},
      cancelToken: cancelToken,
    ),
  );
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

/// The bell's unread count and the unread-active count, as one response states them.
typedef BadgeCounts = ({int unread, int unreadActive});

class NotificationRepository {
  const NotificationRepository(this._api);

  final ApiClient _api;

  Future<NotificationPage> page({
    int page = 1,
    String bucket = 'active',
    bool unreadOnly = false,
    String? channel,
    CancelToken? cancelToken,
  }) async => NotificationPage.fromJson(
    await _api.getObject(
      '/api/notifications',
      query: {
        'bucket': bucket,
        if (page > 1) 'page': page,
        if (unreadOnly) 'unread': '1',
        'channel': ?channel,
      },
      cancelToken: cancelToken,
    ),
  );

  /// The bell's unread count and the inbox's unread-active count, from the one
  /// response that carries them — so the bell and the inbox never read it
  /// twice (K5). "Mark all read" is offered only when `unreadActive` is above
  /// zero: an unread row outside the Active bucket is not on that screen.
  Future<BadgeCounts> badgeCounts({CancelToken? cancelToken}) async {
    final body = await _badgeCounts(cancelToken: cancelToken);
    return (
      unread: (body['unread'] as num?)?.toInt() ?? 0,
      unreadActive: (body['unread_active'] as num?)?.toInt() ?? 0,
    );
  }

  Future<Map<String, dynamic>> _badgeCounts({CancelToken? cancelToken}) => _api
      .getObject('/api/notifications/unread-count', cancelToken: cancelToken);

  Future<void> markAllRead() => _api.postVoid('/api/notifications/read-all');

  Future<void> markRead(int id) => _api.postVoid('/api/notifications/$id/read');
}

class PushRepository {
  const PushRepository(this._api);

  final ApiClient _api;

  /// Whether the server has the phone switched on after this registration.
  /// An exact repeat of a registration answers the device as it stands,
  /// which may be off.
  Future<bool> registerDevice({
    required String token,
    required String installationId,
    required int bindingSequence,
    required String platform,
    required String appVersion,
  }) async {
    final receipt = await _api.postObject(
      '/api/notifications/devices',
      body: {
        'token': token,
        'installation_id': installationId,
        'binding_sequence': bindingSequence,
        'platform': platform,
        'app_version': appVersion,
      },
    );
    return receipt['active'] == true;
  }

  Future<PushPreferences> preferences() async => PushPreferences.fromJson(
    await _api.getObject('/api/notifications/preferences'),
  );

  Future<PushPreferences> updatePreferences({
    bool? messagesEnabled,
    bool? marketplaceEnabled,
  }) async => PushPreferences.fromJson(
    await _api.patchObject(
      '/api/notifications/preferences',
      body: {
        'messages_enabled': ?messagesEnabled,
        'marketplace_enabled': ?marketplaceEnabled,
      },
    ),
  );
}

// ---------------------------------------------------------------------------
// Chat
// ---------------------------------------------------------------------------

class ChatRepository {
  const ChatRepository(this._api);

  final ApiClient _api;

  /// Fetches the server's authoritative chat gate before attempting history.
  /// The endpoint always returns 200 with a structured reason, including the
  /// normal pre-funding `payment_pending` state.
  Future<ChatEligibility> eligibility({
    required int matchId,
    CancelToken? cancelToken,
  }) async => ChatEligibility.fromJson(
    await _api.getObject(
      '/api/matches/$matchId/chat-eligibility',
      cancelToken: cancelToken,
    ),
  );

  /// Every thread the caller may read, including ones they can no longer write
  /// to. `can_send` on each row is the composer's gate.
  Future<List<ChatThread>> threads({CancelToken? cancelToken}) async {
    final rows = await _api.getList(
      '/api/chat/threads',
      cancelToken: cancelToken,
    );
    return rows
        .whereType<Map>()
        .map((r) => ChatThread.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// Oldest first within a page. Reading also marks the other party's messages
  /// as read, server-side.
  Future<ChatMessagePage> messages({
    required int matchId,
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  }) async {
    assert(
      [latest, afterId != null, beforeId != null].where((v) => v).length <= 1,
      'latest, afterId and beforeId are mutually exclusive',
    );
    return ChatMessagePage.fromJson(
      await _api.getObject(
        '/api/matches/$matchId/chat/messages',
        query: {
          if (page > 1 && !latest && afterId == null && beforeId == null)
            'page': page,
          'page_size': pageSize,
          if (latest) 'latest': 1,
          'after_id': ?afterId,
          'before_id': ?beforeId,
        },
        cancelToken: cancelToken,
      ),
    );
  }

  /// A `402` here is not a generic failure: it means the deal is unfunded and
  /// the sender can act on it. The reason travels in a `reason` field, which
  /// `ApiException` lifts into `extras`.
  ///
  /// Sends JSON for text-only messages and `multipart/form-data` when
  /// [photoPath] is supplied.
  Future<ChatMessage> send({
    required int matchId,
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    CancelToken? cancelToken,
  }) async {
    final path = '/api/matches/$matchId/chat/messages';
    if (photoPath == null) {
      return ChatMessage.fromJson(
        await _api.postObject(
          path,
          body: {'body': body, 'client_message_id': ?clientMessageId},
          cancelToken: cancelToken,
        ),
      );
    }
    final contentType =
        sniffImageType(await readHead(photoPath)) ?? 'image/jpeg';
    final name = (photoFileName != null && photoFileName.isNotEmpty)
        ? photoFileName
        : 'photo.${extensionFor(contentType)}';
    final form = FormData.fromMap({
      'photo': await MultipartFile.fromFile(
        photoPath,
        filename: name,
        contentType: DioMediaType.parse(contentType),
      ),
      if (body.isNotEmpty) 'body': body,
      'client_message_id': ?clientMessageId,
    });
    return ChatMessage.fromJson(
      await _api.upload(path, form: form, cancelToken: cancelToken),
    );
  }

  /// Reports a message the caller received. A second report of the same
  /// message answers the first one. With [block] the sender is blocked too.
  Future<void> report({
    required int messageId,
    required ChatReportReason reason,
    String note = '',
    bool block = false,
  }) => _api.postVoid(
    '/api/chat/messages/$messageId/report',
    body: {'reason': reason.code, 'note': note.trim(), 'block': block},
  );

  /// Blocks the other member of [matchId]. Idempotent.
  Future<void> block(int matchId) =>
      _api.postVoid('/api/matches/$matchId/block');

  /// Lifts the caller's block of the other member of [matchId]. Idempotent.
  Future<void> unblock(int matchId) =>
      _api.deleteVoid('/api/matches/$matchId/block');

  /// The people the caller blocks, newest first.
  Future<List<BlockedPerson>> blockedPeople({CancelToken? cancelToken}) async {
    final json = await _api.getObject(
      '/api/me/blocks',
      cancelToken: cancelToken,
    );
    return readObjectList(
      json['results'],
    ).map(BlockedPerson.fromJson).toList(growable: false);
  }

  /// Lifts the caller's block of [userId]. Idempotent.
  Future<void> unblockPerson(int userId) =>
      _api.deleteVoid('/api/me/blocks/$userId');
}

// ---------------------------------------------------------------------------
// Reporting and blocking public listings (A2)
// ---------------------------------------------------------------------------

class ListingSafetyRepository {
  const ListingSafetyRepository(this._api);

  final ApiClient _api;

  /// Reports one public profile, trip or request. A second report of the same
  /// listing answers 200 without a second row. The reason is a server code.
  Future<void> report({
    required ListingTarget target,
    required String reason,
    String note = '',
  }) => _api.postVoid(
    '/api/discovery/reports',
    body: {
      'kind': target.kind.wire,
      'public_id': ?target.publicId,
      'id': ?target.id,
      'reason': reason,
      'note': note.trim(),
    },
  );

  /// Blocks the owner of one public listing. Idempotent.
  Future<void> block(ListingTarget target) => _api.postVoid(
    '/api/discovery/blocks',
    body: {
      'kind': target.kind.wire,
      'public_id': ?target.publicId,
      'id': ?target.id,
    },
  );
}

// ---------------------------------------------------------------------------
// Boosts
// ---------------------------------------------------------------------------

class BoostRepository {
  const BoostRepository(this._api);

  final ApiClient _api;

  /// Authoritative Boost limits, in what the sender pays.
  Future<BoostPolicy> policy({CancelToken? cancelToken}) async =>
      BoostPolicy.fromJson(
        await _api.getObject('/api/boosts/policy', cancelToken: cancelToken),
      );

  /// Current request's paid Boost, pending payment, limits, and capability.
  Future<BoostState> forRequest(
    int requestId, {
    CancelToken? cancelToken,
  }) async => BoostState.fromJson(
    await _api.getObject(
      '/api/parcels/$requestId/boost',
      cancelToken: cancelToken,
    ),
  );

  /// Requests payment for a new or higher Boost total (what the sender wants
  /// to pay for the Boost in all). Only payment applies it.
  Future<BoostState> setBoost({
    required int requestId,
    required int senderCostEurCents,
    CancelToken? cancelToken,
  }) async => BoostState.fromJson(
    await _api.putObject(
      '/api/parcels/$requestId/boost',
      body: {'boost_sender_cost_eur_cents': senderCostEurCents},
      cancelToken: cancelToken,
    ),
  );
}

// ---------------------------------------------------------------------------
// KYC
// ---------------------------------------------------------------------------

class KycRepository {
  const KycRepository(this._api);

  final ApiClient _api;

  /// Submits identity documents to the KYC service.
  ///
  /// A different host and a different error envelope from the rest of the API;
  /// `ApiException` already normalises the latter. [idempotencyKey] must be 32
  /// lowercase hex characters and must stay the same across retries of the
  /// same logical submission, so a retry is a no-op rather than a second
  /// review.
  ///
  /// There is no status endpoint here. After a successful submission the
  /// caller refreshes the account, whose `is_kyc_verified` is the authoritative
  /// gate.
  Future<KycSubmissionResult> submit({
    required KycDocumentType documentType,
    required String idempotencyKey,
    required ({String path, String name}) front,
    required ({String path, String name}) selfie,
    ({String path, String name})? back,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final form = FormData.fromMap({
      'document_type': documentType.wire,
      'idempotency_key': idempotencyKey,
      'front': await MultipartFile.fromFile(front.path, filename: front.name),
      'selfie': await MultipartFile.fromFile(
        selfie.path,
        filename: selfie.name,
      ),
      if (back != null)
        'back': await MultipartFile.fromFile(back.path, filename: back.name),
    });

    return KycSubmissionResult.fromJson(
      await _api.upload(
        '${AppConfig.kycBaseUrl}/kyc/submit',
        form: form,
        onProgress: onProgress,
        cancelToken: cancelToken,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

final geographyRepositoryProvider = Provider<GeographyRepository>(
  (ref) => GeographyRepository(ref.watch(apiClientProvider)),
);

final journeyRepositoryProvider = Provider<JourneyRepository>(
  (ref) => JourneyRepository(ref.watch(apiClientProvider)),
);

final requestRepositoryProvider = Provider<RequestRepository>(
  (ref) => RequestRepository(ref.watch(apiClientProvider)),
);

/// The parcel category tree for a delivery place, or the unfiltered catalogue
/// for null. Public, so a guest reads it the same as a signed-in member.
final parcelCategoriesProvider = FutureProvider.autoDispose
    .family<List<ParcelCategory>, int?>((ref, deliveryPlaceId) {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(requestRepositoryProvider)
          .categories(deliveryPlaceId: deliveryPlaceId, cancelToken: cancel);
    });

final matchingRepositoryProvider = Provider<MatchingRepository>(
  (ref) => MatchingRepository(ref.watch(apiClientProvider)),
);

final dealRepositoryProvider = Provider<DealRepository>(
  (ref) => DealRepository(ref.watch(apiClientProvider)),
);

final handoverRepositoryProvider = Provider<HandoverRepository>(
  (ref) => HandoverRepository(ref.watch(apiClientProvider)),
);

final paymentRepositoryProvider = Provider<PaymentRepository>(
  (ref) => PaymentRepository(ref.watch(apiClientProvider)),
);

final problemRepositoryProvider = Provider<ProblemRepository>(
  (ref) => ProblemRepository(ref.watch(apiClientProvider)),
);

final disputeRepositoryProvider = Provider<DisputeRepository>(
  (ref) => DisputeRepository(ref.watch(apiClientProvider)),
);

final ratingRepositoryProvider = Provider<RatingRepository>(
  (ref) => RatingRepository(ref.watch(apiClientProvider)),
);

final supportRepositoryProvider = Provider<SupportRepository>(
  (ref) => SupportRepository(ref.watch(apiClientProvider)),
);

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(apiClientProvider)),
);

final pushRepositoryProvider = Provider<PushRepository>(
  (ref) => PushRepository(ref.watch(apiClientProvider)),
);

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(ref.watch(apiClientProvider)),
);

final listingSafetyRepositoryProvider = Provider<ListingSafetyRepository>(
  (ref) => ListingSafetyRepository(ref.watch(apiClientProvider)),
);

final boostRepositoryProvider = Provider<BoostRepository>(
  (ref) => BoostRepository(ref.watch(apiClientProvider)),
);

final kycRepositoryProvider = Provider<KycRepository>(
  (ref) => KycRepository(ref.watch(apiClientProvider)),
);

/// One page of Deals and whether another follows.
class DealPage {
  const DealPage({required this.deals, required this.hasNext});

  final List<Deal> deals;
  final bool hasNext;
}
