/// Walks the step-by-step journey form the way a traveller does.
///
/// Every form test needs the same two moves — a successful Next, and the
/// final save — so they live here rather than being retyped with their own
/// scroll guesses.
library;

import 'package:flutter/material.dart';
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

/// Taps the final button of the review step.
Future<void> journeySubmit(WidgetTester tester, String label) async {
  final save = find.widgetWithText(AppButton, label);
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}
