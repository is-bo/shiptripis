/// What a person can do from a discovery card (spec 4.4).
///
/// * From a **trip**, a sender picks one of their open requests and lands on
///   Find Travelers with that trip in focus, or posts a new request for the
///   route. The sender still proposes first; nothing here makes an offer.
/// * From a **request**, a traveler may say **"I can carry this"**. That sends
///   the sender one notification. It is not an offer, carries no price and
///   reserves nothing, and the server decides whether the pair is compatible.
/// * From a **person**, a viewer may turn on a route alert.
///
/// The server owns every verdict. A refusal is shown with the server's own
/// reason codes mapped to copy, never with a reason the client made up.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../data/discovery_repository.dart';
import '../../data/repositories.dart' show parcelCategoriesProvider;
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/delivery_request.dart';
import '../../domain/find_travelers.dart' show RouteDifference;
import '../../domain/journey.dart';
import '../../domain/public_discovery.dart';
import '../journeys/journey_route_steps.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../common/listing_safety.dart';
import '../common/partial_match.dart';
import '../common/traveler_candidate_card.dart' show travelerInitial;
import '../common/trip_details.dart';
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/parcel_photo.dart';
import '../reviews/review_widgets.dart' show ReviewsLink;
import '../journeys/journey_labels.dart';
import '../requests/product_lines.dart';
import '../requests/request_labels.dart';
import 'discovery_widgets.dart';

// ---------------------------------------------------------------------------
// Reasons
// ---------------------------------------------------------------------------

/// The server's machine rejection codes, as sentences a person can act on.
///
/// Several codes can arrive at once and several map to one sentence, so the
/// result is de-duplicated. A code this app has never heard of becomes the
/// generic line rather than being printed raw.
List<String> rejectionReasons(L l, Iterable<String> codes) {
  final reasons = <String>{};
  for (final code in codes) {
    reasons.add(switch (code) {
      'capacity_available_on_every_leg' => l.rejectCapacity,
      'delivery_before_deadline' => l.rejectDeadline,
      'pickup_within_ready_window' => l.rejectPickupWindow,
      'pickup_before_delivery' => l.rejectTiming,
      'route_time_order_feasible' => l.rejectTripTiming,
      'pickup_stop_on_route' => l.rejectPickupStop,
      'delivery_stop_on_route' => l.rejectDeliveryStop,
      'canonical_geography_complete' => l.rejectPlaceUnavailable,
      'pickup_detour_within_limit' ||
      'delivery_detour_within_limit' ||
      'total_added_distance_within_limit' ||
      'total_added_duration_within_limit' => l.rejectRoute,
      'request_active' ||
      'request_has_no_active_deal' ||
      'journey_active' ||
      'journey_leg_sequence' => l.rejectClosed,
      'accounts_eligible' ||
      'traveler_kyc_current' ||
      'target_traveler_eligible' ||
      'flight_proofs_approved' ||
      'sea_proofs_approved' => l.rejectVerification,
      'item_safety_eligible' => l.rejectItem,
      'item_accepted_by_traveler' => l.rejectNotAccepted,
      'sea_legs_available' => l.rejectSea,
      'journey_not_paused' => l.rejectPaused,
      'stop_services_allow_handover' => l.rejectHandover,
      'volume_available_on_every_leg' => l.rejectVolume,
      'parcel_slots_available_on_every_leg' => l.rejectParcelSlots,
      _ => l.rejectGeneric,
    });
  }
  return reasons.toList(growable: false);
}

/// Copy for the discovery refusals that have a clearer sentence than the
/// generic failure strip, or null to fall through to [describeFailure].
String? discoveryRefusal(L l, ApiException error) => switch (error.code) {
  ApiErrorCode.interestDailyCapReached => l.carryDailyCap,
  ApiErrorCode.discoveryListingsDisabled => l.discoveryListingsOff,
  ApiErrorCode.discoveryProfilesDisabled => l.discoveryProfilesOff,
  ApiErrorCode.requestNotFound => l.carryRequestGone,
  ApiErrorCode.journeyNotFound => l.carryJourneyGone,
  ApiErrorCode.profileNotFound => l.discoveryProfileGone,
  ApiErrorCode.routeAlertLimitReached => l.alertLimitReached,
  ApiErrorCode.routeAlertSameCity => l.alertSameCity,
  ApiErrorCode.routeAlertSelf => l.alertSelf,
  ApiErrorCode.usualRouteSameCity => l.alertSameCity,
  ApiErrorCode.usualRouteDuplicate => l.publicRouteDuplicate,
  _ => null,
};

