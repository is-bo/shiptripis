/// Walks the step-by-step journey form the way a traveller does.
///
/// Every form test needs the same two moves — a successful Next, and the
/// final save — so they live here rather than being retyped with their own
/// scroll guesses.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

/// Taps the form's Next button and lets the step change settle.
Future<void> journeyNext(WidgetTester tester, L l) async {
  final next = find.widgetWithText(AppButton, l.actionNext);
  await tester.ensureVisible(next);
  await tester.pumpAndSettle();
  await tester.tap(next);
  await tester.pumpAndSettle();
}

/// Walks forward through [steps] successful steps.
Future<void> journeyAdvance(WidgetTester tester, L l, int steps) async {
  for (var i = 0; i < steps; i++) {
    await journeyNext(tester, l);
  }
}

/// Goes back one step with the page's own arrow.
Future<void> journeyBack(WidgetTester tester, L l) async {
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
}

/// Opens the page of what the trip carries from the space step.
Future<void> journeyOpenKinds(WidgetTester tester, L l) async {
  final anything = find.text(l.journeyTakeAnything);
  final row = anything.evaluate().isEmpty
      ? find.text(l.routeCarryTitle)
      : anything;
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// Opens the meeting times page from the review, where it is a row.
Future<void> journeyOpenPickup(WidgetTester tester) async {
  final row = find.byIcon(Icons.chat_bubble_outline_rounded);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// Opens a note field, which stands behind its own small button.
Future<void> journeyAddNote(WidgetTester tester, L l) async {
  final add = find.text(l.journeyAddNote).first;
  await tester.ensureVisible(add);
  await tester.pumpAndSettle();
  await tester.tap(add);
  await tester.pumpAndSettle();
}

/// The 1-based step the form is showing: 1 the route, 2 the times, 3 the
/// space, 4 the review.
int journeyStepNumber(WidgetTester tester, L l) {
  final bar = tester.widget<AppStepIndicator>(find.byType(AppStepIndicator));
  expect(bar.steps, hasLength(JourneyFormStep.counted.length));
  return bar.currentIndex + 1;
}

/// Walks forward with valid Next taps until step [step] (1-based) is shown.
Future<void> journeyWalkTo(WidgetTester tester, L l, int step) async {
  while (true) {
    final current = journeyStepNumber(tester, l);
    if (current == step) return;
    if (current > step) fail('The form was already past step $step');
    await journeyNext(tester, l);
  }
}

/// Taps the final button of the review step, or the Save of a page opened
/// from a step.
Future<void> journeySubmit(WidgetTester tester, String label) async {
  final save = find.widgetWithText(AppButton, label);
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}
