/// Walks the posting form the way a sender does, page by page, so a test says
/// what it is about and not how the pages are laid out.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/requests/request_draft_store.dart';
import 'package:shiptrip/features/requests/request_form_parts.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

L _l(WidgetTester tester) =>
    L.of(tester.element(find.byType(RequestCreateScreen)));

/// The tappable row that says [label]: a place, the pickup window.
Finder formRow(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(AppRow));

/// One of the short answers: "Tomorrow", "Same day", a kind's sub-kind.
Finder formChoice(String label) => find.byWidgetPredicate(
  (widget) => widget is RequestChoice && widget.label == label,
);

/// A kind of parcel, by its stored English label.
Finder formKind(String english) => find.byWidgetPredicate(
  (widget) => widget is ParcelKindTile && widget.category.labels.en == english,
);

Future<void> tapInForm(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Tomorrow, to be delivered the same day.
Future<void> chooseFormDates(WidgetTester tester) async {
  final l = _l(tester);
  await tapInForm(tester, formChoice(l.requestPickupTomorrow));
  await tapInForm(tester, formChoice(l.requestDeadlineSameDay));
}

/// Picks a kind on its page, then one of its children when it groups some.
Future<void> chooseFormKind(WidgetTester tester, List<String> english) async {
  final tile = formKind(english.first);
  final category = tester.widget<ParcelKindTile>(tile).category;
  await tapInForm(tester, tile);
  if (english.length < 2) return;
  final locale = Localizations.localeOf(tester.element(tile));
  final child = category.children.firstWhere(
    (child) => child.labels.en == english[1],
  );
  await tapInForm(tester, formChoice(child.localizedLabel(locale)));
}

/// The next page. The button is pinned, so nothing has to be scrolled.
Future<void> formNext(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(AppButton, _l(tester).actionNext));
  await tester.pumpAndSettle();
}

/// The previous page, by the arrow.
Future<void> formBack(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
  await tester.pumpAndSettle();
}

/// Keeps a draft for the signed-in account, so the form opens on [step] with
/// every page before it answered.
Future<void> keepFormDraft(
  ProviderContainer container, {
  required CanonicalPlace pickup,
  required CanonicalPlace delivery,
  required int step,
  List<ProductDraft> products = const [ProductDraft()],
  String title = 'Coffee grinder',
  int? photoMediaId = 9001,
  (String, String, String) size = ('', '', ''),
}) async {
  final store = container.read(requestDraftStoreProvider);
  final now = DateTime.now();
  await store.save(
    RequestFormDraft(
      generation: store.begin(),
      pickup: pickup,
      delivery: delivery,
      products: products,
      title: title,
      length: size.$1,
      width: size.$2,
      height: size.$3,
      handlingNotes: '',
      fragile: false,
      readyStart: DateTime(now.year, now.month, now.day + 1, 9),
      readyEnd: DateTime(now.year, now.month, now.day + 1, 11),
      deadline: DateTime(now.year, now.month, now.day + 3, 9),
      ackDescription: false,
      ackLegal: false,
      ackProhibited: false,
      ackValue: false,
      ackCustoms: false,
      step: step,
      photoFilePath: null,
      photoMime: null,
      photoIdempotencyKey: null,
      photoMediaId: photoMediaId,
    ),
  );
}