/// The sentence for any failure from a discovery write: the clearer refusal
/// when there is one, the shared failure copy otherwise.
String discoveryFailureMessage(BuildContext context, Object error) {
  final l = L.of(context);
  if (error is ApiException) {
    final refusal = discoveryRefusal(l, error);
    if (refusal != null) return refusal;
  }
  return describeFailure(context, error).body;
}

// ---------------------------------------------------------------------------
// "I can carry this"
// ---------------------------------------------------------------------------

/// What came of an "I can carry this" attempt, ready to show.
sealed class CarryOutcome {
  const CarryOutcome();
}

class CarrySent extends CarryOutcome {
  const CarrySent({required this.created, required this.differences});

  /// False when the same signal had already been sent: nothing was sent again.
  final bool created;

  /// The city or date differences the pair still has, from the server.
  final List<String> differences;

  bool get isPartial => differences.isNotEmpty;
}

class CarryRefused extends CarryOutcome {
  const CarryRefused(this.message);
  final String message;
}

/// Sends the signal and turns every refusal into a sentence.
///
/// An incompatible pair lists the server's reasons. The cap, a switched-off
/// listing tier and a request that has since gone each have their own line.
Future<CarryOutcome> sendCarrySignal(
  BuildContext context,
  WidgetRef ref, {
  required int requestId,
  required int journeyId,
}) async {
  final l = L.of(context);
  try {
    final result = await ref
        .read(discoveryRepositoryProvider)
        .sendInterest(requestId: requestId, journeyId: journeyId);
    return CarrySent(created: result.created, differences: result.differences);
  } on ApiException catch (error) {
    if (!context.mounted) return CarryRefused(l.stateUnexpectedBody);
    if (error.code == ApiErrorCode.incompatibleCandidate) {
      final reasons = rejectionReasons(
        l,
        error.stringListExtra('rejection_codes'),
      );
      return CarryRefused(
        reasons.isEmpty
            ? l.carryIncompatible
            : '${l.carryIncompatible}\n${reasons.map((r) => '• $r').join('\n')}',
      );
    }
    return CarryRefused(discoveryFailureMessage(context, error));
  }
}

class CarryRequestButton extends ConsumerStatefulWidget {
  const CarryRequestButton({
    required this.requestId,
    required this.journeyId,
    this.differences = const [],
    this.routeDifference,
    super.key,
  });

  final int requestId;
  final int journeyId;

  /// The pair's adjustable differences: non-empty on a partial match.
  final List<String> differences;
  final RouteDifference? routeDifference;

  @override
  ConsumerState<CarryRequestButton> createState() => _CarryRequestButtonState();
}

class _CarryRequestButtonState extends ConsumerState<CarryRequestButton> {
  bool _busy = false;
  CarrySent? _sent;
  String? _refusal;

  Future<void> _carry() async {
    if (_busy || _sent != null) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final outcome = await sendCarrySignal(
      context,
      ref,
      requestId: widget.requestId,
      journeyId: widget.journeyId,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      switch (outcome) {
        case CarrySent sent:
          _sent = sent;
        case CarryRefused(:final message):
          _refusal = message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final sent = _sent;
    final title = partialMatchTitle(l, widget.differences);
    final lines = partialMatchLines(
      l,
      differences: widget.differences,
      routeDifference: widget.routeDifference,
    );

    if (sent != null) {
      return InfoNotice(
        title: sent.created ? l.carrySentTitle : l.carryAlreadySentTitle,
        message: sent.isPartial ? l.carrySentPartialBody : l.carrySentBody,
        tone: StatusTone.good,
        icon: Icons.check_circle_outline_rounded,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusPill(
              label: title,
              tone: StatusTone.waiting,
              icon: Icons.alt_route_rounded,
              compact: true,
            ),
          ),
        PartialMatchNotice(lines: lines),
        if (_refusal case final message?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: InfoNotice(
              message: message,
              tone: StatusTone.waiting,
              icon: Icons.info_outline_rounded,
            ),
          ),
        const SizedBox(height: AppSpace.sm),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AppButton(
            label: l.requestCarryAction,
            variant: AppButtonVariant.secondary,
            expand: false,
            isLoading: _busy,
            onPressed: _busy ? null : _carry,
          ),
        ),
      ],
    );
  }
}

