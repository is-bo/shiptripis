/// Phase 8F-B: the posting form's validation, and the required item photo.
///
/// The device findings these cover, in the owner's words:
///
/// > A required field was left empty. The app allowed progression. Later it
/// > warned about the field and returned to that step. After the owner filled
/// > the field, the Next button would no longer progress.
///
/// > Pressing Post with dimensions missing returned the owner to the parcel
/// > step. But nothing clearly explained the problem.
///
/// Three defects compounded into that. The client treated dimensions as
/// optional while the server required them, so the form waved the sender past
/// a step the server would refuse. The refusal came back keyed to `length_cm`,
/// `width_cm` and `height_cm` — keys no widget on the screen rendered — so the
/// jump back to the parcel step said nothing at all. And [AppTextField] feeds
/// its server `errorText` straight into `TextFormField.validator`, so one
/// standing server error kept `Form.validate()` false while the only code that
/// cleared server errors sat behind that same gate: the Next button was dead
/// for the rest of the form's life, with no way out but to abandon it.
///
/// So these tests are about *recovery* rather than happy paths. Does the button
/// work the instant the field is fixed; is the reason ever invisible; can a
/// step be skipped. Plus the new rule — one photo of the actual item, required,
/// uploaded before the request exists so a failed upload can never leave a live
/// request with nothing to show.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/components/status.dart';
import 'package:shiptrip/design/theme.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/parcel_catalogue.dart';
import 'package:shiptrip/features/auth/verify_email_screen.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/requests/request_form_parts.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/parcel_catalogue_fixture.dart';
import 'support/request_form_walk.dart';

const _stagePath = '/api/parcels/media';
const _createPath = '/api/parcels/delivery/v1';
const _categoriesPath = '/api/parcels/categories';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

/// The smallest thing that is really a JPEG, so `MultipartFile.fromFile` has
/// bytes to read and the transport is exercised rather than stubbed.
final _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, ...List<int>.filled(64, 0)];

/// A real file on disk. Cleanup is best-effort: Windows keeps the handle open
/// until the multipart stream is collected, so a strict delete would fail the
/// test on teardown rather than on anything it asserts.
String _photoFile([String name = 'item.jpg']) {
  final dir = Directory.systemTemp.createTempSync('shiptrip-item-photo');
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS reclaims it; the assertions above have already run.
    }
  });
  // `Platform.pathSeparator`, not `/`: a mixed-separator path on Windows makes
  // `XFile.name` hand back a directory segment too, which would be the test
  // lying about what the app sends.
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  return (file..writeAsBytesSync(_jpeg)).path;
}

Map<String, dynamic> _stagedMedia({int id = 501}) => {
  'id': id,
  'purpose': 'item_photo',
  'content_type': 'image/jpeg',
  'bytes': 2048,
  'created_at': '2026-09-04T09:00:00Z',
};

CanonicalPlace _place(int id, String name, String country) =>
    CanonicalPlace.fromJson({
      'id': id,
      'country_code': country,
      'place_type': 'locality',
      'name': name,
      'display_label': name,
      'parent_name': '',
      'matching_locality': {'id': id, 'name': name},
    });

final _paris = _place(101, 'Paris', 'FR');
final _algiers = _place(202, 'Algiers', 'DZ');

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

/// The form under test, on a router that can actually answer its pickers.
///
/// The screen reaches the canonical-place picker through a *named route*, so a
/// bare `MaterialApp` cannot drive it at all and every interesting step sits
/// behind step one. This stands a stub in for that route which pops a canned
/// place, which is what makes the rest of the form reachable from a test.
class _FormHarness {
  _FormHarness(
    this.backend, {
    this.picker,
    this.pendingPicks,
    this.imagePicker,
  });

  final FakeBackend backend;
  final storage = MemoryStorage();
  final ItemPhotoPicker? picker;

  /// For a test about the real picker guard: the store holding the pending-pick
  /// marker, and the one `ImagePicker` the real [itemPhotoPickerProvider] asks.
  final FakePendingPickStore? pendingPicks;
  final ImagePicker? imagePicker;

  /// Places the stub picker route hands back, in order.
  final places = <CanonicalPlace>[_paris, _algiers];

  late final ProviderContainer container;
  bool emailConfirmed = true;

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool restoringPhoto = false,
    bool emailConfirmed = true,

