/// S-01 and S-02: posting a documents parcel, and the faster posting flow.
///
/// **Documents.** The server weighs documents itself, so a documents request
/// carries no description, weight, dimensions or fragility: asks neither for
/// them, sends neither of them, and shows its category wherever a weight would
/// otherwise be read. Whatever a sender typed before switching category stays
/// in the controllers, for a switch back.
///
/// **Faster posting.** Posting from a trip starts on the segment the sender was
/// browsing; the trip's stops and the sender's recent cities are one tap away;
/// the pickup and deadline chips fill both ends of a window from one press; and
/// a form left unfinished comes back as it was left.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/theme.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/discovery.dart';
import 'package:shiptrip/domain/pricing.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/product_proof.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/features/requests/request_draft_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/features/requests/request_quick_times.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/time/place_clock.dart';
import 'package:shiptrip/core/time/clock.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/parcel_catalogue_fixture.dart';

const _quotePath = '/api/parcels/pricing-quote';
const _createPath = '/api/parcels/delivery/v1';
const _categoriesPath = '/api/parcels/categories';

/// Tall enough that the whole parcel step is laid out at once, so "not on
/// screen" can be asserted without a scroll deciding the answer.
const _tall = DeviceProfile(name: 'tall (411x2400)', size: Size(411, 2400));

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

CanonicalPlace _place(int id, String name, String country, {String? zone}) =>
    CanonicalPlace.fromJson({
      'id': id,
      'country_code': country,
      'place_type': 'locality',
      'name': name,
      'display_label': name,
      'parent_name': '',
      'time_zone': zone,
      'matching_locality': {'id': id, 'name': name},
    });

final _paris = _place(101, 'Paris', 'FR');
final _lyon = _place(102, 'Lyon', 'FR');
final _algiers = _place(202, 'Algiers', 'DZ');
final _oran = _place(203, 'Oran', 'DZ');

Map<String, dynamic> _placeJson(CanonicalPlace place) => {
  'id': place.id,
  'country_code': place.countryCode,
  'place_type': 'locality',
  'name': place.name,
  'display_label': place.displayLabel,
  'parent_name': '',
  'time_zone': place.timeZone,
  'matching_locality': {'id': place.id, 'name': place.name},
};

PlaceRef _ref(CanonicalPlace place) => PlaceRef(
  placeId: place.id,
  label: place.name,
  countryCode: place.countryCode,
);

const _documentsLine = {'category': 'documents', 'total_value_eur_cents': 0};

const _documentsProducts = [ProductDraft(category: 'documents')];

List<ProductDraft> _electronicsProducts({
  String description = '',
  String quantity = '1',
  String weight = '2.50',
  String value = '60.00',
}) => [
  ProductDraft(
    category: 'electronics',
    subcategory: 'phones',
    description: description,
    quantity: quantity,
    weight: weight,
    value: value,
  ),
];

List<ProductDraft> _clothingProducts({
  String description = '',
  String quantity = '1',
  String weight = '2.50',
  String value = '50.00',
}) => [
  ProductDraft(
    category: 'clothing',
    subcategory: 'clothes',
    description: description,
    quantity: quantity,
    weight: weight,
    value: value,
  ),
];

RequestCreatePricingSeed _seed({
  List<ProductDraft> products = const [ProductDraft()],
  String? title = 'Wedding photos album',
  String? lengthCm,
  String? widthCm,
  String? heightCm,
  DateTime? readyStart,
  DateTime? readyEnd,
  DateTime? deadline,
  int? itemPhotoMediaId = 9001,
}) {
  final base = DateTime.now();
  final start = readyStart ?? DateTime(base.year, base.month, base.day + 1, 9);
  return RequestCreatePricingSeed(
    pickup: _paris,
    delivery: _algiers,
    products: products,
    readyStart: start,
    readyEnd: readyEnd ?? DateTime(start.year, start.month, start.day, 11),
    deadline: deadline ?? DateTime(start.year, start.month, start.day + 2, 9),
    title: title,
    itemPhotoMediaId: itemPhotoMediaId,
    lengthCm: lengthCm,
    widthCm: widthCm,
    heightCm: heightCm,
  );
}

/// The fixed posting price. The figures are literals; nothing here computes.
Map<String, dynamic> _quote(Map<String, dynamic> body) => {
  'currency': 'EUR',
  'traveler_reward_eur_cents': 3000,
  'economics': {
    'traveler_reward_minor': 3000,
    'commission_rate_bps': 2500,
    'platform_fee_minor': 750,
    'sender_total_minor': 3750,
  },
  'commission_rate_bps': 2500,
  'pricing_version': 'v1',
  'actual_weight_kg': '2.50',
  'volumetric_weight_kg': '1.50',
  'chargeable_weight_kg': '2.5',
};

/// The sender's pricing read for an existing request.
Map<String, dynamic> _requestPricing() => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'currency': 'EUR',
  'price': _quote(const {}),
  'boost': {'currency': 'EUR', 'boost_eur_cents': 0},
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': 'pay-ref',
    'amount_eur_cents': 3750,
    'paid_eur_cents': 3750,
    'outstanding_eur_cents': 0,
    'order_status': 'paid',
  },
  'deadline_passed': false,
  'auto_refund_at': null,
  'actions': {
    'can_pay': false,
    'can_edit_boost': false,
    'can_extend_deadline': false,
    'can_cancel': false,
  },
};

Map<String, dynamic> _createdRequest({String category = 'documents'}) => {
  'id': 42,
  'sender_id': 42,
  'status': 'open',
  'schema_version': 3,
  'title': 'Wedding photos album',
  'description': '',
  'category': category,
  'fragile': false,
  'handling_notes': '',
  'declared_value_eur_cents': 0,
  'traveler_reward_eur_cents': 3000,
  'total_offered_reward_eur_cents': 3000,
  'ready_window_start': '2026-10-01T09:00:00Z',
  'ready_window_end': '2026-10-01T11:00:00Z',
  'deadline_at': '2026-10-03T09:00:00Z',
  'media': <Object>[],
  'pickup_place': _placeJson(_paris),
  'delivery_place': _placeJson(_algiers),
};

Map<String, dynamic> _createdAwaitingPayment() => {
  ..._createdRequest(),
  'status': 'awaiting_deposit',
  'posting_deposit': {
    'public_reference': 'pay-ref',
    'purpose': 'posting_deposit',
    'status': 'pending',
    'currency': 'EUR',
    'amount_eur_cents': 3750,
    'paid_eur_cents': 0,
    'outstanding_eur_cents': 3750,
    'delivery_request_id': 42,
    'attempts': <Object>[],
    'refunds': <Object>[],
    'providers': <Object>[],
  },
};

/// A backend that answers the posting flow: the destination catalogue, quotes
/// and the create call.
FakeBackend _postingBackend({String category = 'documents'}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', _categoriesPath, FakeResponse(200, testParcelCategories))
  ..handle('POST', _quotePath, (request) async {
    return FakeResponse(200, _quote(request.body));
  })
  ..handle(
    'POST',
    _createPath,
    (_) async => FakeResponse(201, _createdRequest(category: category)),
  );

/// Signed-in backend that only needs to answer the catalogue for the form.
FakeBackend _plainBackend() => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', _categoriesPath, FakeResponse(200, testParcelCategories));

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

/// Pops the next canned place as soon as the picker route is pushed.
class _StubPlacePicker extends StatefulWidget {
  const _StubPlacePicker({required this.answers});

  final List<CanonicalPlace> answers;

  @override
  State<_StubPlacePicker> createState() => _StubPlacePickerState();
}

class _StubPlacePickerState extends State<_StubPlacePicker> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(
        context,
      ).pop(widget.answers.isEmpty ? null : widget.answers.removeAt(0));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

/// A host that keeps [container] mounted while the child changes.
///
/// `MemberBoundary` owns the container it is given and disposes it with the
/// tree, so the draft tests — which close the form and open it again on the
/// same container — run their own scope instead.
Widget _host(
  ProviderContainer container,
  Widget child,
  List<CanonicalPlace> answers,
) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp.router(
    locale: const Locale('en'),
    supportedLocales: supportedLocales,
    localizationsDelegates: appLocalizationsDelegates,
    theme: buildAppTheme(
      brightness: Brightness.light,
      locale: const Locale('en'),
    ),
    routerConfig: GoRouter(
      initialLocation: '/form',
      routes: [
        GoRoute(path: '/form', builder: (_, _) => child),
        GoRoute(
          path: '/location/pick',
          name: Routes.locationPicker,
          builder: (_, _) => _StubPlacePicker(answers: answers),
        ),
      ],
    ),
  ),
);