/// A traveler's journeys that can carry something, newest route first as the
/// server lists them. Only live journeys: the server refuses the rest anyway.
String journeyOptionLabel(Journey journey) => [
  endpointLabel(journey.startPlace, journey.startLocation),
  endpointLabel(journey.destinationPlace, journey.destinationLocation),
].join(' → ');

// ---------------------------------------------------------------------------
// Trip preview
// ---------------------------------------------------------------------------

/// What a sender chose to do with a trip.
sealed class TripChoice {
  const TripChoice();
}

class ChooseRequest extends TripChoice {
  const ChooseRequest(this.requestId);
  final int requestId;
}

class PostForRoute extends TripChoice {
  const PostForRoute();
}

/// Opens the full trip card and, if the sender acts on it, carries on to Find
/// Travelers or the request form.
///
/// [filter] is the Browse filter the sender was looking at. When it names a
/// city or a country, the form opens on that part of the trip rather than on
/// the whole route; Home passes none.
Future<void> showTripPreview(
  BuildContext context,
  TripCard card, {
  bool canAct = true,
  BrowseFilter? filter,
}) async {
  final choice = await Navigator.of(context, rootNavigator: true)
      .push<TripChoice>(
        MaterialPageRoute(
          builder: (_) =>
              _TripPreviewPage(card: card, canAct: canAct, filter: filter),
        ),
      );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case ChooseRequest(:final requestId):
      context.openDiscovery(requestId, focusJourneyId: card.journeyId);
    case PostForRoute():
      final segment = tripSegmentFor(card.stops, filter);
      await context.openRequestCreate(
        pickup: segment?.pickup.toLocality(),
        delivery: segment?.delivery.toLocality(),
        tripStops: [for (final stop in card.stops) stop.toLocality()],
      );
  }
}

class _TripPreviewPage extends ConsumerWidget {
  const _TripPreviewPage({
    required this.card,
    required this.canAct,
    this.filter,
  });

  final TripCard card;
  final bool canAct;

  /// The Browse filter the sender opened the trip under. Its cities are the
  /// part of the trip a new parcel would ride; the rest is shown faded.
  final BrowseFilter? filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final segment = tripSegmentFor(card.stops, filter);
    final first = segment == null
        ? -1
        : card.stops.indexWhere(
            (stop) => stop.placeId == segment.pickup.placeId,
          );
    final last = segment == null
        ? -1
        : card.stops.indexWhere(
            (stop) => stop.placeId == segment.delivery.placeId,
          );
    final parcelPart =
        first >= 0 &&
            last > first &&
            (first != 0 || last != card.stops.length - 1)
        ? (first: first, last: last)
        : null;

    final requests = ref.watch(myRequestsProvider);
    final open = (requests.value ?? const <DeliveryRequest>[])
        .where((r) => r.status == RequestStatus.open)
        .toList(growable: false);

    final name = card.traveler.displayName.trim();
    final city = card.stops.lastOrNull?.label ?? '';
    final direct = card.legs.length == 1 && card.stops.length == 2;
    final locale = Localizations.localeOf(context);
    final space = spaceLeftLabel(l, card.freeWeightKg);
    TripEnd end(PlaceRef stop, DateTime? at) => TripEnd(
      place: stop.label,
      countryCode: stop.countryCode,
      time: at == null
          ? null
          : LocaleFormats.time(locale, at, zone: stop.timeZone),
      note: at == null
          ? null
          : LocaleFormats.dayMonth(locale, at, zone: stop.timeZone),
    );