    /// Opens on the size page with everything before it answered.
    List<ProductDraft>? sizeOf,
  }) async {
    this.emailConfirmed = emailConfirmed;
    backend.handle(
      'GET',
      '/api/me',
      (_) => FakeResponse(200, {
        ...meFixture(),
        'is_email_verified': this.emailConfirmed,
      }),
    );
    backend.on('GET', _categoriesPath, FakeResponse(200, testParcelCategories));
    final tokens = FakeTokenStore(storage: storage);
    container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        sessionCoreProvider.overrideWithValue(backend.session),
        fakeApiClient(backend),
        pendingPickStoreProvider.overrideWithValue(
          pendingPicks ?? FakePendingPickStore(),
        ),
        if (picker != null) itemPhotoPickerProvider.overrideWithValue(picker!),
        if (imagePicker != null)
          imagePickerProvider.overrideWithValue(imagePicker!),
      ],
    );
    addTearDown(container.dispose);
    await launchPumped(tester, container);
    if (sizeOf != null) {
      await keepFormDraft(
        container,
        pickup: _paris,
        delivery: _algiers,
        products: sizeOf,
        step: 3,
      );
    }

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 869);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          locale: locale,
          supportedLocales: supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          theme: buildAppTheme(brightness: Brightness.light, locale: locale),
          builder: (context, inner) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: const Size(411, 869),
              viewPadding: const EdgeInsets.only(top: 24),
              padding: const EdgeInsets.only(top: 24),
            ),
            child: inner ?? const SizedBox.shrink(),
          ),
          routerConfig: GoRouter(
            initialLocation: '/host/screen',
            routes: [
              GoRoute(
                path: '/host',
                builder: (_, _) => const Scaffold(body: SizedBox.shrink()),
                routes: [
                  GoRoute(
                    path: 'screen',
                    builder: (_, _) => const RequestCreateScreen(),
                  ),
                ],
              ),
              GoRoute(
                path: '/auth/verify-email',
                name: Routes.verifyEmail,
                builder: (_, _) => const VerifyEmailScreen(email: ''),
              ),
              GoRoute(
                path: '/location/pick',
                name: Routes.locationPicker,
                builder: (_, _) => _StubPlacePicker(
                  onReady: () => places.isEmpty ? null : places.removeAt(0),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // A draft with a pending photo checks the real filesystem first.
    if (restoringPhoto) {
      for (
        var i = 0;
        i < 100 && !_present(find.byType(SingleChildScrollView));
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await tester.pumpAndSettle();
  }

  L l(WidgetTester tester) =>
      L.of(tester.element(find.byType(RequestCreateScreen)));
}

/// Pops a canned place as soon as it is pushed.
class _StubPlacePicker extends StatefulWidget {
  const _StubPlacePicker({required this.onReady});

  final CanonicalPlace? Function() onReady;

  @override
  State<_StubPlacePicker> createState() => _StubPlacePickerState();
}

class _StubPlacePickerState extends State<_StubPlacePicker> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop(widget.onReady());
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}

/// A file large enough to fail the client-side ceiling.
String _oversizedFile() {
  final dir = Directory.systemTemp.createTempSync('shiptrip-big-photo');
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS reclaims it.
    }
  });
  final file = File('${dir.path}${Platform.pathSeparator}big.jpg');
  file.writeAsBytesSync(<int>[
    ..._jpeg,
    ...List<int>.filled(10 * 1024 * 1024, 0),
  ]);
  return file.path;
}

/// A picker that always hands back the same file, and records how it was asked.
ItemPhotoPicker _pickerReturning(String path, {List<ImageSource>? calls}) =>
    (source) async {
      calls?.add(source);
      return XFile(path, mimeType: 'image/jpeg', name: 'item.jpg');
    };

// ---------------------------------------------------------------------------
// Finders and assertions
// ---------------------------------------------------------------------------

/// The photo while it says [state]: said to a screen reader, since the picture
/// itself shows it.
Finder _photoSays(String state, L l) => find.byWidgetPredicate(
  (w) =>
      w is Semantics && w.properties.label == '${l.requestItemPhoto}. $state',
);

Finder _button(String label) => find.widgetWithText(AppButton, label);

/// Every error string the user can currently read.
///
/// Assembled from the three places this design puts one — a text field's own
/// decoration, a select field's footnote, and a notice — because the original
/// defect was a form that knew something was wrong and rendered it nowhere.
List<String> _visibleErrors(WidgetTester tester) => [
  for (final field in tester.widgetList<TextField>(find.byType(TextField)))
    if (field.decoration?.errorText != null) field.decoration!.errorText!,
  for (final field in tester.widgetList<AppSelectField>(
    find.byType(AppSelectField),
  ))
    if (field.errorText != null) field.errorText!,
  for (final tile in tester.widgetList<AppCheckTile>(find.byType(AppCheckTile)))
    if (tile.errorText != null) tile.errorText!,
  // A line under the choice or the place it is about, in the danger ink.
  for (final line in tester.widgetList<Text>(find.byType(Text)))
    if (line.style?.color == AppColorScheme.light.danger && line.data != '*')
      line.data!,
  for (final notice in tester.widgetList<InfoNotice>(find.byType(InfoNotice)))
    // Tone is what separates a complaint from a fact. The route step carries
    // a privacy notice that is neither wrong nor the user's to fix.
    if (notice.tone == StatusTone.bad) notice.message,
];

bool _showsError(WidgetTester tester, String message) =>
    _visibleErrors(tester).contains(message);

/// Scrolls [target] into view, whether it is above or below the fold.
///
/// The page lays out every field, so a target is always in the tree; what
/// varies is whether it is on screen to be tapped or read.
Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

/// Taps a photo control and waits for the work it starts to show up.
///
/// Deliberately not `pumpAndSettle`: while an upload is in flight the section
/// shows an indeterminate progress indicator, which never settles, so
/// `pumpAndSettle` would time out on a screen that is behaving correctly.
/// Picking also touches the filesystem and the network, and neither obeys the
/// pumped clock — hence the `runAsync` pauses between frames. [until] is a
/// question about what the user can see, so it is answered by the same tree
/// the assertions read.
Future<void> _tapPhotoAction(
  WidgetTester tester,
  Finder control, {
  required bool Function() until,
  int maxFrames = 200,
}) async {
  await _reveal(tester, control);
  await tester.tap(control);
  for (var frame = 0; frame < maxFrames; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    if (until()) return;
  }
  fail('the photo action never reached the state the test was waiting for');
}

/// True when [finder] currently matches something.
bool _present(Finder finder) => finder.evaluate().isNotEmpty;

/// The text input inside the field captioned [label].
///
/// By caption rather than by index: a field's label is a sibling of its input
/// (this design system keeps labels above the border rather than floating in
/// it), so `widgetWithText` cannot reach the input and a positional finder
/// would silently move whenever the step is reordered.
Finder _input(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextField),
);

Future<void> _choosePlace(WidgetTester tester, String label) =>
    tapInForm(tester, formRow(label));

/// Answers "Where and when?" and leaves it.
Future<void> _completeRouteStep(
  WidgetTester tester,
  _FormHarness harness,
) async {
  final l = harness.l(tester);
  await _choosePlace(tester, l.requestPickupLocation);
  await _choosePlace(tester, l.requestDeliveryLocation);
  await chooseFormDates(tester);
  await formNext(tester);
}

