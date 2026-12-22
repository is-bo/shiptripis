/// Moves on "How you get paid": the currencies senders may pay in stand under
/// the accounts, and an account that is ready opens when pressed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/payout.dart';

/// Brings the currency choices into view, whatever the server offers in them.
Future<void> showPayoutChoices(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byType(RadioGroup<PayoutPreference>),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  // The card is taller than the last step of that scroll.
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
  await tester.pumpAndSettle();
}

Finder payoutChoice(String label) =>
    find.widgetWithText(RadioListTile<PayoutPreference>, label);

/// Opens a ready account's card by its title.
Future<void> openPayoutAccount(WidgetTester tester, String title) async {
  final card = find.text(title).first;
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
}
