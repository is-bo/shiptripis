/// Moves on the browse pages, where the filters are one press away.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

/// Opens the row of filters: from, to, date and, for parcels, the kinds.
Future<void> openBrowseFilters(WidgetTester tester) async {
  final l = L.of(tester.element(find.byType(Scaffold).first));
  await tester.tap(find.text(l.browseFilter));
  await tester.pumpAndSettle();
}