/// Walks the form to the parcel's own page.
Future<void> _toItemStep(
  WidgetTester tester,
  _FormHarness harness, {
  List<String> kind = const ['Clothing', 'Clothes'],
}) async {
  await _completeRouteStep(tester, harness);
  await chooseFormKind(tester, kind);
  await formNext(tester);
}

const _phone = [
  ProductDraft(
    category: 'electronics',
    subcategory: 'phones',
    weight: '0.4',
    value: '60',
  ),
];

void main() {
  // -------------------------------------------------------------------------
  testWidgets('an unconfirmed email is said on the first page, and goes away '
      'once confirmed', (tester) async {
    final harness = _FormHarness(
      FakeBackend()
        ..on('POST', '/api/auth/verify-email', const FakeResponse(204)),
    );
    await harness.pump(tester, emailConfirmed: false);
    final l = harness.l(tester);
    expect(find.text(l.requestConfirmEmailFirst), findsOneWidget);

    await tester.tap(find.text(l.payoutSetupVerifyEmail));
    await tester.pumpAndSettle();
    expect(find.byType(VerifyEmailScreen), findsOneWidget);
    harness.emailConfirmed = true;
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text(l.actionConfirm));
    await tester.pumpAndSettle();

    expect(find.byType(VerifyEmailScreen), findsNothing);
    expect(find.byType(RequestCreateScreen), findsOneWidget);
    expect(find.text(l.requestConfirmEmailFirst), findsNothing);
  });

  testWidgets('a confirmed member is not told to confirm', (tester) async {
    final harness = _FormHarness(FakeBackend());
    await harness.pump(tester);
    expect(find.text(harness.l(tester).requestConfirmEmailFirst), findsNothing);
  });

  group('a required field blocks its own step', () {
    testWidgets('an untouched form is not already shouting', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);

      expect(_visibleErrors(tester), isEmpty);
    });

    testWidgets('Next stays on the step and says what is missing', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();

      // Still on the first page.
      expect(find.text(l.requestPickupLocation), findsOneWidget);
      expect(find.byType(ParcelKindTile), findsNothing);
      // And now saying so, beside the fields and in the footer.
      expect(_showsError(tester, l.validationRequired), isTrue);
      expect(find.text(l.formFixCountBeforeContinuing(5)), findsOneWidget);
    });

    testWidgets('the reason survives coming back to the step', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();
      expect(_showsError(tester, l.validationRequired), isTrue);

      // A revealed step stays revealed. Finding it silent again on a second
      // look is how a sender ends up pressing a button that does nothing with
      // no idea what it wants.
      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();
      expect(_showsError(tester, l.validationRequired), isTrue);
    });

    testWidgets('Next works the moment the fields are filled', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();
      expect(find.byType(ParcelKindTile), findsNothing);

      await _choosePlace(tester, l.requestPickupLocation);
      await _choosePlace(tester, l.requestDeliveryLocation);
      await chooseFormDates(tester);

      // One press. Not two, not "press it again now that it has re-rendered".
      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();

      expect(find.byType(ParcelKindTile), findsWidgets);
    });
  });

  // -------------------------------------------------------------------------
  group('the parcel step', () {
    testWidgets('refuses to advance without the item photo, and says which '
        'fields are missing', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      expect(find.text(l.requestItemPhotoAdd), findsOneWidget);
      expect(_visibleErrors(tester), isEmpty);

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();

      // Still on the parcel step, with the photo named as the thing missing.
      expect(_showsError(tester, l.requestItemPhotoRequired), isTrue);
      await _reveal(tester, find.text(l.requestTitle));
      expect(find.text(l.requestTitle), findsOneWidget);
    });

    testWidgets('electronics without a size cannot leave the size page, and '
        'it says which size to choose', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester, sizeOf: _phone);
      final l = harness.l(tester);

      expect(_visibleErrors(tester), isEmpty);
      await formNext(tester);

      // Still on the size page, and it says what is missing.
      expect(find.text(l.requestSizeTitle), findsOneWidget);
      expect(_showsError(tester, l.requestSizeRequired), isTrue);
      expect(_showsError(tester, l.requestDimensionsPartialFix), isFalse);
    });

    testWidgets('a half-filled exact set is explained, both ways out named', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester, sizeOf: _phone);
      final l = harness.l(tester);

      await tapInForm(tester, find.text(l.requestSizeExact));
      await _reveal(tester, find.text(l.requestLength));
      await tester.enterText(_input(l.requestLength), '30');
      await tester.pumpAndSettle();
      await formNext(tester);
      expect(_showsError(tester, l.requestDimensionsPartialFix), isTrue);

      // Clearing it is one of the two ways out, and it works — leaving no
      // size at all, which is asked for by name.
      await _reveal(tester, find.text(l.requestLength));
      await tester.enterText(_input(l.requestLength), '');
      await tester.pumpAndSettle();
      expect(_showsError(tester, l.requestDimensionsPartialFix), isFalse);
      expect(_showsError(tester, l.requestSizeRequired), isTrue);
    });

    testWidgets('choosing a preset fills the sides and hides the fields', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester, sizeOf: _phone);
      final l = harness.l(tester);

      // Each answer says what it means, and nothing is measured yet.
      expect(find.text(l.requestSizeSmallHelp), findsOneWidget);
      expect(find.text(l.requestSizeMediumHelp), findsOneWidget);
      expect(find.text(l.requestLength), findsNothing);

      await tapInForm(tester, find.text(l.requestSizeMedium));
      expect(find.text(l.requestLength), findsNothing);

      // The preset wrote its three sides into the ordinary fields: switching
      // to the exact answer shows the numbers it stood for.
      await tapInForm(tester, find.text(l.requestSizeExact));
      await _reveal(tester, find.text(l.requestLength));
      String value(String label) =>
          tester.widget<TextField>(_input(label)).controller!.text;
      expect(value(l.requestLength), '40');
      expect(value(l.requestWidth), '30');
      expect(value(l.requestHeight), '20');
    });

    testWidgets('clothing asks for a size only as an option, never as a '
        'requirement', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(
        tester,
        sizeOf: const [
          ProductDraft(
            category: 'clothing',
            subcategory: 'clothes',
            weight: '1.2',
            value: '35',
          ),
        ],
      );
      final l = harness.l(tester);

      // The size is on offer, says it is optional, and does not hold the page.
      expect(find.textContaining(l.fieldOptional), findsOneWidget);
      await tester.tap(_button(l.actionNext));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l.requestReviewTitle), findsOneWidget);
    });

    testWidgets('direct documents are one tap and ask for no item entry, size, '
        'quantity, weight or value', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      // One tap on Documents: no sub-type to pick, and the server's envelope
      // weight is stated in place of the typed fields.
      await _toItemStep(tester, harness, kind: ['Documents']);
      final l = harness.l(tester);
      expect(find.text(l.parcelEnvelopeWeight('0.5 kg')), findsOneWidget);
      expect(find.text(l.requestTitle), findsNothing);
      expect(find.text(l.requestDimensions), findsNothing);
      expect(find.text(l.parcelQuantity), findsNothing);
      expect(find.text(l.parcelLineWeight), findsNothing);
      expect(find.text(l.parcelLineValue), findsNothing);
      expect(find.byType(AppAmountField), findsNothing);

      // The shared photo and note still apply to direct documents.
      expect(find.text(l.requestItemPhotoAdd), findsOneWidget);
      expect(find.text(l.requestItemPhotoHelpDocuments), findsOneWidget);
      expect(_button(l.requestItemPhotoFromGallery), findsOneWidget);
      await tapInForm(tester, _button(l.requestAddNote));
      expect(
        find.text('${l.requestHandlingNotes} · ${l.fieldOptional}'),
        findsOneWidget,
      );
      // There is no size page for them: four pages, not five.
      expect(find.byKey(const ValueKey('step-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('step-4')), findsNothing);
    });

    testWidgets('the title asks what is inside and there is no description '
        'field', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _reveal(tester, find.text(l.requestTitle));
      expect(find.text('What are you sending?'), findsOneWidget);
      expect(find.text('Description'), findsNothing);
      // The note is one quiet line until it is asked for.
      await tapInForm(tester, _button(l.requestAddNote));
      final notes = find.text('${l.requestHandlingNotes} · ${l.fieldOptional}');
      await _reveal(tester, notes);
      expect(notes, findsOneWidget);
    });

    testWidgets('the weight unit is still kg, in its own slot', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      // 8F-A moved `kg` and `€` off the top edge of a 48-point icon slot.
      // Nothing here may put them back.
      await _reveal(tester, find.text(l.requestWeightUnit));
      expect(find.text(l.requestWeightUnit), findsOneWidget);
      await _reveal(tester, find.text('€'));
      expect(find.text('€'), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  group('the item photo', () {
    testWidgets(
      'a restored file from another pick is never staged as the item photo',
      (tester) async {
        // The phone ended the app while the identity check's picker was open
        // (its marker is still stored); its copy of the ID file finishes late
        // and answers the parcel photo's pick. The guard throws it away before
        // the screen sees it.
        final idFile = _photoFile('id-document.jpg');
        final backend = FakeBackend()
          ..handle(
            'POST',
            _stagePath,
            (_) => FakeResponse(201, _stagedMedia()),
          );
        final harness = _FormHarness(
          backend,
          pendingPicks: FakePendingPickStore(marker: 'identityDocument:abc'),
          imagePicker: FakeImagePicker()..onPick = (_) async => XFile(idFile),
        );
        await harness.pump(tester);
        await _toItemStep(tester, harness);
        final l = harness.l(tester);

        await _tapPhotoAction(
          tester,
          _button(l.requestItemPhotoFromGallery),
          until: () => _present(find.text(l.profilePhotoUncertain)),
        );

        expect(backend.to('POST', _stagePath), isEmpty, reason: 'no upload');
        expect(_photoSays(l.requestItemPhotoReady, l), findsNothing);
        expect(File(idFile).existsSync(), isFalse, reason: 'thrown away');
      },
    );

    testWidgets('gallery: picking uploads it and shows it as ready', (
      tester,
    ) async {
      final calls = <ImageSource>[];
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile(), calls: calls),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
      );

      expect(calls, [ImageSource.gallery]);
      expect(backend.to('POST', _stagePath), hasLength(1));
      expect(_photoSays(l.requestItemPhotoReady, l), findsOneWidget);
      // Changing and removing it are offered once there is one, on the photo.
      await tapInForm(tester, find.text(l.requestItemPhotoReplace));
      expect(formRow(l.requestItemPhotoTakePhoto), findsOneWidget);
      expect(formRow(l.requestItemPhotoFromGallery), findsOneWidget);
      expect(formRow(l.requestItemPhotoRemove), findsOneWidget);
    });

    testWidgets('the preview decodes at its drawn width, not the file size', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
      );

      // K5: a 2048 px pick is ~12 MB decoded; the 180 dp preview needs a
      // fraction of that.
      final preview = find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is ResizeImage &&
            (w.image as ResizeImage).imageProvider is FileImage,
      );
      expect(preview, findsOneWidget);
      final resize = tester.widget<Image>(preview).image as ResizeImage;
      // The harness runs at a device pixel ratio of 1.
      expect(resize.width, tester.getSize(preview).width.ceil());
      expect(resize.height, isNull);
    });

    testWidgets('camera: the same path, asked of the other source', (
      tester,
    ) async {
      final calls = <ImageSource>[];
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile(), calls: calls),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoTakePhoto),
        until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
      );

      expect(calls, [ImageSource.camera]);
      expect(_photoSays(l.requestItemPhotoReady, l), findsOneWidget);
    });

    testWidgets('a file this device will not send is refused on the spot', (
      tester,
    ) async {
      final backend = FakeBackend();
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_oversizedFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      // Answered immediately, not held back until Next is pressed. A sender
      // whose gallery sheet closes with nothing on screen concludes the app
      // is broken, and picks the same photo again.
      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(find.text(l.requestItemPhotoTooLarge)),
      );

      expect(find.text(l.requestItemPhotoTooLarge), findsOneWidget);
      // Nothing crossed the wire: the ceiling is checked before the upload,
      // not discovered by sending ten megabytes up a mobile uplink.
      expect(backend.to('POST', _stagePath), isEmpty);
      // And the requirement is still unmet, so the step still blocks.
      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();
      await _reveal(tester, find.text(l.requestTitle));
      expect(find.text(l.requestTitle), findsOneWidget);
    });

    testWidgets('a wrong file type is refused on the spot too', (tester) async {
      final backend = FakeBackend();
      final harness = _FormHarness(
        backend,
        picker: (source) async => XFile(
          _photoFile('scan.pdf'),
          mimeType: 'application/pdf',
          name: 'scan.pdf',
        ),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(find.text(l.requestItemPhotoTypeNotAllowed)),
      );

      expect(find.text(l.requestItemPhotoTypeNotAllowed), findsOneWidget);
      expect(backend.to('POST', _stagePath), isEmpty);
    });

    testWidgets('removing it puts the requirement back', (tester) async {
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
      );
      expect(_photoSays(l.requestItemPhotoReady, l), findsOneWidget);

      await tapInForm(tester, find.text(l.requestItemPhotoReplace));
      await tapInForm(tester, formRow(l.requestItemPhotoRemove));

      expect(_button(l.requestItemPhotoFromGallery), findsOneWidget);
      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();
      expect(_showsError(tester, l.requestItemPhotoRequired), isTrue);
    });

    testWidgets('a failed upload keeps the file and offers Retry', (
      tester,
    ) async {
      var attempt = 0;
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) {
          attempt++;
          return attempt == 1
              ? const FakeResponse(503, {
                  'code': 'parcel_photo_storage_unavailable',
                  'detail': 'Photo storage is temporarily unavailable.',
                })
              : FakeResponse(200, _stagedMedia());
        });
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(find.text(l.actionRetry)),
      );

      // The photo is still selected — nobody is being sent back to the gallery
      // for a picture they already took.
      expect(find.text(l.requestItemPhotoReplace), findsOneWidget);
      // A retryable failure is shown in the waiting tone rather than the error
      // one: nothing is wrong with the photo, and telling the sender otherwise
      // would send them looking for a different picture.
      expect(find.text(l.requestItemPhotoStorageUnavailable), findsOneWidget);
      expect(
        _showsError(tester, l.requestItemPhotoStorageUnavailable),
        isFalse,
      );

      // The retry notice sits under the photo, below the category chips on a
      // phone screen; a tap has to reach it first.
      await tester.ensureVisible(find.text(l.actionRetry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionRetry));
      for (
        var frame = 0;
        frame < 200 && backend.to('POST', _stagePath).length < 2;
        frame++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The status line is above the notice the tap scrolled down to.
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();

      expect(_photoSays(l.requestItemPhotoReady, l), findsOneWidget);
      // Both attempts carried one key, so the server has one row, not two.
      final sends = backend.to('POST', _stagePath);
      expect(sends, hasLength(2));
      expect(
        sends.first.body['idempotency_key'],
        sends.last.body['idempotency_key'],
      );
    });

    testWidgets(
      'the camera waits for the draft and stays closed if storage refuses',
      (tester) async {
        final calls = <ImageSource>[];
        final harness = _FormHarness(
          FakeBackend(),
          picker: _pickerReturning(_photoFile(), calls: calls),
        );
        await harness.pump(tester);
        await _toItemStep(tester, harness);
        harness.storage.writeError = StateError('keystore unavailable');
        final l = harness.l(tester);
        await _tapPhotoAction(
          tester,
          _button(l.requestItemPhotoTakePhoto),
          until: () => _present(find.text(l.photoPickBlocked)),
        );
        expect(calls, isEmpty);
        expect(harness.backend.to('POST', _stagePath), isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'the camera can see the checkpoint before a picked file disappears',
      (tester) async {
        final absent = _photoFile();
        File(absent).deleteSync();
        late final _FormHarness harness;
        String? checkpoint;
        harness = _FormHarness(
          FakeBackend(),
          picker: (source) async {
            checkpoint = harness.storage.values['request_draft.42'];
            return XFile(absent);
          },
        );
        await harness.pump(tester);
        await _toItemStep(tester, harness);
        final l = harness.l(tester);
        await _tapPhotoAction(
          tester,
          _button(l.requestItemPhotoTakePhoto),
          until: () => _present(find.text(l.profilePhotoUnreadable)),
        );
        expect(checkpoint, contains(_paris.displayLabel));
        expect(harness.backend.to('POST', _stagePath), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    for (final state in ['staged', 'pending', 'gone']) {
      testWidgets('a reopened draft handles a $state photo', (tester) async {
        final path = _photoFile();
        final backend = FakeBackend()
          ..on(
            'POST',
            _stagePath,
            state == 'staged'
                ? FakeResponse(201, _stagedMedia())
                : const FakeResponse(503),
          );
        final first = _FormHarness(backend, picker: _pickerReturning(path));
        await first.pump(tester);
        await _toItemStep(tester, first);
        final l = first.l(tester);
        await _tapPhotoAction(
          tester,
          _button(l.requestItemPhotoFromGallery),
          until: () => _present(
            state == 'staged'
                ? _photoSays(l.requestItemPhotoReady, l)
                : find.text(l.actionRetry),
          ),
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();

        final next = _FormHarness(backend);
        final record = first.storage.values['request_draft.42']!;
        next.storage.values['request_draft.42'] = state == 'gone'
            ? jsonEncode({
                ...jsonDecode(record) as Map,
                'photoFilePath': '$path.missing',
              })
            : record;
        await next.pump(tester, restoringPhoto: true);
        expect(find.text(l.requestDraftKept), findsOneWidget);
        if (state == 'staged') {
          expect(_photoSays(l.requestItemPhotoReady, l), findsOneWidget);
        } else if (state == 'pending') {
          backend.on('POST', _stagePath, FakeResponse(201, _stagedMedia()));
          await tester.ensureVisible(find.text(l.actionRetry));
          await _tapPhotoAction(
            tester,
            find.text(l.actionRetry),
            until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
          );
          final requests = backend.to('POST', _stagePath);
          expect(requests, hasLength(2));
          expect(
            requests.last.body['idempotency_key'],
            requests.first.body['idempotency_key'],
          );
        } else {
          expect(find.text(l.requestItemPhotoRequired), findsWidgets);
          expect(find.text(l.actionRetry), findsNothing);
        }
      });
    }

    testWidgets('the upload states its content type and sends real bytes', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _tapPhotoAction(
        tester,
        _button(l.requestItemPhotoFromGallery),
        until: () => _present(_photoSays(l.requestItemPhotoReady, l)),
      );

      final sent = backend.lastTo('POST', _stagePath)!;
      expect(sent.body['photo__filename'], 'item.jpg');
      // Stated rather than left to the transport to infer from a gallery path
      // that may carry no extension at all.
      expect(sent.body['photo__content_type'], 'image/jpeg');
      expect((sent.body['idempotency_key'] as String).isNotEmpty, isTrue);

      // Staging a photo creates no request. That ordering is what makes "no
      // live request without an image" structurally true rather than hopeful.
      expect(backend.to('POST', _createPath), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('a stale server error is superseded by an edit', () {
    test('a rejected field stops blocking as soon as it is changed', () {
      const map = FieldErrorMap({
        'title': ['Titles like this are not accepted.'],
      });

      expect(map.touchesAny(const ['title']), isTrue);

      final afterEdit = map.without(const ['title']);
      expect(afterEdit['title'], isNull);
      expect(afterEdit.isEmpty, isTrue);
    });

    test('correcting one field leaves the others rejected', () {
      const map = FieldErrorMap({
        'title': ['Not accepted.'],
        'actual_weight_kg': ['Too heavy for this corridor.'],
      });

      final afterWeightEdit = map.without(const ['actual_weight_kg']);

      expect(afterWeightEdit['actual_weight_kg'], isNull);
      // Correcting a weight says nothing about a title.
      expect(afterWeightEdit['title'], 'Not accepted.');
    });

    test('an untouched map is returned unchanged rather than rebuilt', () {
      const map = FieldErrorMap({
        'title': ['Not accepted.'],
      });
      expect(identical(map.without(const ['description']), map), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  group('step navigation', () {
    testWidgets('tapping a future step does not skip its prerequisites', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await tester.tap(find.byKey(const ValueKey('step-4')));
      await tester.pumpAndSettle();

      expect(find.text(l.requestPickupLocation), findsOneWidget);
      expect(find.text(l.requestReviewTitle), findsNothing);
    });

    testWidgets('going back preserves what was typed', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _reveal(tester, find.text(l.requestTitle));
      await tester.enterText(_input(l.requestTitle), 'Wedding photographs');
      await tester.pumpAndSettle();

      await formBack(tester);
      await formBack(tester);
      expect(find.text(l.requestWhereWhenTitle), findsOneWidget);

      await formNext(tester);
      await formNext(tester);

      await _reveal(tester, find.text(l.requestTitle));
      expect(find.text('Wedding photographs'), findsOneWidget);
    });

    testWidgets('a completed step can be returned to from the indicator', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await tester.tap(find.byKey(const ValueKey('step-0')));
      await tester.pumpAndSettle();

      expect(find.text(l.requestWhereWhenTitle), findsOneWidget);
    });

    testWidgets('Post never submits data the device knows is incomplete', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle(
          'POST',
          _createPath,
          (_) => const FakeResponse(201, <String, dynamic>{}),
        );
      final harness = _FormHarness(backend);
      await harness.pump(tester);
      final l = harness.l(tester);

      for (var i = 0; i < 5; i++) {
        await tester.tap(_button(l.actionNext));
        await tester.pumpAndSettle();
      }

      // Not one request left the device. Relying on a 400 to discover what the
      // form already knew is exactly what made Post feel like a trap.
      expect(backend.to('POST', _createPath), isEmpty);
      expect(_visibleErrors(tester), isNotEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('a step opens at its top', () {
    /// How far the form's own page is scrolled.
    double offsetOf(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    Finder kinds() => find.byType(ParcelKindTile);

    testWidgets('Next shows the parcel step from its first question', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await _choosePlace(tester, l.requestPickupLocation);
      await _choosePlace(tester, l.requestDeliveryLocation);
      await chooseFormDates(tester);
      // Scrolling the step being left is what used to carry its offset over.
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();

      expect(offsetOf(tester), 0);
      expect(find.text(l.requestTypesTitle), findsOneWidget);
      expect(kinds().first.hitTestable(), findsOneWidget);
    });

    testWidgets('Back keeps the answers and opens the route step at its top', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      await _reveal(tester, find.text(l.requestTitle));
      await tester.enterText(_input(l.requestTitle), 'Wedding photographs');
      await tester.pumpAndSettle();

      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      expect(offsetOf(tester), greaterThan(0));

      await formBack(tester);
      expect(offsetOf(tester), 0);
      await formBack(tester);
      expect(offsetOf(tester), 0);
      // The places chosen before are still the places shown.
      expect(find.text('Paris'), findsWidgets);
      expect(find.text('Algiers'), findsWidgets);

      // And the title typed on the parcel's page survives the return.
      await formNext(tester);
      await formNext(tester);
      await _reveal(tester, find.text(l.requestTitle));
      expect(find.text('Wedding photographs'), findsOneWidget);
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets('a refused Next brings the missing photo into view '
          '(${locale.languageCode})', (tester) async {
        final harness = _FormHarness(FakeBackend());
        await harness.pump(tester, locale: locale);
        await _toItemStep(tester, harness);
        final l = harness.l(tester);
        final photo = find.text(l.requestItemPhotoAdd);

        // Far enough down the page that the photo is above the fold, not
        // merely out of reach.
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -900),
        );
        await tester.pumpAndSettle();
        expect(offsetOf(tester), greaterThan(0));
        expect(photo.hitTestable(), findsNothing);

        await formNext(tester);

        // Still on the parcel's page, with its first missing answer brought
        // back on screen rather than left above the fold.
        expect(find.text(l.requestTitle), findsOneWidget);
        expect(photo.hitTestable(), findsOneWidget);
      });
    }

    testWidgets('a refused Next on the kinds says to choose one', (
      tester,
    ) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      await _completeRouteStep(tester, harness);
      final l = harness.l(tester);

      expect(_visibleErrors(tester), isEmpty);
      await formNext(tester);
      expect(find.text(l.requestTypesTitle), findsOneWidget);
      expect(_showsError(tester, l.validationSelectOne), isTrue);

      // A kind that only groups others still asks for one of them.
      await tapInForm(tester, formKind('Clothing'));
      await formNext(tester);
      expect(find.text(l.requestTypesTitle), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  group('the wire contract', () {
    test('a draft carries the staged photo and omits empty dimensions', () {
      final draft = DeliveryRequestDraft(
        pickupPlaceId: 101,
        deliveryPlaceId: 202,
        readyWindowStart: DateTime.utc(2026, 9, 5, 10),
        readyWindowEnd: DateTime.utc(2026, 9, 5, 12),
        deadlineAt: DateTime.utc(2026, 9, 8),
        products: const [
          ParcelProduct(
            category: 'clothing',
            subcategory: 'clothes',
            quantity: 1,
            totalWeightKg: 2.5,
            totalValueEurCents: 12500,
          ),
        ],
        title: 'Small box',
        itemPhotoMediaId: 501,
        acknowledgements: const SafetyAcknowledgements(
          descriptionIsAccurate: true,
          itemIsLegal: true,
          noProhibitedGoods: true,
          declaredValueIsAccurate: true,
          customsResponsibilitiesUnderstood: true,
        ),
      );

      final json = draft.toJson();
      expect(json['item_photo_media_id'], 501);
      // The form no longer asks for a description, so none is sent.
      expect(json.containsKey('description'), isFalse);
      // Absent, not null: the server accepts an omitted set, and the client has
      // no business inventing a measurement nobody took.
      expect(json.containsKey('length_cm'), isFalse);
      expect(json.containsKey('width_cm'), isFalse);
      expect(json.containsKey('height_cm'), isFalse);
      // Weight and value travel per product line, never as parcel totals.
      expect(json.containsKey('actual_weight_kg'), isFalse);
      expect(json.containsKey('declared_value_eur_cents'), isFalse);
      expect(json['products'], [
        {
          'category': 'clothing',
          'subcategory': 'clothes',
          'quantity': 1,
          'total_weight_kg': '2.50',
          'total_value_eur_cents': 12500,
        },
      ]);
    });

    test('a documents envelope becomes value zero with no weight or quantity '
        'on the wire', () {
      final categories = [
        for (final raw in testParcelCategories['categories']! as List)
          ParcelCategory.fromJson(raw as Map<String, dynamic>),
      ];
      final products = parsedProducts(const [
        ProductDraft(category: 'documents'),
      ], categories);
      expect(products, isNotNull);

      final draft = DeliveryRequestDraft(
        pickupPlaceId: 101,
        deliveryPlaceId: 202,
        readyWindowStart: DateTime.utc(2026, 9, 5, 10),
        readyWindowEnd: DateTime.utc(2026, 9, 5, 12),
        deadlineAt: DateTime.utc(2026, 9, 8),
        products: products!,
        // What the screen defaults to for a direct-documents parcel.
        title: 'Documents',
        itemPhotoMediaId: 501,
        acknowledgements: const SafetyAcknowledgements.none(),
      );

      final json = draft.toJson();
      expect(json['title'], 'Documents');
      expect(json['products'], [
        {'category': 'documents', 'total_value_eur_cents': 0},
      ]);
    });

    test('all three dimensions travel together when they are given', () {
      final draft = DeliveryRequestDraft(
        pickupPlaceId: 101,
        deliveryPlaceId: 202,
        readyWindowStart: DateTime.utc(2026, 9, 5, 10),
        readyWindowEnd: DateTime.utc(2026, 9, 5, 12),
        deadlineAt: DateTime.utc(2026, 9, 8),
        products: const [
          ParcelProduct(
            category: 'clothing',
            subcategory: 'clothes',
            quantity: 1,
            totalWeightKg: 2.5,
            totalValueEurCents: 12500,
          ),
        ],
        lengthCm: 30,
        widthCm: 20,
        heightCm: 10,
        title: 'Small box',
        itemPhotoMediaId: 501,
        acknowledgements: const SafetyAcknowledgements(
          descriptionIsAccurate: true,
          itemIsLegal: true,
          noProhibitedGoods: true,
          declaredValueIsAccurate: true,
          customsResponsibilitiesUnderstood: true,
        ),
      );

      final json = draft.toJson();
      expect(json['length_cm'], '30.00');
      expect(json['width_cm'], '20.00');
      expect(json['height_cm'], '10.00');
    });

    test('a served request names its item photo', () {
      final request = DeliveryRequest.fromJson({
        'id': 77,
        'sender_id': 42,
        'status': 'open',
        'schema_version': 3,
        'title': 'Documents',
        'description': 'A sealed folder',
        'handling_notes': '',
        'category': 'documents',
        'fragile': false,
        'item_photo_media_id': 501,
        'media': [
          _stagedMedia(),
          {..._stagedMedia(id: 502), 'purpose': 'attachment'},
        ],
      });

      expect(request.hasItemPhoto, isTrue);
      expect(request.itemPhotoMediaId, 501);
      expect(request.media.where((m) => m.isItemPhoto).map((m) => m.id), [501]);
    });

    test('a legacy row with no purpose is not promoted to the photo slot', () {
      final media = ParcelMedia.fromJson({
        'id': 9,
        'content_type': 'image/jpeg',
        'bytes': 10,
      });
      expect(media.purpose, ParcelMediaPurpose.unknown);
      expect(media.isItemPhoto, isFalse);
    });

    testWidgets('a photo URL is fetched, never assembled from a key', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/parcels/77/media/501/url',
          const FakeResponse(200, {
            'url': 'https://storage.invalid/signed?X-Amz-Expires=300',
            'expires_in': 300,
          }),
        );
      final harness = _FormHarness(backend);
      await harness.pump(tester);

      final url = await tester.runAsync(
        () => harness.container
            .read(requestRepositoryProvider)
            .photoUrl(requestId: 77, mediaId: 501),
      );

      expect(url, startsWith('https://storage.invalid/signed'));
    });

    testWidgets('a storage failure is retryable and keeps its code', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle(
          'POST',
          _stagePath,
          (_) => const FakeResponse(503, {
            'code': 'parcel_photo_storage_unavailable',
            'detail': 'Photo storage is temporarily unavailable.',
          }),
        );
      final harness = _FormHarness(backend);
      await harness.pump(tester);

      Object? thrown;
      await tester.runAsync(() async {
        try {
          await harness.container
              .read(requestRepositoryProvider)
              .stageItemPhoto(
                filePath: _photoFile(),
                fileName: 'item.jpg',
                contentType: 'image/jpeg',
              );
        } catch (error) {
          thrown = error;
        }
      });

      final failure = thrown as ApiException;
      expect(failure.code.raw, 'parcel_photo_storage_unavailable');
      expect(failure.isRetryable, isTrue);
    });

    testWidgets('a refused media type is the user\'s to fix, not ours', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle(
          'POST',
          _stagePath,
          (_) => const FakeResponse(415, {
            'code': 'parcel_photo_media_type_unsupported',
            'detail': 'Only JPEG / PNG / WebP images are allowed.',
          }),
        );
      final harness = _FormHarness(backend);
      await harness.pump(tester);

      Object? thrown;
      await tester.runAsync(() async {
        try {
          await harness.container
              .read(requestRepositoryProvider)
              .stageItemPhoto(
                filePath: _photoFile('item.pdf'),
                fileName: 'item.pdf',
                contentType: 'image/jpeg',
              );
        } catch (error) {
          thrown = error;
        }
      });

      final failure = thrown as ApiException;
      expect(failure.kind, ApiFailureKind.validation);
      // Not "try again in a moment": the fix is the user's, and it is specific.
      expect(failure.isRetryable, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  group('accessibility and Arabic', () {
    testWidgets('every new string is translated in French and Arabic', (
      tester,
    ) async {
      for (final locale in const [Locale('fr'), Locale('ar')]) {
        final harness = _FormHarness(FakeBackend());
        await harness.pump(tester, locale: locale);
        final l = harness.l(tester);

        // A key that fell back to English would read identically to `en`, and
        // that is exactly what a missing translation looks like at runtime.
        expect(l.requestItemPhoto, isNot('Photo of the item'));
        expect(
          l.requestItemPhotoRequired,
          isNot('A photo of the item is required.'),
        );
        expect(l.fieldOptional, isNot('Optional'));
        expect(
          l.formFixBeforeContinuing,
          isNot('Fix the highlighted field before continuing.'),
        );
        expect(l.requestSizeRequired, isNot('Choose a size'));
        expect(l.requestTitle, isNot("What's inside?"));

        // Leave the form inside the test: its requests provider schedules a
        // disposal when the tree goes, and the test runner checks for pending
        // timers before the tear-down that would flush it.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the form lays out right-to-left in Arabic', (tester) async {
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester, locale: const Locale('ar'));

      expect(
        Directionality.of(tester.element(find.byType(RequestCreateScreen))),
        TextDirection.rtl,
      );
    });

    testWidgets('the photo controls are real buttons to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final backend = FakeBackend()
        ..handle('POST', _stagePath, (_) => FakeResponse(201, _stagedMedia()));
      final harness = _FormHarness(
        backend,
        picker: _pickerReturning(_photoFile()),
      );
      await harness.pump(tester);
      await _toItemStep(tester, harness);
      final l = harness.l(tester);

      // Announced *and* operable. A control a screen reader names but cannot
      // press is the defect Phase 8E went through the app to remove.
      await _reveal(tester, _button(l.requestItemPhotoFromGallery));
      final gallery = find.bySemanticsLabel(l.requestItemPhotoFromGallery);
      expect(gallery, findsWidgets);
      expect(
        tester
            .getSemantics(gallery.first)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('a blocked step puts its reason in a live region', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final harness = _FormHarness(FakeBackend());
      await harness.pump(tester);
      final l = harness.l(tester);

      await tester.tap(_button(l.actionNext));
      await tester.pumpAndSettle();

      // `InfoNotice` is a live region, so the refusal is spoken rather than
      // only painted — the only feedback a screen-reader user gets from a
      // button that declines to advance.
      expect(find.byType(InfoNotice), findsWidgets);
      expect(
        find.bySemanticsLabel(l.formFixCountBeforeContinuing(5)),
        findsWidgets,
      );
      handle.dispose();
    });
  });
}
