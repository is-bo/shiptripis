import 'package:flutter/material.dart';

import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/find_travelers.dart'
    show RouteDifference, RouteDifferenceSide;
import '../../l10n/app_localizations.dart';

/// One sentence per adjustable difference, in the server's order of
/// importance. A code this app has never heard of is left out, never printed
/// raw.
List<String> partialMatchLines(
  L l, {
  required Iterable<String> differences,
  RouteDifference? routeDifference,
}) {
  final codes = differences.toSet();
  return [
    if (codes.contains('pickup_city_differs'))
      switch (routeDifference?.pickup) {
        final side? => l.partialPickupMoves(_city(side), side.distanceKm),
        null => l.partialPickupCityDiffers,
      },
    if (codes.contains('delivery_city_differs'))
      switch (routeDifference?.delivery) {
        final side? => l.partialDeliveryMoves(_city(side), side.distanceKm),
        null => l.partialDeliveryCityDiffers,
      },
    if (codes.contains('pickup_within_ready_window')) l.partialPickupDates,
    if (codes.contains('delivery_before_deadline')) l.partialDeadline,
  ];
}

/// The short card label for a partial match: the cities first, dates when the
/// only differences are dates. Null when nothing is recognised.
String? partialMatchTitle(L l, Iterable<String> differences) {
  final codes = differences.toSet();
  final pickup = codes.contains('pickup_city_differs');
  final delivery = codes.contains('delivery_city_differs');
  if (pickup && delivery) return l.partialLabelNearbyPickupAndDelivery;
  if (delivery) return l.partialLabelNearbyDelivery;
  if (pickup) return l.partialLabelNearbyPickup;
  if (codes.contains('pickup_within_ready_window') ||
      codes.contains('delivery_before_deadline')) {
    return l.partialLabelDates;
  }
  return null;
}

String _city(RouteDifferenceSide side) {
  final place = side.place;
  return place.displayLabel.isNotEmpty ? place.displayLabel : place.name;
}

class PartialMatchNotice extends StatelessWidget {
  const PartialMatchNotice({required this.lines, super.key});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: InfoNotice(
        message: lines.join('\n'),
        icon: Icons.alt_route_rounded,
        tone: StatusTone.waiting,
      ),
    );
  }
}