    return AppScaffold(
      topBar: AppTopBar(
        title: name.isEmpty || city.isEmpty
            ? l.tripDetailsTitle
            : l.tripPersonGoing(name, city),
        showBack: true,
        actions: [
          if (!isOwnJourney(ref, card.journeyId))
            ListingSafetyMenu(
              target: ListingTarget.trip(card.journeyId),
              name: card.traveler.displayName,
            ),
        ],
      ),
      footer: !canAct
          ? null
          : AppButton(
              label: l.tripPostForRoute,
              variant: open.isEmpty
                  ? AppButtonVariant.primary
                  : AppButtonVariant.outline,
              onPressed: () => Navigator.of(context).pop(const PostForRoute()),
            ),
      body: ListView(
        padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.sm),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: AppAvatar(
                    initials: travelerInitial(name),
                    name: name,
                    photo: card.traveler.photo,
                    size: 76,
                    isVerified: card.traveler.identityVerified,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                if (card.traveler.identityVerified)
                  Text(
                    l.findTravelersIdentityVerified,
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(color: c.success),
                  ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpace.sm,
                  children: [
                    if (card.traveler.rating.hasScore)
                      ReviewsLink(
                        rating: card.traveler.rating,
                        onTap: () => context.openTripReviews(card.journeyId),
                      )
                    else
                      Text(
                        l.findTravelersNewTraveller,
                        style: text.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    if (card.traveler.completedDeliveries > 0)
                      Text(
                        l.findTravelersDeliveries(
                          card.traveler.completedDeliveries,
                        ),
                        style: text.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                const Divider(),
                const SizedBox(height: AppSpace.md),
                if (direct)
                  TripTimes(
                    mode: card.legs.single.mode,
                    from: end(card.stops.first, card.legs.single.departAt),
                    to: end(card.stops.last, card.legs.single.arriveAt),
                  )
                else
                  ItineraryTimeline(
                    stops: [
                      for (final stop in card.stops)
                        ItineraryStop(
                          label: stop.label,
                          countryCode: stop.countryCode,
                          timeZone: stop.timeZone,
                        ),
                    ],
                    legs: [
                      for (final leg in card.legs)
                        ItineraryLeg(
                          mode: leg.mode,
                          departAt: leg.departAt,
                          arriveAt: leg.arriveAt,
                        ),
                    ],
                    parcelPart: parcelPart,
                  ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  l.itineraryLocalTimes,
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (space.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    message: space,
                    tone: StatusTone.good,
                    icon: Icons.luggage_outlined,
                  ),
                ],
              ],
            ),
          ),
          if (canAct && open.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            QuietHeading(l.tripChooseParcel),
            AppRowCard(
              children: [
                for (final request in open)
                  AppRow(
                    leading: ParcelThumb(
                      requestId: request.id,
                      category: request.category,
                      size: 48,
                    ),
                    title: request.title,
                    detail: RouteSummary(
                      from: requestPickupLabel(l, request),
                      to: requestDeliveryLabel(l, request),
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                    onTap: () =>
                        Navigator.of(context).pop(ChooseRequest(request.id)),
                  ),
              ],
            ),
          ],
          if (canAct) ...[
            const SizedBox(height: AppSpace.md),
            HintLine(text: l.tripPreviewSubtitle),
          ],
          if (canAct && requests.isLoading && !requests.hasValue)
            const Padding(
              padding: EdgeInsets.only(top: AppSpace.lg),
              child: SkeletonCardList(count: 1),
            ),
          if (canAct && requests.hasError && !requests.hasValue)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: InlineFailure(
                error: requests.error,
                onRetry: () => ref.invalidate(myRequestsProvider),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Request preview
// ---------------------------------------------------------------------------

/// Opens the page of one parcel with the "I can carry this" action. A traveler
/// with no live trip is offered the publish screen instead.
///
/// [carryJourneyId] is the trip a "a parcel fits your trip" alert named. It is
/// the one "I can carry this" speaks for, and the server still decides whether
/// the pair works: a refusal is shown with its reasons, as for any other trip.
Future<void> showRequestPreview(
  BuildContext context,
  RequestCard card, {
  int? carryJourneyId,
}) async {
  // A guest may sign in from the page, and the tab under it is then built
  // again for the member: the trip form opens from the app's own navigator,
  // which outlives that.
  final root = Navigator.of(context, rootNavigator: true).context;
  final publish = await Navigator.of(root).push<bool>(
    MaterialPageRoute(
      builder: (_) =>
          _RequestPreviewPage(card: card, carryJourneyId: carryJourneyId),
    ),
  );
  if (publish == true && root.mounted) await root.openJourneyCreate();
}

class _RequestPreviewPage extends ConsumerStatefulWidget {
  const _RequestPreviewPage({required this.card, this.carryJourneyId});

  final RequestCard card;
  final int? carryJourneyId;

  @override
  ConsumerState<_RequestPreviewPage> createState() =>
      _RequestPreviewPageState();
}

class _RequestPreviewPageState extends ConsumerState<_RequestPreviewPage> {
  bool _busy = false;
  CarryOutcome? _outcome;

  /// A guest asked to carry this and has just made an account: the signal
  /// goes as soon as their trips are known.
  bool _carryOnceSignedIn = false;

  Future<void> _carryAsGuest() async {
    if (!await ensureAccount(context, AccountReason.carry) || !mounted) return;
    setState(() => _carryOnceSignedIn = true);
  }

  /// Carries on with the guest's "I can carry this" once their trips are
  /// read: the signal for a live trip, or the sheet's own "Add a journey"
  /// when they have none.
  void _continueCarry(
    AsyncValue<List<Journey>> myJourneys,
    List<Journey> live,
  ) {
    if (!_carryOnceSignedIn) return;
    if (!myJourneys.hasValue && !myJourneys.hasError) return;
    _carryOnceSignedIn = false;
    if (myJourneys.hasError) {
      final error = myJourneys.error!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _outcome = CarryRefused(discoveryFailureMessage(context, error));
        });
      });
      return;
    }
    if (live.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _carry(live);
    });
  }

  Future<void> _carry(List<Journey> journeys) async {
    final l = L.of(context);
    final named = journeys
        .where((j) => j.id == widget.carryJourneyId)
        .firstOrNull;
    final Journey journey;
    if (named != null) {
      journey = named;
    } else if (journeys.length == 1) {
      journey = journeys.single;
    } else {
      final picked = await showAppSheet<Journey>(
        context,
        builder: (_) => AppChoiceSheet<Journey>(
          title: l.carryChooseTrip,
          subtitle: l.carryChooseTripHint,
          selected: null,
          options: [
            for (final j in journeys)
              AppSheetOption(
                value: j,
                label: journeyOptionLabel(j),
                detail: j.firstDeparture == null
                    ? null
                    : LocaleFormats.dateTime(
                        Localizations.localeOf(context),
                        j.firstDeparture!,
                        // A departure reads on the clock of where it leaves.
                        zone: j.legs.isEmpty
                            ? null
                            : j.legs.first.originPlace?.timeZone,
                      ),
                icon: Icons.luggage_outlined,
              ),
          ],
        ),
      );
      if (picked == null || !mounted) return;
      journey = picked;
    }

    setState(() => _busy = true);
    final outcome = await sendCarrySignal(
      context,
      ref,
      requestId: widget.card.requestId,
      journeyId: journey.id,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final card = widget.card;
    final guest = ref.watch(isGuestProvider);
    final myJourneys = ref.watch(myJourneysProvider);
    final journeys = ref.watch(activeJourneysProvider);
    _continueCarry(myJourneys, journeys);
    final sent = _outcome is CarrySent;
    final suggested = journeys
        .where((j) => j.id == widget.carryJourneyId)
        .firstOrNull;

    final Widget footer;
    if (sent) {
      footer = AppButton(
        label: l.actionDone,
        onPressed: () => Navigator.of(context).pop(),
      );
    } else if (guest) {
      footer = AppButton(label: l.requestCarryAction, onPressed: _carryAsGuest);
    } else if (myJourneys.hasError && !myJourneys.hasValue) {
      // The refusal says why; this retries the trips read and carries on
      // once they are known.
      footer = AppButton(
        label: l.requestCarryAction,
        onPressed: () {
          setState(() {
            _carryOnceSignedIn = true;
            _outcome = null;
          });
          ref.invalidate(myJourneysProvider);
        },
      );
    } else if (journeys.isEmpty && myJourneys.hasValue) {
      footer = AppButton(
        label: l.carryPublishTrip,
        icon: Icons.flight_takeoff_rounded,
        onPressed: () => Navigator.of(context).pop(true),
      );
    } else {
      footer = AppButton(
        label: l.requestCarryAction,
        isLoading: _busy || (myJourneys.isLoading && !myJourneys.hasValue),
        onPressed: journeys.isEmpty ? null : () => _carry(journeys),
      );
    }

    // Only a signed-in member may read the parcel itself: its photo and its
    // product lines. A guest sees what the public card says.
    final details = guest
        ? null
        : ref.watch(requestDetailProvider(card.requestId));
    final photoId = details?.value?.itemPhotoMediaId;
    final reward = card.totalOfferedReward;
    final category = ref.watch(parcelCategoriesProvider(null)).value;
    final weight = requestWeightLabel(context, card.weightKg, card.category);
    final kind = requestCategoryLabel(
      l: l,
      locale: locale,
      keys: card.categoryKeys,
      roots: category,
    );
    String at(PlaceRef? place, String when) =>
        [place?.label ?? '', when].where((part) => part.isNotEmpty).length == 2
        ? l.previewCityWhen(place!.label, when)
        : place?.label ?? when;

    final collect = _collect(l, locale);
    final deadline = card.deadlineAt;
    final deliverZone = card.delivery?.timeZone;

    return AppScaffold(
      topBar: AppTopBar(
        title: card.title,
        showBack: true,
        showTitle: false,
        foreground: photoId == null ? null : context.colors.onBrand,
        leading: photoId == null ? null : const PhotoBackButton(),
        actions: [
          if (!isOwnRequest(ref, card.requestId))
            switch (ListingSafetyMenu(
              target: ListingTarget.request(card.requestId),
              name: card.sender,
              tone: photoId == null ? null : context.colors.onBrand,
            )) {
              final menu =>
                photoId == null
                    ? menu
                    : OnPhoto(ground: context.colors.brand, child: menu),
            },
        ],
      ),
      extendBodyBehindTopBar: photoId != null,
      fullBleed: photoId != null,
      footer: footer,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (photoId != null)
            ParcelPhotoHead(requestId: card.requestId, mediaId: photoId),
          Padding(
            padding: AppScrollPadding.pageWithFooter(
              context,
              top: photoId == null ? AppSpace.sm : AppSpace.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: AppSpace.md,
                  runSpacing: AppSpace.md,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(card.title, style: text.headlineLarge),
                        Text(
                          [
                            if (weight.isNotEmpty) weight,
                            if (kind.isNotEmpty && kind != weight) kind,
                          ].join(' · '),
                          style: text.bodyLarge?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (reward != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            l.previewYouEarn,
                            style: text.titleSmall?.copyWith(color: c.success),
                          ),
                          MoneyText(
                            reward,
                            color: c.success,
                            size: AppTypography.title,
                            weight: 700,
                          ),
                        ],
                      ),
                  ],
                ),
                if (card.fragile) ...[
                  const SizedBox(height: AppSpace.sm),
                  HintLine(
                    text: l.requestFragile,
                    icon: Icons.wine_bar_outlined,
                    color: c.attention,
                  ),
                ],
                const SizedBox(height: AppSpace.lg),
                AppRowCard(
                  children: [
                    if (collect != null || card.pickup != null)
                      AppRow(
                        leading: _flag(card.pickup),
                        title: collect?.title ?? l.previewCollect,
                        subtitle: at(card.pickup, collect?.when ?? ''),
                      ),
                    if (deadline != null || card.delivery != null)
                      AppRow(
                        leading: _flag(card.delivery),
                        title: deadline == null
                            ? l.previewDeliver
                            : l.previewDeliverBy(
                                LocaleFormats.dayMonth(
                                  locale,
                                  deadline,
                                  zone: deliverZone,
                                ),
                              ),
                        subtitle: at(
                          card.delivery,
                          deadline == null
                              ? ''
                              : LocaleFormats.time(
                                  locale,
                                  deadline,
                                  zone: deliverZone,
                                ),
                        ),
                      ),
                    if (card.sender.isNotEmpty)
                      AppRow(
                        leading: AppAvatar(
                          initials: travelerInitial(card.sender),
                          name: card.sender,
                          photo: card.senderPhoto,
                          size: 40,
                        ),
                        title: card.sender,
                        subtitle: l.previewSender,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                if (_outcome case CarrySent(:final created, :final differences))
                  InfoNotice(
                    title: created ? l.carrySentTitle : l.carryAlreadySentTitle,
                    message: differences.isEmpty
                        ? l.carrySentBody
                        : l.carrySentPartialBody,
                    tone: StatusTone.good,
                    icon: Icons.check_circle_outline_rounded,
                  )
                else if (_outcome case CarryRefused(:final message))
                  InfoNotice(
                    message: message,
                    tone: StatusTone.waiting,
                    icon: Icons.info_outline_rounded,
                  )
                else ...[
                  if (suggested != null) ...[
                    HintLine(
                      text: l.requestFitsTripHint(
                        journeyOptionLabel(suggested),
                      ),
                      icon: Icons.luggage_outlined,
                    ),
                    const SizedBox(height: AppSpace.md),
                  ],
                  HintLine(text: l.carryExplain),
                ],
                if (myJourneys.hasError && !myJourneys.hasValue)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.md),
                    child: InlineFailure(
                      error: myJourneys.error,
                      onRetry: () => ref.invalidate(myJourneysProvider),
                    ),
                  ),
                // Last, so a long description never pushes the carry answer
                // away.
                if (!guest) _PreviewProducts(requestId: card.requestId),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget? _flag(PlaceRef? place) => CountryMark.has(place?.countryCode)
      ? CountryMark(place!.countryCode, width: 32)
      : null;

  /// "Collect Dec 21, 08:00 to 20:00" when the window is one day; both days
  /// when it is longer.
  ({String title, String when})? _collect(L l, Locale locale) {
    final zone = widget.card.pickup?.timeZone;
    final (from, to) = (
      widget.card.readyWindowStart ?? widget.card.readyWindowEnd,
      widget.card.readyWindowEnd ?? widget.card.readyWindowStart,
    );
    if (from == null || to == null) return null;
    String day(DateTime at) => LocaleFormats.dayMonth(locale, at, zone: zone);
    String time(DateTime at) => LocaleFormats.time(locale, at, zone: zone);
    if (day(from) != day(to)) {
      return (
        title: l.previewCollect,
        when: LocaleFormats.range(locale, from, to, zone: zone),
      );
    }
    return (
      title: l.previewCollectOn(day(from)),
      when: from == to ? time(from) : l.tripHours(time(from), time(to)),
    );
  }
}

/// The parcel's product lines, read from its details. Built for a signed-in
/// viewer only: a guest's sheet never asks for them.
class _PreviewProducts extends ConsumerWidget {
  const _PreviewProducts({required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const gap = EdgeInsets.only(top: AppSpace.md);
    return AsyncView<DeliveryRequest>(
      value: ref.watch(requestDetailProvider(requestId)),
      loading: () =>
          const Padding(padding: gap, child: SkeletonLines(count: 2)),
      error: (error) => Padding(
        padding: gap,
        child: InlineFailure(
          error: error,
          onRetry: () => ref.invalidate(requestDetailProvider(requestId)),
        ),
      ),
      data: (request) => request.products.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: gap,
              child: ProductLines(products: request.products),
            ),
    );
  }
}
