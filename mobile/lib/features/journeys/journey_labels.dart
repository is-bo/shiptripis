/// Naming a route endpoint on screen.
///
/// A V1 journey's legs carry canonical catalogue places; the old
/// `Location`-shaped fields are null on every journey created since Phase 8C.
/// Screens that read only `leg.origin?.coarseLabel` therefore rendered an
/// empty string where a city belonged — which is a large part of why the
/// journey summary was hard to read on the device.
///
/// So endpoint naming goes through here: the canonical place first, the
/// coarse Location only as a fallback for a legacy row, and an em dash rather
/// than an empty label when there is genuinely nothing to say.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';

import '../../design/components/place.dart';
import '../../design/components/status.dart';
import '../../domain/canonical_place.dart';
import '../../domain/journey.dart';
import '../../domain/location.dart';
import '../../l10n/app_localizations.dart';

const String _unknown = '—';

/// The city (and IATA code, for an airport) for one end of a leg.
String endpointLabel(CanonicalPlace? place, AppLocation? location) {
  if (place != null) return placeLabel(place);
  final coarse = location?.coarseLabel;
  return (coarse == null || coarse.isEmpty) ? _unknown : coarse;
}

/// The city alone, for one end of a leg: an airport reads as the city it serves.
String stopCity(CanonicalPlace? place, AppLocation? location) {
  final locality = place?.matchingLocalityName?.trim() ?? '';
  if (locality.isNotEmpty) return locality;
  if (place != null) return place.name.trim();
  return location?.coarseLabel.trim() ?? '';
}

/// The supporting line under an endpoint: its wilaya, department, province.
String? endpointContext(
  BuildContext context,
  CanonicalPlace? place,
  AppLocation? location,
) {
  if (place != null) {
    final detail = placeContext(context, place);
    return detail.isEmpty ? null : detail;
  }
  return null;
}

String legOriginLabel(JourneyLeg leg) =>
    endpointLabel(leg.originPlace, leg.origin);

String legDestinationLabel(JourneyLeg leg) =>
    endpointLabel(leg.destinationPlace, leg.destination);

/// Where the journey starts, preferring what its first leg actually says.
String journeyStartLabel(Journey journey) {
  if (journey.startPlace != null || journey.startLocation != null) {
    return endpointLabel(journey.startPlace, journey.startLocation);
  }
  final first = journey.legs.isEmpty ? null : journey.legs.first;
  return first == null ? _unknown : legOriginLabel(first);
}

String journeyDestinationLabel(Journey journey) {
  if (journey.destinationPlace != null || journey.destinationLocation != null) {
    return endpointLabel(journey.destinationPlace, journey.destinationLocation);
  }
  final last = journey.legs.isEmpty ? null : journey.legs.last;
  return last == null ? _unknown : legDestinationLabel(last);
}

/// How a leg's ticket reads: the state the server reports, as a label, a tone
/// and an icon. A leg that needs none, or a state this build does not know,
/// reads as "not uploaded" rather than as approved.
({String label, StatusTone tone, IconData icon}) legProofStateStyle(
  L l,
  LegProofState state,
) => switch (state) {
  LegProofState.approved => (
    label: l.proofStatusApproved,
    tone: StatusTone.good,
    icon: Icons.check_circle_rounded,
  ),
  LegProofState.pending => (
    label: l.proofStatusPending,
    tone: StatusTone.waiting,
    icon: Icons.hourglass_top_rounded,
  ),
  LegProofState.rejected => (
    label: l.proofStatusRejected,
    tone: StatusTone.bad,
    icon: Icons.error_outline_rounded,
  ),
  LegProofState.missing ||
  LegProofState.notRequired ||
  LegProofState.unknown => (
    label: l.proofStatusMissing,
    tone: StatusTone.action,
    icon: Icons.upload_file_outlined,
  ),
};
