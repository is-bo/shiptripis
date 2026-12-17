/// The parcel's route, with what the traveler reported at each stop.
///
/// One card for both parties of a funded delivery: the sender reads where the
/// parcel is, the traveler reads the same words about their own trip. Places
/// and time zones come from the frozen route; the steps come from the deal's
/// `tracking`. Nothing here decides whether a step is due — that is the
/// server's `state`, read against the server's clock.
library;

import 'package:flutter/widgets.dart';

import '../../design/components/route.dart';
import '../../domain/deal.dart';
import '../../domain/progress.dart';
import '../../domain/transport_mode.dart';
import '../../l10n/app_localizations.dart';
import '../journeys/progress_actions.dart';

/// "Flight", "Drive", "Sea" — the connector's word for a leg.
String trackingModeLabel(L l, TransportMode mode) => switch (mode) {
  TransportMode.flight => l.routeFlightMode,
  TransportMode.drive => l.routeDriveMode,
  TransportMode.sea => l.routeSeaMode,
  TransportMode.unknown => l.routeTitle,
};

/// Whether a pending step's time has passed with no report, using the same
/// server states and clock as [trackingEventNotes].
bool trackingHasDueStep(List<TrackingLeg> tracking, DateTime now) {
  for (final leg in tracking) {
    for (final event in leg.events) {
      if (event.state != ProgressEventState.pending) continue;
      final due = event.expectedAt ?? event.scheduledAt;
      if (due != null && !due.isAfter(now)) return true;
    }
  }
  return false;
}

class TrackingCard extends StatelessWidget {
  const TrackingCard({
    required this.route,
    required this.tracking,
    required this.byYou,
    this.serverTime,
    super.key,
  });

  final DealRoute route;
  final List<TrackingLeg> tracking;

  /// The traveler reading their own trip: "Confirmed by you".
  final bool byYou;

  /// The server's clock, so "due" never depends on the phone alone.
  final DateTime? serverTime;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final now = serverTime ?? DateTime.now();
    final byLegId = {for (final leg in tracking) leg.legId: leg};

    String place(DealRouteEndpoint? endpoint) =>
        (endpoint?.displayLabel.isNotEmpty ?? false)
        ? endpoint!.displayLabel
        : (endpoint?.name ?? '—');

    String? detail(DealRouteEndpoint? endpoint) =>
        (endpoint?.isAirport ?? false) && endpoint?.iataCode != null
        ? endpoint!.iataCode
        : endpoint?.parentName;

    List<RouteStopNote> notes(
      DealRouteLeg? leg,
      TrackingLeg? trackingLeg,
      bool arrivalOnly,
    ) {
      if (leg == null || trackingLeg == null) return const [];
      return trackingEventNotes(
        l,
        locale,
        trackingLeg.events.where(
          (event) => (event.kind == ProgressKind.arrived) == arrivalOnly,
        ),
        mode: leg.mode,
        now: now,
        byYou: byYou,
        originTimeZone: leg.origin?.timeZone,
        destinationTimeZone: leg.destination?.timeZone,
      );
    }

    // A step the server no longer waits for (confirmed, or skipped because a
    // later one was) is behind the parcel.
    bool passed(int legIndex, bool Function(ProgressKind) kinds) =>
        byLegId[route.legs[legIndex].legId]?.events.any(
          (event) =>
              kinds(event.kind) && event.state != ProgressEventState.pending,
        ) ??
        false;
    bool arrived(int legIndex) =>
        passed(legIndex, (kind) => kind == ProgressKind.arrived);
    bool left(int legIndex) => passed(
      legIndex,
      (kind) => kind == ProgressKind.departed || kind == ProgressKind.arrived,
    );
    bool reached(int stop) =>
        (stop > 0 && arrived(stop - 1)) ||
        (stop < route.legs.length && passed(stop, (_) => true));

    // N legs join N+1 stops. An intermediate stop shows the arrival that got
    // there and the departure that left it, in that order. The parcel is at
    // the last stop it reached until it leaves; between stops none is current.
    final stops = <RouteStop>[
      for (var i = 0; i <= route.legs.length; i++)
        RouteStop(
          isReached: reached(i),
          isCurrent: reached(i) && !(i < route.legs.length && left(i)),
          label: place(
            i == 0 ? route.legs.first.origin : route.legs[i - 1].destination,
          ),
          detail: detail(
            i == 0 ? route.legs.first.origin : route.legs[i - 1].destination,
          ),
          notes: [
            if (i > 0)
              ...notes(
                route.legs[i - 1],
                byLegId[route.legs[i - 1].legId],
                true,
              ),
            if (i < route.legs.length)
              ...notes(route.legs[i], byLegId[route.legs[i].legId], false),
          ],
        ),
    ];

    final segments = <RouteSegment>[
      for (var i = 0; i < route.legs.length; i++)
        RouteSegment(
          mode: route.legs[i].mode,
          modeLabel: trackingModeLabel(l, route.legs[i].mode),
          isTraversed: arrived(i),
        ),
    ];

    return RouteLine(stops: stops, segments: segments);
  }
}