/// The tall phone the draft tests lay the whole form out on.
void _useTallScreen(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _tall.size;
  addTearDown(tester.view.reset);
}

/// The form, on a router that can answer its place picker and a successful
/// post's two destinations.
Future<void> _pumpForm(
  WidgetTester tester, {
  required ProviderContainer container,
  RequestRoutePrefill? prefill,
  RequestCreatePricingSeed? seed,
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  List<CanonicalPlace> pickerAnswers = const [],
  bool settle = true,
}) async {
  await pumpApp(
    tester,
    RequestCreateScreen(prefill: prefill, debugPricingSeed: seed),
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      GoRoute(
        path: '/location/pick',
        name: Routes.locationPicker,
        builder: (_, _) => _StubPlacePicker(answers: pickerAnswers),
      ),
      GoRoute(
        path: '/posted/:id',
        name: Routes.requestDetail,
        builder: (_, _) => const Scaffold(body: Text('posted')),
      ),
      GoRoute(
        path: '/posted/:id/payment',
        name: Routes.requestPayment,
        builder: (_, _) => const Scaffold(body: Text('payment')),
      ),
    ],
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await _settleQuotes(tester);
  }
}

Future<ProviderContainer> _signedIn(
  WidgetTester tester,
  FakeBackend backend,
) async {
  final container = containerFor(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  return container;
}

/// Pumps a few frames past the 350 ms reward debounce and both quote rounds.
Future<void> _settleQuotes(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
  }
}

Future<void> _tick(WidgetTester tester, [int ms = 400]) async {
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
  await tester.pump();
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    120,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 80,
  );
  await tester.pumpAndSettle();
}

Finder _selectField(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(AppSelectField));

Finder _input(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextField),
);

String _inputText(WidgetTester tester, String label) =>
    tester.widget<TextField>(_input(label)).controller!.text;

String? _inputError(WidgetTester tester, String label) =>
    tester.widget<TextField>(_input(label)).decoration?.errorText;

String? _selectValue(WidgetTester tester, String label) =>
    tester.widget<AppSelectField>(_selectField(label)).value;

Finder _valueInput() => find.descendant(
  of: find.byType(AppAmountField),
  matching: find.byType(TextField),
);

String? _amountError(WidgetTester tester) =>
    tester.widget<TextField>(_valueInput()).decoration?.errorText;

Finder _chip(String label) => find.widgetWithText(ChoiceChip, label);

