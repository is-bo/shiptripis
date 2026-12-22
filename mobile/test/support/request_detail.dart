/// Walking the request detail page: its facts are behind the parcel's row and
/// closing the parcel is in the menu.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

/// Opens the sheet with everything on record about the parcel.
Future<void> openParcelDetails(WidgetTester tester) async {
  final row = find.byKey(const ValueKey('parcel-details'));
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// Opens the menu and returns the entry that cancels the parcel.
Future<Finder> openCancelEntry(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz_rounded));
  await tester.pumpAndSettle();
  final l = L.of(tester.element(find.byType(RequestDetailScreen)));
  return find.text(l.requestCancelAction);
}
