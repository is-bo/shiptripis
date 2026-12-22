/// Moves on the traveler's own trip page: everything beyond what the trip
/// needs now is one press away, on a page of its own.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

L _l(WidgetTester tester) =>
    L.of(tester.element(find.byType(JourneyDetailScreen).first));

/// "…": the figures, the progress steps, the route and what can be changed.
Future<void> openTripDetails(WidgetTester tester) async {
  await tester.tap(find.byTooltip(_l(tester).tripTabDetails));
  await tester.pumpAndSettle();
}

/// The asks waiting for an answer and the parcels that fit the trip.
Future<void> openTripRequests(WidgetTester tester) async {
  final row = find.byKey(const ValueKey('trip-requests'));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}