/// Taps each catalogue chip in order: a grouping root opens its children,
/// then the child is the declared product.
Future<void> _chooseProduct(WidgetTester tester, List<String> labels) async {
  for (final label in labels) {
    final chip = _chip(label);
    await _scrollTo(tester, chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }
}

/// Opens the product picker on the selected line, when one is selected, and
/// picks another product.
Future<void> _changeProduct(
  WidgetTester tester,
  L l,
  List<String> labels,
) async {
  final edit = find.byTooltip(l.parcelChangeProduct);
  if (edit.evaluate().isNotEmpty) {
    await _scrollTo(tester, edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
  }
  await _chooseProduct(tester, labels);
}

Future<void> _choosePlace(WidgetTester tester, String label) async {
  final field = _selectField(label);
  if (field.evaluate().isEmpty) await _scrollTo(tester, field);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
}

/// Route step → parcel step, with both places chosen.
Future<void> _toParcelStep(
  WidgetTester tester,
  ProviderContainer container, {
  DeviceProfile device = _tall,
  List<CanonicalPlace>? answers,
}) async {
  await _pumpForm(
    tester,
    container: container,
    device: device,
    pickerAnswers: answers ?? [_paris, _algiers],
  );
  final l = L.of(tester.element(find.byType(RequestCreateScreen)));
  await _choosePlace(tester, l.requestPickupLocation);
  await _choosePlace(tester, l.requestDeliveryLocation);
  await tester.tap(find.text(l.actionNext));
  await tester.pumpAndSettle();
  expect(find.text(l.parcelProducts), findsOneWidget);
  expect(find.text(l.parcelChooseCategory), findsOneWidget);
}

/// Taps all five declarations and posts.
Future<void> _post(WidgetTester tester, L l, FakeBackend backend) async {
  for (final ack in [
    l.requestAckDescriptionAccurate,
    l.requestAckItemLegal,
    l.requestAckNoProhibited,
    l.requestAckValueAccurate,
    l.requestAckCustoms,
  ]) {
    await _scrollTo(tester, find.text(ack));
    await tester.tap(find.text(ack));
    await tester.pump();
  }
  await tester.tap(find.text(l.requestPostAction));
  for (var i = 0; i < 40 && backend.to('POST', _createPath).isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  await _tick(tester);
}

/// A draft with every field at its default; each test names only what it
/// cares about.
RequestFormDraft _draft(
  String generation, {
  CanonicalPlace? pickup,
  CanonicalPlace? delivery,
  List<ProductDraft> products = const [ProductDraft()],
  String title = '',
  int step = 0,
}) => RequestFormDraft(
  generation: generation,
  pickup: pickup,
  delivery: delivery,
  products: products,
  title: title,
  length: '',
  width: '',
  height: '',
  handlingNotes: '',
  fragile: false,
  readyStart: null,
  readyEnd: null,
  deadline: null,
  ackDescription: false,
  ackLegal: false,
  ackProhibited: false,
  ackValue: false,
  ackCustoms: false,
  step: step,
  photoFilePath: null,
  photoMime: null,
  photoIdempotencyKey: null,
  photoMediaId: null,
);

void main() {
  // -------------------------------------------------------------------------
  group('documents need no weight, size or description', () {
    testWidgets('the parcel step asks the category first and hides the '
        'physical fields', (tester) async {
      final container = await _signedIn(tester, _plainBackend());
      await _toParcelStep(tester, container);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // No product is chosen yet, so no per-product description is asked
      // for: the title is the "what's inside" line. Categories come from the
      // server catalogue.
      expect(find.text(l.parcelProductDescription), findsNothing);
      expect(find.text(l.requestTitle), findsOneWidget);
      for (final label in [
        'Documents',
        'Clothing',
        'Electronics',
        'Beauty & care',
        'Food',
        'Medicine',
        'Other',
      ]) {
        expect(_chip(label), findsOneWidget);
      }

      // Electronics asks for a child product and the physical questions; a
      // size is required.
      await _chooseProduct(tester, ['Electronics', 'Phones']);
      expect(find.text(l.parcelProductDescription), findsOneWidget);
      expect(find.text(l.parcelQuantity), findsOneWidget);
      expect(find.text(l.parcelLineWeight), findsOneWidget);
      expect(find.text(l.parcelLineValue), findsOneWidget);
      expect(find.text(l.requestDimensions), findsOneWidget);
      expect(find.text(l.requestFragile), findsOneWidget);
      expect(
        tester
            .widget<AppSegmentedChoice<dynamic>>(
              find.byWidgetPredicate((w) => w is AppSegmentedChoice),
            )
            .isRequired,
        isTrue,
      );

      // One tap on Documents: an envelope with no typed quantity, weight,
      // value, title, size or fragility.
      await _changeProduct(tester, l, ['Documents']);
      expect(find.text(l.parcelEnvelopeWeight('0.50 kg')), findsOneWidget);
      expect(find.text(l.requestTitle), findsNothing);
      expect(find.text(l.parcelProductDescription), findsNothing);
      expect(find.text(l.parcelQuantity), findsNothing);
      expect(find.text(l.parcelLineWeight), findsNothing);
      expect(find.text(l.parcelLineValue), findsNothing);
      expect(find.byType(AppAmountField), findsNothing);
      expect(find.text(l.requestDimensions), findsNothing);
      expect(find.text(l.requestFragile), findsNothing);
      // What stays asked: one photo of the envelope and the optional note,
      // with hints written for documents.
      expect(find.text(l.requestItemPhoto), findsOneWidget);
      expect(find.text(l.requestItemPhotoHelpDocuments), findsOneWidget);
      expect(
        find.text('${l.requestHandlingNotes} · ${l.fieldOptional}'),
        findsOneWidget,
      );
      expect(find.text(l.requestHandlingNotesHintDocuments), findsOneWidget);

      // Clothing asks for its child and keeps the size optional.
      await _changeProduct(tester, l, ['Clothing', 'Clothes']);
      expect(find.text(l.parcelProductDescription), findsOneWidget);
      expect(find.text(l.parcelQuantity), findsOneWidget);
      expect(find.text(l.parcelLineWeight), findsOneWidget);
      expect(find.text(l.parcelLineValue), findsOneWidget);
      expect(find.text(l.requestTitle), findsOneWidget);
      expect(find.text(l.requestDimensions), findsOneWidget);
      expect(
        tester
            .widget<AppSegmentedChoice<dynamic>>(
              find.byWidgetPredicate((w) => w is AppSegmentedChoice),
            )
            .isRequired,
        isFalse,
      );
    });

    testWidgets('documents leave the parcel step with no "what\'s inside", '
        'and a typed one comes back with its category', (tester) async {
      final container = await _signedIn(tester, _plainBackend());
      await _toParcelStep(tester, container);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // A non-document product refused for an empty "what's inside"...
      await _chooseProduct(tester, ['Electronics', 'Phones']);
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();
      expect(_inputError(tester, l.requestTitle), isNotNull);

      // ...is not a refusal for documents, which never ask it.
      await _changeProduct(tester, l, ['Documents']);
      expect(find.text(l.requestTitle), findsNothing);
      expect(find.text(l.validationRequired), findsNothing);

      // A title typed for another category is kept for a switch back.
      await _changeProduct(tester, l, ['Electronics', 'Phones']);
      await tester.enterText(_input(l.requestTitle), 'Coffee grinder');
      await tester.pump();
      await _changeProduct(tester, l, ['Documents']);
      expect(find.text(l.requestTitle), findsNothing);
      await _changeProduct(tester, l, ['Electronics', 'Phones']);
      expect(_inputText(tester, l.requestTitle), 'Coffee grinder');
    });

    testWidgets(
      'switching back to electronics restores the text and its rules',
      (tester) async {
        final container = await _signedIn(tester, _plainBackend());
        await _toParcelStep(tester, container);
        final l = L.of(tester.element(find.byType(RequestCreateScreen)));

        await _chooseProduct(tester, ['Electronics', 'Phones']);
        await tester.enterText(_input(l.requestTitle), 'Coffee grinder');
        await tester.enterText(
          _input(l.parcelProductDescription),
          '  Blue cotton shirt  ',
        );
        await tester.enterText(_input(l.parcelQuantity), '2');
        await tester.enterText(_input(l.parcelLineWeight), '2.5');
        await _scrollTo(tester, _valueInput());
        await tester.enterText(_valueInput(), '60.00');
        await tester.pump();
        await tester.tap(find.text(l.requestSizeSmall));
        await tester.pumpAndSettle();

        await _changeProduct(tester, l, ['Documents']);
        expect(find.text(l.requestTitle), findsNothing);
        expect(find.text(l.parcelProductDescription), findsNothing);
        expect(find.text(l.parcelLineWeight), findsNothing);
        expect(find.text(l.parcelLineValue), findsNothing);
        expect(find.text(l.requestDimensions), findsNothing);

        await _changeProduct(tester, l, ['Electronics', 'Phones']);
        expect(
          _inputText(tester, l.parcelProductDescription),
          '  Blue cotton shirt  ',
        );
        expect(_inputText(tester, l.parcelLineWeight), '2.5');
        expect(
          tester.widget<TextField>(_valueInput()).controller!.text,
          '60.00',
        );
        // The chosen size came back as the preset it was.
        expect(find.text(l.requestSizeSmallHelp), findsOneWidget);

        // Empty the weight and the value, and empty the size by its exact
        // fields; a phone needs all of them again.
        await tester.enterText(_input(l.parcelLineWeight), '');
        await tester.enterText(_valueInput(), '');
        await tester.tap(find.text(l.requestSizeExact));
        await tester.pumpAndSettle();
        for (final label in [
          l.requestLength,
          l.requestWidth,
          l.requestHeight,
        ]) {
          await tester.enterText(_input(label), '');
        }
        await tester.pump();
        await tester.tap(find.text(l.actionNext));
        await tester.pumpAndSettle();
        expect(_inputError(tester, l.parcelLineWeight), l.validationRequired);
        expect(_amountError(tester), l.validationRequired);
        expect(find.text(l.requestSizeRequired), findsOneWidget);

        // Documents drop those refusals; a switch back asks for them again.
        await _changeProduct(tester, l, ['Documents']);
        expect(find.text(l.parcelLineWeight), findsNothing);
        expect(find.text(l.requestDimensions), findsNothing);
        await _changeProduct(tester, l, ['Electronics', 'Phones']);
        await tester.tap(find.text(l.actionNext));
        await tester.pumpAndSettle();
        expect(_inputError(tester, l.parcelLineWeight), l.validationRequired);
        expect(_amountError(tester), l.validationRequired);
        expect(find.text(l.requestSizeRequired), findsOneWidget);
      },
    );

    testWidgets('posting documents sends an envelope line with no weight or '
        'dimensions, fragile false, and prices them as documents', (
      tester,
    ) async {
      final backend = _postingBackend();
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // Every quote asked for this draft carried the single envelope line:
      // no count, no weight, no parcel totals, no dimensions.
      final quotes = backend.to('POST', _quotePath);
      expect(quotes, isNotEmpty);
      for (final quote in quotes) {
        expect(quote.body['products'], [_documentsLine]);
        expect(quote.body.containsKey('category'), isFalse);
        expect(quote.body.containsKey('actual_weight_kg'), isFalse);
        expect(quote.body.containsKey('declared_value_eur_cents'), isFalse);
        expect(quote.body.containsKey('length_cm'), isFalse);
        expect(quote.body.containsKey('width_cm'), isFalse);
        expect(quote.body.containsKey('height_cm'), isFalse);
      }

      await _post(tester, l, backend);

      final created = backend.lastTo('POST', _createPath);
      expect(created, isNotNull, reason: 'the request was never posted');
      final body = created!.body;
      expect(body['products'], [_documentsLine]);
      expect(body.containsKey('category'), isFalse);
      expect(body.containsKey('actual_weight_kg'), isFalse);
      expect(body.containsKey('declared_value_eur_cents'), isFalse);
      expect(body.containsKey('length_cm'), isFalse);
      expect(body.containsKey('width_cm'), isFalse);
      expect(body.containsKey('height_cm'), isFalse);
      expect(body['fragile'], isFalse);
      // Documents are named by their category, not by the title the seed
      // left in the hidden field.
      expect(body['title'], l.requestCategoryDocuments);
      // No parcel-level description is sent, and an envelope line carries
      // none either.
      expect(body.containsKey('description'), isFalse);
    });

    testWidgets('a counted product description shows on review and is posted '
        'trimmed', (tester) async {
      final backend = _postingBackend(category: 'clothing');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        device: _tall,
        seed: _seed(products: _clothingProducts()),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // Back to the parcel step and type the optional description.
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await tester.enterText(
        _input(l.parcelProductDescription),
        '  Blue cotton shirt  ',
      );
      await tester.pump();
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();

      // The review shows it trimmed, on the product line.
      expect(find.text(l.requestReviewTitle), findsOneWidget);
      expect(find.text('Blue cotton shirt'), findsOneWidget);

      const products = [
        {
          'category': 'clothing',
          'subcategory': 'clothes',
          'description': 'Blue cotton shirt',
          'quantity': 1,
          'total_weight_kg': '2.50',
          'total_value_eur_cents': 5000,
        },
      ];
      await _settleQuotes(tester);
      expect(backend.to('POST', _quotePath).last.body['products'], products);

      await _post(tester, l, backend);
      expect(backend.lastTo('POST', _createPath)!.body['products'], products);
    });

    testWidgets('the form offers no meeting point and a posted parcel sends '
        'no preferred point id', (tester) async {
      final backend = _postingBackend(category: 'electronics');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        device: _tall,
        seed: _seed(
          products: _electronicsProducts(value: '50.00'),
          lengthCm: '30',
          widthCm: '20',
          heightCm: '10',
        ),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // The route step: the two places, and nothing that picks an exact
      // point or opens a map.
      await tester.tap(find.text(l.requestStepRoute));
      await tester.pumpAndSettle();
      expect(find.text(l.requestPickupLocation), findsOneWidget);
      expect(find.text('Preferred meeting point'), findsNothing);
      expect(find.text('Add a preferred point'), findsNothing);
      expect(find.byIcon(Icons.map_outlined), findsNothing);

      // Forward again through the validated steps, back to the review.
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text(l.actionNext));
        await tester.pumpAndSettle();
      }
      expect(find.text(l.requestReviewTitle), findsOneWidget);
      await _post(tester, l, backend);

      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body.containsKey('pickup_location_id'), isFalse);
      expect(body.containsKey('delivery_location_id'), isFalse);
    });

    testWidgets('documents carry a zero line value with no value entry, and a '
        'product line refuses an empty value', (tester) async {
      final documentBackend = _postingBackend();
      final documentContainer = await _signedIn(tester, documentBackend);
      await _pumpForm(
        tester,
        container: documentContainer,
        device: _tall,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      var l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, documentBackend);
      final created = documentBackend.lastTo('POST', _createPath);
      expect(
        created,
        isNotNull,
        reason: 'documents need no value entry and carry zero',
      );
      expect(created!.body['products'], [_documentsLine]);

      final phoneBackend = _postingBackend(category: 'electronics');
      final phoneContainer = await _signedIn(tester, phoneBackend);
      await _pumpForm(
        tester,
        container: phoneContainer,
        device: _tall,
        seed: _seed(
          products: _electronicsProducts(value: ''),
          title: 'A phone',
          lengthCm: '30',
          widthCm: '20',
          heightCm: '10',
        ),
        settle: false,
      );
      l = L.of(tester.element(find.byType(RequestCreateScreen)));
      // Back to the parcel step, which the empty line value blocks.
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();

      expect(_amountError(tester), l.validationRequired);
      expect(phoneBackend.to('POST', _createPath), isEmpty);
    });

    testWidgets('a documents request shows its category, never a weight', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle(
          'GET',
          '/api/parcels/42',
          (_) async => FakeResponse(200, {
            ..._createdRequest(),
            'actual_weight_kg': 2.5,
            'handling_notes': 'Keep it upright',
          }),
        )
        ..handle(
          'GET',
          '/api/parcels/42/pricing',
          (_) async => FakeResponse(200, _requestPricing()),
        )
        ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
      final container = await _signedIn(tester, backend);
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 42),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(RequestDetailScreen)));

      // The parcel details fold away until opened.
      final details = find.text(l.dealParcelDetails);
      await _scrollTo(tester, details);
      await tester.tap(details);
      await tester.pumpAndSettle();

      // The category row says Documents, and no weight row repeats it.
      await _scrollTo(tester, find.text(l.requestCategory));
      expect(
        find.descendant(
          of: find.widgetWithText(DetailRow, l.requestCategory),
          matching: find.text(l.requestCategoryDocuments),
        ),
        findsOneWidget,
      );
      expect(find.text(l.requestWeight), findsNothing);
      expect(find.text('2.5 kg'), findsNothing);

      // The note is a labelled row, not bare text at the top of the card.
      await _scrollTo(tester, find.text('Keep it upright'));
      expect(
        find.descendant(
          of: find.widgetWithText(DetailRow, l.requestNoteLabel),
          matching: find.text('Keep it upright'),
        ),
        findsOneWidget,
      );

      // The same on a candidate card: no weight for documents.
      final candidate = DiscoveryCandidate.fromJson({
        'delivery_request': {
          'id': 5,
          'sender_id': 7,
          'category': 'documents',
          'actual_weight_kg': '2.00',
          'pickup': {'id': 1, 'public_label': 'Algiers', 'city': 'Algiers'},
          'delivery': {'id': 2, 'public_label': 'Paris', 'city': 'Paris'},
        },
      });
      await pumpApp(
        tester,
        Scaffold(
          body: CompatibleRequestCard(
            candidate: candidate,
            onTap: () {},
            action: const SizedBox.shrink(),
          ),
        ),
      );
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('2 kg'), findsNothing);
      // Flush the detail screen's disposal before the test ends.
      await tester.pump();
      await tester.pump();
    });

    testWidgets('the category chips wrap on a small phone in Arabic', (
      tester,
    ) async {
      const small = DeviceProfile(
        name: 'small (360x640)',
        size: Size(360, 640),
      );
      final container = await _signedIn(tester, _plainBackend());
      await _pumpForm(
        tester,
        container: container,
        device: small,
        locale: const Locale('ar'),
        pickerAnswers: [_paris, _algiers],
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _choosePlace(tester, l.requestPickupLocation);
      await _choosePlace(tester, l.requestDeliveryLocation);
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();

      // The chip carries the server's Arabic label for Documents.
      expect(_chip('مستندات'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(_chip('مستندات'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        Directionality.of(tester.element(find.byType(RequestCreateScreen))),
        TextDirection.rtl,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('the size the quote and the create call carry', () {
    test('the quote reads the three weights the server priced with', () {
      final quote = PostingPrice.fromJson({
        ..._quote(const {}),
        'actual_weight_kg': '2.00',
        'volumetric_weight_kg': '5.000',
        'chargeable_weight_kg': '5.000',
      });
      expect(quote.actualWeightKg, 2.0);
      expect(quote.volumetricWeightKg, 5.0);
      expect(quote.chargeableWeightKg, 5.0);
      expect(quote.isPricedBySize, isTrue);
    });

    testWidgets('an electronics parcel sized Small sends 30 × 20 × 15', (
      tester,
    ) async {
      final backend = _postingBackend(category: 'electronics');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(
          products: _electronicsProducts(value: '50.00'),
          lengthCm: '30',
          widthCm: '20',
          heightCm: '15',
        ),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      const products = [
        {
          'category': 'electronics',
          'subcategory': 'phones',
          'quantity': 1,
          'total_weight_kg': '2.50',
          'total_value_eur_cents': 5000,
        },
      ];
      // The quote was priced against the same three sides and lines posted.
      final quotes = backend.to('POST', _quotePath);
      expect(quotes, isNotEmpty);
      for (final quote in quotes) {
        expect(quote.body['products'], products);
        expect(quote.body.containsKey('category'), isFalse);
        expect(quote.body.containsKey('actual_weight_kg'), isFalse);
        expect(quote.body['length_cm'], '30.00');
        expect(quote.body['width_cm'], '20.00');
        expect(quote.body['height_cm'], '15.00');
      }

      await _post(tester, l, backend);
      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body['products'], products);
      expect(body.containsKey('category'), isFalse);
      expect(body['length_cm'], '30.00');
      expect(body['width_cm'], '20.00');
      expect(body['height_cm'], '15.00');
    });

    testWidgets('an exact size sends the typed values', (tester) async {
      final backend = _postingBackend(category: 'electronics');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(
          products: _electronicsProducts(value: '50.00'),
          lengthCm: '31',
          widthCm: '22',
          heightCm: '13',
        ),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      await _post(tester, l, backend);
      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body['length_cm'], '31.00');
      expect(body['width_cm'], '22.00');
      expect(body['height_cm'], '13.00');
    });

    testWidgets('clothing with no size is accepted and sends no size', (
      tester,
    ) async {
      final backend = _postingBackend(category: 'clothing');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _clothingProducts()),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      await _post(tester, l, backend);
      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body['products'], [
        {
          'category': 'clothing',
          'subcategory': 'clothes',
          'quantity': 1,
          'total_weight_kg': '2.50',
          'total_value_eur_cents': 5000,
        },
      ]);
      expect(body.containsKey('category'), isFalse);
      expect(body.containsKey('length_cm'), isFalse);
      expect(body.containsKey('width_cm'), isFalse);
      expect(body.containsKey('height_cm'), isFalse);
    });

    testWidgets('clothing with a size sends the size it was given', (
      tester,
    ) async {
      final backend = _postingBackend(category: 'clothing');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(
          products: _clothingProducts(),
          lengthCm: '40',
          widthCm: '30',
          heightCm: '20',
        ),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      await _post(tester, l, backend);
      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body['length_cm'], '40.00');
      expect(body['width_cm'], '30.00');
      expect(body['height_cm'], '20.00');
    });

    testWidgets('a size left over from electronics is not sent for documents', (
      tester,
    ) async {
      final backend = _postingBackend(category: 'documents');
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        device: _tall,
        seed: _seed(
          products: _electronicsProducts(
            description: 'Blue cotton shirt',
            value: '50.00',
          ),
          lengthCm: '30',
          widthCm: '20',
          heightCm: '15',
        ),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // Back to the parcel step, and one tap on Documents turns the parcel
      // into an envelope: the size and description sections go away and the
      // controllers keep their values for a switch back.
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      await _changeProduct(tester, l, ['Documents']);
      expect(find.text(l.requestDimensions), findsNothing);
      expect(find.text(l.parcelLineWeight), findsNothing);
      expect(find.text(l.parcelProductDescription), findsNothing);
      expect(find.text(l.parcelEnvelopeWeight('0.50 kg')), findsOneWidget);

      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();
      expect(find.text('Blue cotton shirt'), findsNothing);
      await _settleQuotes(tester);
      final quotesAfterSwitch = backend.to('POST', _quotePath).last;
      expect(quotesAfterSwitch.body['products'], [_documentsLine]);
      expect(quotesAfterSwitch.body.containsKey('length_cm'), isFalse);

      await _post(tester, l, backend);
      final body = backend.lastTo('POST', _createPath)!.body;
      expect(body['products'], [_documentsLine]);
      expect(body.containsKey('category'), isFalse);
      expect(body.containsKey('length_cm'), isFalse);
      expect(body.containsKey('width_cm'), isFalse);
      expect(body.containsKey('height_cm'), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  group('posting from a trip starts on the browsed segment', () {
    test('a city filter picks those two stops', () {
      final stops = [_ref(_paris), _ref(_lyon), _ref(_algiers), _ref(_oran)];
      final segment = tripSegmentFor(
        stops,
        BrowseFilter(origin: _ref(_lyon), destination: _ref(_oran)),
      )!;
      expect(segment.pickup.placeId, _lyon.id);
      expect(segment.delivery.placeId, _oran.id);

      // A destination behind the pickup is not a destination any more: the
      // last stop carries instead.
      final backwards = tripSegmentFor(
        stops,
        BrowseFilter(origin: _ref(_lyon), destination: _ref(_paris)),
      )!;
      expect(backwards.pickup.placeId, _lyon.id);
      expect(backwards.delivery.placeId, _oran.id);
    });

    test('a country filter takes the first origin-country stop and the last '
        'destination-country stop after it', () {
      final stops = [_ref(_paris), _ref(_lyon), _ref(_algiers), _ref(_oran)];
      final segment = tripSegmentFor(
        stops,
        const BrowseFilter(originCountry: 'FR', destinationCountry: 'DZ'),
      )!;
      expect(segment.pickup.placeId, _paris.id);
      expect(segment.delivery.placeId, _oran.id);
    });

    test('no filter is the whole trip, and a pickup at the end falls back to '
        'it too', () {
      final stops = [_ref(_paris), _ref(_lyon), _ref(_algiers), _ref(_oran)];
      expect(
        tripSegmentFor(stops, null)!.pickup.placeId,
        _paris.id,
        reason: 'no filter starts at the beginning',
      );
      expect(tripSegmentFor(stops, null)!.delivery.placeId, _oran.id);

      final atEnd = tripSegmentFor(
        stops,
        BrowseFilter(origin: _ref(_oran), destination: _ref(_paris)),
      )!;
      expect(
        atEnd.pickup.placeId,
        _paris.id,
        reason: 'a pickup on the last stop leaves nowhere to deliver',
      );
      expect(atEnd.delivery.placeId, _oran.id);
    });

    testWidgets('trip stops are chips, and delivery offers only stops after '
        'the pickup', (tester) async {
      final container = await _signedIn(tester, _plainBackend());
      await _pumpForm(
        tester,
        container: container,
        device: _tall,
        prefill: RequestRoutePrefill(
          pickup: _paris,
          delivery: _oran,
          tripStops: [_paris, _lyon, _algiers, _oran],
        ),
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // Pickup offers every stop but the last (Paris, Lyon, Algiers);
      // delivery everything after the pickup opened on (Lyon, Algiers, Oran).
      expect(_chip(_paris.name), findsOneWidget);
      expect(_chip(_lyon.name), findsNWidgets(2));
      expect(_chip(_algiers.name), findsNWidgets(2));
      expect(
        _chip(_oran.name),
        findsOneWidget,
        reason: 'only the delivery list has the last stop',
      );

      // A new pickup narrows the delivery chips to the stops after it.
      await tester.tap(_chip(_lyon.name).first);
      await tester.pumpAndSettle();
      expect(
        _chip(_lyon.name),
        findsOneWidget,
        reason: 'the pickup chip is selected, not removed',
      );
      expect(tester.widget<ChoiceChip>(_chip(_lyon.name)).selected, isTrue);
      expect(
        _chip(_algiers.name),
        findsNWidgets(2),
        reason: 'the pickup list and the delivery list',
      );

      await tester.tap(_chip(_oran.name).last);
      await tester.pumpAndSettle();
      expect(_selectValue(tester, l.requestDeliveryLocation), _oran.name);
      expect(_selectValue(tester, l.requestPickupLocation), _lyon.name);
    });

    testWidgets('recent cities come from past requests, unique and at most '
        'four', (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/parcels',
          FakeResponse(200, [
            {
              'id': 3,
              'sender_id': 42,
              'status': 'open',
              'schema_version': 3,
              'title': 'Newest',
              'description': '',
              'category': 'small_box',
              'fragile': false,
              'handling_notes': '',
              'pickup_place': _placeJson(_paris),
              'delivery_place': _placeJson(_algiers),
            },
            {
              'id': 2,
              'sender_id': 42,
              'status': 'completed',
              'schema_version': 3,
              'title': 'Older',
              'description': '',
              'category': 'small_box',
              'fragile': false,
              'handling_notes': '',
              'pickup_place': _placeJson(_paris),
              'delivery_place': _placeJson(_lyon),
            },
            {
              'id': 1,
              'sender_id': 42,
              'status': 'completed',
              'schema_version': 3,
              'title': 'Oldest',
              'description': '',
              'category': 'small_box',
              'fragile': false,
              'handling_notes': '',
              'pickup_place': _placeJson(_place(301, 'Nice', 'FR')),
              'delivery_place': _placeJson(_place(302, 'Madrid', 'ES')),
            },
          ]),
        );
      final container = await _signedIn(tester, backend);
      await _pumpForm(tester, container: container, device: _tall);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      // Four cities, each offered under both fields; Nice makes the cut and
      // Madrid does not.
      expect(find.byType(ChoiceChip), findsNWidgets(8));
      expect(_chip('Nice'), findsNWidgets(2));
      expect(_chip('Madrid'), findsNothing);

      // Choosing a pickup drops it from its own list only — the fifth city
      // takes the freed slot there, and stays out of the delivery list.
      await tester.tap(_chip('Paris').first);
      await tester.pumpAndSettle();
      expect(_chip('Paris'), findsOneWidget);
      expect(_selectValue(tester, l.requestPickupLocation), 'Paris');
      expect(find.byType(ChoiceChip), findsNWidgets(8));
    });
  });

  // -------------------------------------------------------------------------
  group('the quick pickup and deadline chips', () {
    test('now rounds up to the next quarter hour', () {
      expect(
        nextQuarterHour(DateTime(2026, 12, 2, 10)),
        DateTime(2026, 12, 2, 10),
      );
      expect(
        nextQuarterHour(DateTime(2026, 12, 2, 10, 0, 1)),
        DateTime(2026, 12, 2, 10, 15),
      );
      expect(
        nextQuarterHour(DateTime(2026, 12, 2, 10, 14)),
        DateTime(2026, 12, 2, 10, 15),
      );
      expect(
        nextQuarterHour(DateTime(2026, 12, 2, 23, 50)),
        DateTime(2026, 12, 3),
      );
    });

    test('the today window closes after 23:45', () {
      final early = pickupQuickWindows(DateTime(2026, 12, 2, 10, 7));
      expect(early.today, (
        start: DateTime(2026, 12, 2, 10, 15),
        end: DateTime(2026, 12, 2, 23, 59),
      ));
      expect(early.tomorrow, (
        start: DateTime(2026, 12, 3, 8),
        end: DateTime(2026, 12, 3, 20),
      ));
      expect(early.next7, (
        start: DateTime(2026, 12, 2, 10, 15),
        end: DateTime(2026, 12, 8, 23, 59),
      ));

      expect(pickupQuickWindows(DateTime(2026, 12, 2, 23, 46)).today, isNull);
    });

    test('deadline chips end the right calendar day across a clock change', () {
      final until = DateTime(2026, 3, 28, 10);
      expect(deadlineEndOfDay(until, 0), DateTime(2026, 3, 28, 23, 59));
      expect(deadlineEndOfDay(until, 1), DateTime(2026, 3, 29, 23, 59));
      expect(deadlineEndOfDay(until, 3), DateTime(2026, 3, 31, 23, 59));
    });

    test('the pickup chips read on the pickup city clock', () {
      // 10:07 UTC is 11:07 in Algiers, whatever zone the phone is in.
      final windows = pickupQuickWindowsIn(
        'Africa/Algiers',
        DateTime.utc(2026, 12, 2, 10, 7),
      );
      expect(
        PlaceClock.wall('Africa/Algiers', windows.tomorrow.start),
        DateTime.utc(2026, 12, 3, 8),
      );
      expect(
        PlaceClock.wall('Africa/Algiers', windows.tomorrow.end),
        DateTime.utc(2026, 12, 3, 20),
      );
      expect(windows.tomorrow.start, DateTime.utc(2026, 12, 3, 7));
      expect(windows.tomorrow.end, DateTime.utc(2026, 12, 3, 19));
    });

    test('a deadline chip ends the day in the delivery city clock', () {
      final readyEnd = PlaceClock.instant(
        'Africa/Algiers',
        DateTime(2026, 12, 3, 20),
      );
      final deadline = deadlineEndOfDayIn('Europe/Paris', readyEnd, 1);
      expect(
        PlaceClock.wall('Europe/Paris', deadline),
        DateTime.utc(2026, 12, 4, 23, 59),
      );
      expect(deadline, DateTime.utc(2026, 12, 4, 22, 59));
    });

    test('without a zone the phone clock stands in, as before', () {
      final now = DateTime(2026, 12, 2, 10, 7);
      final zoned = pickupQuickWindowsIn(null, now);
      final plain = pickupQuickWindows(now);
      // The instants are the same moments, whichever way they are written.
      expect(zoned.today!.start.isAtSameMomentAs(plain.today!.start), isTrue);
      expect(zoned.tomorrow.end.isAtSameMomentAs(plain.tomorrow.end), isTrue);
      expect(zoned.next7.start.isAtSameMomentAs(plain.next7.start), isTrue);
      expect(
        deadlineEndOfDayIn(
          null,
          now,
          0,
        ).isAtSameMomentAs(deadlineEndOfDay(now, 0)),
        isTrue,
      );
    });

    testWidgets('each pickup chip fills both fields', (tester) async {
      final backend = _postingBackend();
      final container = containerFor(
        backend,
        now: () => DateTime(2026, 12, 2, 10, 7),
      );
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _clothingProducts()),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      final locale = Localizations.localeOf(
        tester.element(find.byType(RequestCreateScreen)),
      );

      // The seed opens on the review step; the timing questions are one back.
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();

      String? start() => _selectValue(tester, l.requestReadyFrom);
      String? end() => _selectValue(tester, l.requestReadyUntil);

      await tester.tap(_chip(l.requestPickupToday));
      await tester.pumpAndSettle();
      expect(
        start(),
        LocaleFormats.dateTime(locale, DateTime(2026, 12, 2, 10, 15)),
      );
      expect(
        end(),
        LocaleFormats.dateTime(locale, DateTime(2026, 12, 2, 23, 59)),
      );

      await tester.tap(_chip(l.requestPickupTomorrow));
      await tester.pumpAndSettle();
      expect(start(), LocaleFormats.dateTime(locale, DateTime(2026, 12, 3, 8)));
      expect(end(), LocaleFormats.dateTime(locale, DateTime(2026, 12, 3, 20)));

      await tester.tap(_chip(l.requestPickupNext7));
      await tester.pumpAndSettle();
      expect(
        start(),
        LocaleFormats.dateTime(locale, DateTime(2026, 12, 2, 10, 15)),
      );
      expect(
        end(),
        LocaleFormats.dateTime(locale, DateTime(2026, 12, 8, 23, 59)),
      );
    });

    testWidgets('Today is hidden after 23:45', (tester) async {
      final backend = _postingBackend();
      final container = containerFor(
        backend,
        now: () => DateTime(2026, 12, 2, 23, 46),
      );
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _clothingProducts()),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();

      expect(_chip(l.requestPickupToday), findsNothing);
      expect(_chip(l.requestPickupTomorrow), findsOneWidget);
    });

    testWidgets('a window chip clears a deadline it no longer fits', (
      tester,
    ) async {
      final backend = _postingBackend();
      // The fixture's days come from the same clock the chips read, or this
      // test would only pass on the calendar day it was written.
      final now = DateTime(2026, 12, 2, 10, 7);
      final container = containerFor(backend, now: () => now);
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      // A deadline that is before tomorrow's window ends.
      final seed = _seed(
        products: _clothingProducts(),
        readyStart: DateTime(now.year, now.month, now.day, 10),
        readyEnd: DateTime(now.year, now.month, now.day, 11),
        deadline: DateTime(now.year, now.month, now.day, 20),
      );
      await _pumpForm(tester, container: container, seed: seed, settle: false);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();

      expect(_selectValue(tester, l.requestDeadline), isNotNull);
      await tester.tap(_chip(l.requestPickupTomorrow));
      await tester.pumpAndSettle();
      expect(_selectValue(tester, l.requestDeadline), isNull);
    });

    testWidgets('each deadline chip fills the end of its day', (tester) async {
      final backend = _postingBackend();
      final container = await _signedIn(tester, backend);
      final until = DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day + 1,
        11,
      );
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _clothingProducts(), readyEnd: until),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      final locale = Localizations.localeOf(
        tester.element(find.byType(RequestCreateScreen)),
      );
      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();

      await tester.tap(_chip(l.requestDeadlineSameDay));
      await tester.pumpAndSettle();
      expect(
        _selectValue(tester, l.requestDeadline),
        LocaleFormats.dateTime(locale, deadlineEndOfDay(until, 0)),
      );

      await tester.tap(_chip(l.requestDeadlineNextDay));
      await tester.pumpAndSettle();
      expect(
        _selectValue(tester, l.requestDeadline),
        LocaleFormats.dateTime(locale, deadlineEndOfDay(until, 1)),
      );

      await tester.tap(_chip(l.requestDeadlineThreeDays));
      await tester.pumpAndSettle();
      expect(
        _selectValue(tester, l.requestDeadline),
        LocaleFormats.dateTime(locale, deadlineEndOfDay(until, 3)),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('an unfinished posting form is kept', () {
    testWidgets('a draft is restored after closing and reopening, and Start '
        'over clears it', (tester) async {
      final backend = _plainBackend();
      final container = await _signedIn(tester, backend);
      _useTallScreen(tester);

      await tester.pumpWidget(
        _host(container, const RequestCreateScreen(), [_paris, _algiers]),
      );
      await tester.pumpAndSettle();
      var l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _choosePlace(tester, l.requestPickupLocation);
      await _choosePlace(tester, l.requestDeliveryLocation);
      await tester.tap(find.text(l.actionNext));
      await tester.pumpAndSettle();
      await tester.enterText(_input(l.requestTitle), 'Wedding photographs');
      await tester.pump();

      // Leaving the form writes the draft.
      await tester.pumpWidget(_host(container, const SizedBox(), const []));
      await tester.pumpAndSettle();
      expect(
        await container.read(requestDraftStoreProvider).load(42),
        isNotNull,
      );

      await tester.pumpWidget(
        _host(container, const RequestCreateScreen(), const []),
      );
      await tester.pumpAndSettle();
      l = L.of(tester.element(find.byType(RequestCreateScreen)));
      expect(find.text(l.requestDraftKept), findsOneWidget);
      // It comes back on the step it was left on, with the typed title.
      expect(_inputText(tester, l.requestTitle), 'Wedding photographs');

      await tester.tap(find.text(l.actionBack));
      await tester.pumpAndSettle();
      expect(
        _selectValue(tester, l.requestPickupLocation),
        _paris.displayLabel,
      );

      await tester.tap(find.text(l.actionStartOver));
      await tester.pumpAndSettle();
      expect(find.text(l.requestDraftKept), findsNothing);
      expect(_selectValue(tester, l.requestPickupLocation), isNull);
      expect(await container.read(requestDraftStoreProvider).load(42), isNull);

      // Leave the form inside the test so its provider disposal runs here.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('a prefilled open starts fresh and replaces the draft only '
        'when left', (tester) async {
      final backend = _plainBackend();
      final container = await _signedIn(tester, backend);
      _useTallScreen(tester);
      final store = container.read(requestDraftStoreProvider);
      await store.save(
        _draft(store.begin(), pickup: _paris, title: 'Old half-written parcel'),
      );

      await tester.pumpWidget(
        _host(
          container,
          RequestCreateScreen(
            prefill: RequestRoutePrefill(
              pickup: _algiers,
              delivery: _oran,
              tripStops: [_algiers, _oran],
            ),
          ),
          const [],
        ),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      expect(find.text(l.requestDraftKept), findsNothing);
      expect(
        _selectValue(tester, l.requestPickupLocation),
        _algiers.displayLabel,
      );
      expect((await store.load(42))!.title, 'Old half-written parcel');

      // Leaving it is when it takes the old draft's place.
      await tester.pumpWidget(_host(container, const SizedBox(), const []));
      await tester.pumpAndSettle();
      expect((await store.load(42))!.pickup!.id, _algiers.id);
      expect((await store.load(42))!.title, isEmpty);
    });

    test(
      'a fresh container reads only the same sign-in and never exact coordinates',
      () async {
        final storage = MemoryStorage();
        final now = DateTime.utc(2026, 12, 11, 8);
        RequestDraftStore open({
          String sid = 'a',
          Duration age = Duration.zero,
        }) {
          final container = ProviderContainer(
            overrides: [
              tokenStoreProvider.overrideWithValue(
                FakeTokenStore(storage: storage),
              ),
              accountSessionProvider.overrideWithValue((
                accountId: 42,
                sid: sid,
              )),
              clockProvider.overrideWithValue(() => now.add(age)),
            ],
          );
          addTearDown(container.dispose);
          return container.read(requestDraftStoreProvider);
        }

        final first = open();
        final id = first.begin();
        await first.save(
          _draft(
            id,
            pickup: _paris,
            delivery: _algiers,
            title: 'Sealed envelope',
            step: 1,
          ),
        );
        final saved = storage.values['request_draft.42']!;
        expect(saved, isNot(contains('latitude')));
        expect(saved, isNot(contains('longitude')));
        final reopened = open(age: const Duration(hours: 23));
        final draft = await reopened.load(42);
        expect(draft?.title, 'Sealed envelope');
        expect(draft?.pickup?.id, _paris.id);
        expect(draft?.delivery?.id, _algiers.id);
        expect(draft?.generation, id);
        expect(draft?.step, 1);
        expect(await reopened.load(999), isNull);
        expect(await open(age: const Duration(hours: 24)).load(42), isNull);
        expect(storage.values, isEmpty);
        storage.values['request_draft.42'] = saved;
        expect(await open(sid: 'b').load(42), isNull);
        expect(storage.values, isEmpty);
        for (final bad in [
          'not-json',
          jsonEncode({'accountId': 42}),
          jsonEncode({...jsonDecode(saved) as Map, 'generation': ''}),
          jsonEncode({...jsonDecode(saved) as Map, 'products': <Object>[]}),
        ]) {
          storage.values['request_draft.42'] = bad;
          expect(await open().load(42), isNull);
          expect(storage.values, isEmpty);
        }
      },
    );

    test('an in-flight or late save cannot undo a clear or sign-out', () async {
      final storage = MemoryStorage();
      final store = RequestDraftStore(FakeTokenStore(storage: storage), (
        accountId: 42,
        sid: 'a',
      ), DateTime.now);
      final draft = _draft(store.begin(), title: 'Old');
      storage.writeGate = Completer<void>();
      final saving = store.save(draft);
      final clearing = store.clear(42);
      await store.save(draft);
      storage.writeGate!.complete();
      await saving;
      await clearing;
      expect(await store.load(42), isNull);
      final next = _draft(store.begin(), title: 'New');
      await store.save(next);
      await store.save(draft);
      expect((await store.load(42))?.title, 'New');
      await store.clearOnSignOut(42);
      await store.save(next);
      expect(storage.values, isEmpty);
    });

    testWidgets('a failed post keeps its operation key for the next press', (
      tester,
    ) async {
      var posts = 0;
      final backend = _postingBackend()
        ..handle(
          'POST',
          _createPath,
          (_) async => ++posts == 1
              ? const FakeResponse(503)
              : FakeResponse(201, _createdRequest()),
        );
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, backend);
      expect(posts, 1);
      final first = backend.lastTo('POST', _createPath)!.body;
      final key = first['idempotency_key'];
      expect(key, isA<String>().having((key) => key.length, 'length', 36));
      expect(
        (await container.read(requestDraftStoreProvider).load(42))?.generation,
        key,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.requestPostAction));
      await _tick(tester);
      expect(posts, 2);
      expect(backend.lastTo('POST', _createPath)!.body, first);
      expect(await container.read(requestDraftStoreProvider).load(42), isNull);
    });

    testWidgets(
      'a changed retry offers the existing parcel without resubmitting',
      (tester) async {
        final backend = _postingBackend()
          ..on(
            'POST',
            _createPath,
            const FakeResponse(409, {
              'code': 'idempotency_key_reused',
              'parcel_id': 73,
            }),
          );
        final container = await _signedIn(tester, backend);
        await _pumpForm(
          tester,
          container: container,
          seed: _seed(products: _documentsProducts),
          settle: false,
        );
        final l = L.of(tester.element(find.byType(RequestCreateScreen)));
        await _post(tester, l, backend);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(l.requestAlreadyCreated), findsOneWidget);
        final key = backend
            .lastTo('POST', _createPath)!
            .body['idempotency_key'];
        await tester.tap(find.text(l.paymentSuccessViewRequestAction));
        await tester.pumpAndSettle();
        expect(find.text('posted'), findsOneWidget);
        expect(
          GoRouterState.of(
            tester.element(find.text('posted')),
          ).pathParameters['id'],
          '73',
        );
        expect(backend.to('POST', _createPath), hasLength(1));
        expect(
          (await container.read(requestDraftStoreProvider).load(42))
              ?.generation,
          key,
        );
      },
    );

    testWidgets('a successful post clears the draft', (tester) async {
      final backend = _postingBackend();
      final container = await _signedIn(tester, backend);
      final store = container.read(requestDraftStoreProvider);
      await store.save(_draft(store.begin(), pickup: _paris));

      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, backend);

      expect(backend.to('POST', _createPath), hasLength(1));
      expect(await store.load(42), isNull);
      expect(
        await container.read(tokenStoreProvider).readRequestDraft(42),
        isNull,
      );
    });

    testWidgets('a created request awaiting payment is not called posted', (
      tester,
    ) async {
      final backend = _postingBackend()
        ..handle(
          'POST',
          _createPath,
          (_) async => FakeResponse(201, _createdAwaitingPayment()),
        );
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, backend);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('payment'), findsOneWidget);
      expect(find.text('posted'), findsNothing);
      expect(find.text(l.requestCreated), findsNothing);
    });

    testWidgets('a created request with no payment owed is called posted', (
      tester,
    ) async {
      final backend = _postingBackend();
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, backend);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('posted'), findsOneWidget);
      expect(find.text(l.requestCreated), findsOneWidget);
    });

    testWidgets('a replayed request pending approval is not called posted', (
      tester,
    ) async {
      final backend = _postingBackend()
        ..handle(
          'POST',
          _createPath,
          (_) async => FakeResponse(200, {
            ..._createdRequest(),
            'status': 'pending_approval',
          }),
        );
      final container = await _signedIn(tester, backend);
      await _pumpForm(
        tester,
        container: container,
        seed: _seed(products: _documentsProducts),
        settle: false,
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      await _post(tester, l, backend);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('posted'), findsOneWidget);
      expect(find.text('payment'), findsNothing);
      expect(find.text(l.requestCreated), findsNothing);
    });

    testWidgets(
      'a nested product refusal bounces to the parcel step and keeps the form',
      (tester) async {
        var posts = 0;
        final backend = _postingBackend()
          ..handle(
            'POST',
            _createPath,
            (_) async => ++posts == 1
                ? const FakeResponse(400, {
                    'products': [
                      {
                        'category': ['Unavailable.'],
                      },
                    ],
                  })
                : FakeResponse(201, _createdRequest()),
          );
        final container = await _signedIn(tester, backend);
        await _pumpForm(
          tester,
          container: container,
          seed: _seed(products: _documentsProducts),
          settle: false,
        );
        final l = L.of(tester.element(find.byType(RequestCreateScreen)));
        await _post(tester, l, backend);
        await tester.pumpAndSettle();

        expect(find.text(l.parcelProducts), findsOneWidget);
        expect(find.text(l.formServerRefusedOnStep), findsOneWidget);
        expect(find.text(l.staleTitle), findsOneWidget);
        expect(find.text(l.staleTryAgain), findsOneWidget);
        expect(find.text('posted'), findsNothing);
        final first = backend.lastTo('POST', _createPath)!.body;

        await _scrollTo(tester, find.text(l.actionRefresh));
        await tester.tap(find.text(l.actionRefresh));
        await tester.pumpAndSettle();
        expect(find.text(l.staleTitle), findsNothing);

        await tester.tap(find.text(l.actionNext));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.actionNext));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.requestPostAction));
        for (var i = 0; i < 40 && posts < 2; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        await tester.pump(const Duration(milliseconds: 400));

        expect(posts, 2);
        expect(backend.lastTo('POST', _createPath)!.body, first);
        expect(find.text('posted'), findsOneWidget);
        expect(find.text(l.requestCreated), findsOneWidget);
      },
    );

    testWidgets('an untouched form keeps nothing to restore', (tester) async {
      final backend = _plainBackend();
      final container = await _signedIn(tester, backend);
      _useTallScreen(tester);

      await tester.pumpWidget(
        _host(container, const RequestCreateScreen(), const []),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host(container, const SizedBox(), const []));
      await tester.pumpAndSettle();

      expect(await container.read(requestDraftStoreProvider).load(42), isNull);
    });

    testWidgets("another user's draft is not restored", (tester) async {
      final backend = _plainBackend();
      final container = await _signedIn(tester, backend);
      final other = RequestDraftStore(container.read(tokenStoreProvider), (
        accountId: 999,
        sid: 'other',
      ), DateTime.now);
      await other.save(
        _draft(other.begin(), pickup: _paris, title: 'Not mine'),
      );
      expect((await other.load(999))?.title, 'Not mine');

      await _pumpForm(tester, container: container, device: _tall);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      expect(find.text(l.requestDraftKept), findsNothing);
      expect(_selectValue(tester, l.requestPickupLocation), isNull);
    });
  });

  // -------------------------------------------------------------------------
  group("a request's times read on the city clock", () {
    testWidgets('the deadline reads on the delivery city clock', (
      tester,
    ) async {
      final tokyo = _place(303, 'Tokyo', 'JP', zone: 'Asia/Tokyo');
      // 15:30 UTC is the next calendar day in Tokyo and not on this phone.
      final deadline = DateTime.utc(2026, 12, 2, 15, 30);
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle(
          'GET',
          '/api/parcels/42',
          (_) async => FakeResponse(200, {
            ..._createdRequest(),
            'pickup_place': _placeJson(_paris),
            'delivery_place': _placeJson(tokyo),
            'deadline_at': deadline.toIso8601String(),
          }),
        )
        ..handle(
          'GET',
          '/api/parcels/42/pricing',
          (_) async => FakeResponse(200, _requestPricing()),
        )
        ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
      final container = await _signedIn(tester, backend);
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 42),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(RequestDetailScreen)));
      final locale = Localizations.localeOf(
        tester.element(find.byType(RequestDetailScreen)),
      );

      final cityClock = LocaleFormats.dateTime(
        locale,
        deadline,
        zone: 'Asia/Tokyo',
      );
      final phoneClock = LocaleFormats.dateTime(locale, deadline);
      final dates = find.text(l.requestDatesSection);
      await _scrollTo(tester, dates);
      await tester.tap(dates);
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text(l.requestDeadline));
      expect(find.text(cityClock), findsOneWidget);
      // The two readings differ, and it is the city's that is on screen.
      expect(cityClock, isNot(phoneClock));
      expect(find.text(phoneClock), findsNothing);
      // The screen says whose clock it is showing.
      expect(find.text(l.journeyLocalTime('Tokyo')), findsOneWidget);

      // Flush the detail screen's disposal before the test ends.
      await tester.pump();
      await tester.pump();
    });
  });

  group('Product proof checkpoint and replacement guard', () {
    Map<String, dynamic> proofCatalogue() {
      final tree =
          jsonDecode(jsonEncode(testParcelCategories)) as Map<String, dynamic>;
      for (final node in tree['categories'] as List) {
        if ((node as Map)['key'] == 'documents') {
          node['proof_prompt'] = {'en': 'Show the paper', 'fr': 'x', 'ar': 'y'};
        }
      }
      return tree;
    }

    XFile proofJpeg() => XFile.fromData(
      Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0]),
      name: 'proof.jpg',
      mimeType: 'image/jpeg',
    );

    Future<void> pumpReal(WidgetTester tester, [int frames = 10]) async {
      for (var i = 0; i < frames; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('saves the draft before the proof camera opens', (
      tester,
    ) async {
      final gate = Completer<XFile?>();
      final camera = FakeImagePicker(onPick: (_) => gate.future);
      final backend = _postingBackend()
        ..on('GET', _categoriesPath, FakeResponse(200, proofCatalogue()));
      final container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
          pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
          imagePickerProvider.overrideWithValue(camera),
        ],
      );
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await _toParcelStep(tester, container);
      await _chooseProduct(tester, ['Documents']);
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));

      final take = find.descendant(
        of: find.byType(ProductProof),
        matching: find.text(l.parcelProofTakePhoto),
      );
      await tester.ensureVisible(take);
      await tester.tap(take);
      await pumpReal(tester, 20);

      expect(camera.picks, [ImageSource.camera]);
      expect(camera.imageBounds, [(itemPhotoMaxEdge, itemPhotoMaxEdge)]);
      expect(camera.imageQualities, [itemPhotoQuality]);
      final draft = await container.read(requestDraftStoreProvider).load(42);
      expect(draft, isNotNull);

      gate.complete(null);
      await pumpReal(tester, 5);
    });

    testWidgets('Next waits while a replacement proof uploads', (tester) async {
      final upload = Completer<FakeResponse>();
      final backend = _postingBackend()
        ..on('GET', _categoriesPath, FakeResponse(200, proofCatalogue()))
        ..handle('POST', '/api/parcels/proofs', (_) => upload.future);
      final container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
          pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
          productProofFilePickerProvider.overrideWithValue(
            () async => proofJpeg(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await _pumpForm(
        tester,
        container: container,
        device: _tall,
        seed: _seed(
          products: const [ProductDraft(category: 'documents', proofId: 5)],
        ),
      );
      final l = L.of(tester.element(find.byType(RequestCreateScreen)));
      for (
        var i = 0;
        i < 3 && find.text(l.parcelProofReplace).evaluate().isEmpty;
        i++
      ) {
        await tester.tap(find.text(l.actionBack));
        await tester.pumpAndSettle();
      }
      final replace = find.descendant(
        of: find.byType(ProductProof),
        matching: find.text(l.parcelProofReplace),
      );
      await tester.ensureVisible(replace);
      await tester.tap(replace);
      await pumpReal(tester, 10);
      expect(find.text(l.parcelProofUploading), findsOneWidget);

      await tester.tap(find.text(l.actionNext));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ProductProof), findsOneWidget);
      expect(find.text(l.parcelProofUploading), findsOneWidget);

      upload.complete(const FakeResponse(201, {'id': 6}));
      await pumpReal(tester, 20);
      expect(find.text(l.parcelProofReady), findsOneWidget);

      for (
        var i = 0;
        i < 3 && find.text(l.requestPostAction).evaluate().isEmpty;
        i++
      ) {
        await tester.tap(find.text(l.actionNext));
        await _settleQuotes(tester);
      }
      await _post(tester, l, backend);
      expect(backend.to('POST', _createPath).single.body['products'], [
        {'category': 'documents', 'total_value_eur_cents': 0, 'proof_id': 6},
      ]);
    });
  });
}
