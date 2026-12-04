/// Walks the step-by-step journey form the way a traveller does.
///
/// Every form test needs the same two moves — a successful Next, and the
/// final save — so they live here rather than being retyped with their own
/// scroll guesses.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/primitives.dart';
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

/// Taps the form's Back button and lets the step change settle.
Future<void> journeyBack(WidgetTester tester, L l) async {
  final back = find.widgetWithText(AppButton, l.actionBack);
  await tester.ensureVisible(back);
  await tester.pumpAndSettle();
  await tester.tap(back);
  await tester.pumpAndSettle();
}

/// The step titles in form order, as the progress line names them.
List<String> journeyStepTitles(L l) => [
  l.journeyStepRoute,
  l.journeyStepLegs,
  l.journeyStepCarry,
  l.journeyStepCapacity,
  l.journeyStepPickup,
  l.journeyStepReview,
];

/// The 1-based step the form is showing.
int journeyStepNumber(WidgetTester tester, L l) {
  final titles = journeyStepTitles(l);
  for (var i = 0; i < titles.length; i++) {
    final line = find.text(
      l.journeyStepProgress(i + 1, titles.length, titles[i]),
    );
    if (line.evaluate().isNotEmpty) return i + 1;
  }
  fail('The journey form is not showing a step');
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

/// Taps the final button of the review step.
Future<void> journeySubmit(WidgetTester tester, String label) async {
  final save = find.widgetWithText(AppButton, label);
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}
