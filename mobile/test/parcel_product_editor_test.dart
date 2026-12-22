/// The real [ProductEditor] over the server catalogue fixture.
///
/// Covers the sender-facing product picker: one-tap selectable parents with
/// optional children, envelopes beside regular lines, editing and stale
/// choices, line totals and warnings, and the private proof (required at
/// create, never sent in the quote). Nothing reaches the network: the real
/// request repository talks to [FakeBackend] and the proof picker is a fake.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/parcel_catalogue.dart';
import 'package:shiptrip/features/common/formatters.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/product_proof.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/parcel_catalogue_fixture.dart';

const _phone360 = DeviceProfile(name: '360x800', size: Size(360, 800));
const _largeText360 = DeviceProfile(
  name: '360x800 large text',
  size: Size(360, 800),
  textScale: 1.6,
);

const _proofPrompt = <String, String>{
  'en': 'Attach the document',
  'fr': 'Joignez le document',
  'ar': 'أرفق المستند',
};

const _zeroRefusal = <String, String>{
  'en': 'Enter a number greater than zero',
  'fr': 'Saisissez un nombre supérieur à zéro',
  'ar': 'أدخل رقمًا أكبر من صفر',
};

const _quantityRefusal = <String, String>{
  'en': 'Enter a whole number from 1 to 999',
  'fr': 'Saisissez un nombre entier de 1 à 999',
  'ar': 'أدخل عددًا صحيحًا من 1 إلى 999',
};

const _zeroes = ['0', '0.0', '0.00', '0,00', '00'];

/// The smallest bytes the proof sniffer accepts as a JPEG.
const _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x00];

/// Lines that make every optional path render at once: a selectable parent
/// with an optional child and approval, a proof-and-warning line, and a stale
/// subcategory.
const _stressLines = [
  ProductDraft(
    category: 'documents',
    quantity: '2',
    weight: '1.50',
    value: '25.00',
  ),
  ProductDraft(category: 'medicine'),
  ProductDraft(
    category: 'clothing',
    subcategory: 'retired_child',
    quantity: '1',
    weight: '1',
    value: '10',
  ),
];

List<Map<String, dynamic>> _rawRoots() =>
    (testParcelCategories['categories']! as List).cast<Map<String, dynamic>>();

List<ParcelCategory> _parse(List<Map<String, dynamic>> raw) => [
  for (final node in raw) ParcelCategory.fromJson(node),
];

/// The untouched server fixture: `documents` is an envelope at 0.5 kg.
List<ParcelCategory> _fixtureCatalogue() => _parse(_rawRoots());

/// The fixture with the picker flags the editor has to handle: `documents` is
/// a selectable actual-weight parent with an optional `books` child, the
/// parent needs approval and the child does not, and `medicine` asks for a
/// proof.
List<ParcelCategory> _pickerCatalogue() {
  final raw = <Map<String, dynamic>>[];
  for (final root in _rawRoots()) {
    final key = root['key'];
    if (key == 'documents') {
      raw.add(
        Map<String, dynamic>.from(root)
          ..remove('weight_mode')
          ..remove('default_weight_kg')
          ..['requires_approval'] = true
          ..['children'] = <Map<String, dynamic>>[
            {
              'key': 'books',
              'labels': {'en': 'Books', 'fr': 'Livres', 'ar': 'كتب'},
              'icon': 'local_mall',
              'sort_order': 10,
              'requires_approval': false,
              'selectable': true,
              'children': <Map<String, dynamic>>[],
            },
          ],
      );
    } else if (key == 'medicine') {
      raw.add(Map<String, dynamic>.from(root)..['proof_prompt'] = _proofPrompt);
    } else {
      raw.add(root);
    }
  }
  return _parse(raw);
}

/// The fixture with the envelope proof prompt switched on.
List<ParcelCategory> _proofCatalogue() => _parse([
  for (final root in _rawRoots())
    if (root['key'] == 'documents')
      Map<String, dynamic>.from(root)..['proof_prompt'] = _proofPrompt
    else
      root,
]);

/// The fixture plus a retired root staff made non-selectable.
List<ParcelCategory> _retiredCatalogue() => _parse([
  ..._rawRoots(),
  {
    'key': 'retired',
    'labels': {'en': 'Retired', 'fr': 'Retiré', 'ar': 'متوقف'},
    'icon': 'category',
    'sort_order': 80,
    'selectable': false,
    'children': <Map<String, dynamic>>[],
  },
]);

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

/// Pumps [ProductEditor] in the app's theme and localisations, over a scoped
/// container whose HTTP layer is [backend] and whose proof picker is [pickFile].
Future<_EditorHostState> _pumpEditor(
  WidgetTester tester, {
  required List<ParcelCategory> categories,
  List<ProductDraft> lines = const [ProductDraft()],
  bool showErrors = false,
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone360,
  FakeBackend? backend,
  Future<XFile?> Function()? pickFile,
  FakeImagePicker? imagePicker,
  Future<bool> Function()? onBeforePick,
  bool routed = false,
  List<RouteBase> extraRoutes = const [],
}) async {
  final fake = backend ?? FakeBackend();
  // Signed out, so the proof widget keeps one steady account for the whole
  // test and the fake server is never asked for `/api/me`.
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(coreFor(fake, signedIn: false)),
      fakeApiClient(fake),
      pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
      if (pickFile != null)
        productProofFilePickerProvider.overrideWithValue(pickFile),
      if (imagePicker != null)
        imagePickerProvider.overrideWithValue(imagePicker),
    ],
  );
  final key = GlobalKey<_EditorHostState>();
  await pumpApp(
    tester,
    Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: _EditorHost(
            key: key,
            categories: categories,
            initialLines: lines,
            initialShowErrors: showErrors,
            onBeforePick: onBeforePick,
          ),
        ),
      ),
    ),
    container: container,
    locale: locale,
    device: device,
    routed: routed,
    extraRoutes: extraRoutes,
  );
  await tester.pumpAndSettle();
  return key.currentState!;
}

/// Holds the editor's drafts the way the posting form does: every emission
/// becomes the next `lines` prop, so the editor's echo rule is exercised too.
class _EditorHost extends StatefulWidget {
  const _EditorHost({
    required this.categories,
    required this.initialLines,
    required this.initialShowErrors,
    this.onBeforePick,
    this.head,
    super.key,
  });

  final List<ParcelCategory> categories;
  final List<ProductDraft> initialLines;
  final bool initialShowErrors;
  final Future<bool> Function()? onBeforePick;
  final List<Widget> Function(BuildContext context, VoidCallback? edit)? head;

  @override
  State<_EditorHost> createState() => _EditorHostState();
}

class _EditorHostState extends State<_EditorHost> {
  late List<ProductDraft> _lines = widget.initialLines;
  late bool _showErrors = widget.initialShowErrors;
  final List<List<ProductDraft>> emissions = [];

  List<ProductDraft> get drafts => _lines;
  List<ProductDraft> get last => emissions.isEmpty ? _lines : emissions.last;

  void setShowErrors(bool value) => setState(() => _showErrors = value);

  void setLines(List<ProductDraft> lines) => setState(() => _lines = lines);

  void _onChanged(List<ProductDraft> lines) {
    emissions.add(lines);
    setState(() => _lines = lines);
  }

  @override
  Widget build(BuildContext context) => ProductEditor(
    lines: _lines,
    categories: widget.categories,
    onChanged: _onChanged,
    showErrors: _showErrors,
    onBeforePick: widget.onBeforePick,
    head: widget.head,
  );
}

L _l(WidgetTester tester) => L.of(tester.element(find.byType(ProductEditor)));

Finder _chip(String label) => find.widgetWithText(ChoiceChip, label);

Finder _button(String label) => find.widgetWithText(AppButton, label);

Finder _input(String label, {bool first = true}) {
  final fields = find.ancestor(
    of: find.text(label),
    matching: find.byType(AppTextField),
  );
  return find.descendant(
    of: first ? fields.first : fields.last,
    matching: find.byType(TextField),
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enter(
  WidgetTester tester,
  String label,
  String value, {
  bool first = true,
}) async {
  final input = _input(label, first: first);
  await tester.ensureVisible(input);
  await tester.pump();
  await tester.enterText(input, value);
  await tester.pumpAndSettle();
}

/// Pumps frames (and lets real async finish) until [target] is on screen.
Future<void> _waitFor(WidgetTester tester, Finder target) async {
  for (var frame = 0; frame < 120; frame++) {
    if (target.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  fail('the proof upload never finished');
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  testWidgets('Documents is selected in one tap and keeps optional Books', (
    tester,
  ) async {
    final categories = _pickerCatalogue();
    final host = await _pumpEditor(tester, categories: categories);
    final l = _l(tester);

    expect(find.text(l.parcelChooseCategory), findsOneWidget);
    await _tap(tester, _chip('Documents'));

    expect(host.last.single, const ProductDraft(category: 'documents'));
    expect(host.last.single.subcategory, isNull);
    // The default title is the selected node's label, with actual-weight
    // fields rather than an envelope.
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text(l.parcelChooseCategory), findsNothing);
    expect(find.text(l.parcelChooseSubcategory), findsNothing);
    expect(find.text(l.parcelOptionalType), findsOneWidget);
    expect(_chip('Books'), findsOneWidget);
    expect(find.text(l.parcelProductDescription), findsOneWidget);
    expect(find.text(l.parcelQuantity), findsOneWidget);
    expect(find.text(l.parcelLineWeight), findsOneWidget);
    expect(find.text(l.parcelLineValue), findsOneWidget);
    expect(find.text(l.parcelApprovalNotice), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(host.last.single.quantity, '1');
    final quantityField = tester.widget<TextField>(_input(l.parcelQuantity));
    expect(quantityField.controller?.text, '1');
    expect(quantityField.enabled, isNot(false));

    await _enter(tester, l.parcelQuantity, '2');
    await _enter(tester, l.parcelLineWeight, '1.50');
    await _enter(tester, l.parcelLineValue, '25.00');

    final declared = parsedProducts(host.last, categories);
    expect(declared, isNotNull);
    final product = declared!.single;
    expect(product.category, 'documents');
    expect(product.subcategory, isNull);
    expect(product.quantity, 2);
    expect(product.totalWeightKg, 1.5);
    expect(product.totalValueEurCents, 2500);
    expect(product.isEnvelope, isFalse);

    // Books is optional under Documents; choosing it governs the line, and its
    // own requiresApproval (false) replaces the parent's.
    await _tap(tester, _chip('Books'));
    expect(host.last.single.subcategory, 'books');
    expect(find.text('Documents'), findsOneWidget);
    expect(_chip('Books'), findsOneWidget);
    expect(find.text(l.parcelApprovalNotice), findsNothing);
    final child = parsedProducts(host.last, categories)!.single;
    expect(child.category, 'documents');
    expect(child.subcategory, 'books');
    expect(child.quantity, 2);
    expect(child.totalWeightKg, 1.5);
    expect(child.totalValueEurCents, 2500);
    expect(child.isEnvelope, isFalse);
  });

  testWidgets(
    'envelopes hide count, weight, value and description beside regular lines',
    (tester) async {
      final categories = _fixtureCatalogue();
      final host = await _pumpEditor(
        tester,
        categories: categories,
        lines: const [
          ProductDraft(
            category: 'documents',
            description: 'Hidden in envelope',
          ),
          ProductDraft(
            category: 'clothing',
            subcategory: 'clothes',
            description: 'Blue shirt',
            quantity: '2',
            weight: '1.50',
            value: '25.00',
          ),
        ],
      );
      final l = _l(tester);
      final context = tester.element(find.byType(ProductEditor));
      final envelopeWeight = l.parcelEnvelopeWeight(formatWeight(context, 0.5));

      expect(find.text(envelopeWeight), findsOneWidget);
      // Only the regular line has description, count, weight and value.
      expect(find.text(l.parcelProductDescription), findsOneWidget);
      expect(find.text(l.parcelQuantity), findsOneWidget);
      expect(find.text(l.parcelLineWeight), findsOneWidget);
      expect(find.text(l.parcelLineValue), findsOneWidget);
      expect(find.text(l.parcelLineTotalsHelp), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(4));
      expect(find.text(l.parcelEnvelopeOnce), findsNothing);

      await _enter(tester, l.parcelQuantity, '3');
      expect(host.last[1].quantity, '3');
      final mixed = parsedProducts(host.last, categories);
      expect(mixed, isNotNull);
      expect(mixed, hasLength(2));
      final envelope = mixed![0];
      expect(envelope.isEnvelope, isTrue);
      expect(envelope.quantity, 1);
      expect(envelope.totalWeightKg, 0.5);
      expect(envelope.totalValueEurCents, 0);
      expect(envelope.subcategory, isNull);
      expect(envelope.description, isNull);
      expect(envelope.toJson(), {
        'category': 'documents',
        'total_value_eur_cents': 0,
      });
      final regular = mixed[1];
      expect(regular.isEnvelope, isFalse);
      expect(regular.quantity, 3);
      expect(regular.totalWeightKg, 1.5);
      expect(regular.totalValueEurCents, 2500);
      expect(regular.description, 'Blue shirt');
      expect(regular.toJson(), {
        'category': 'clothing',
        'subcategory': 'clothes',
        'description': 'Blue shirt',
        'quantity': 3,
        'total_weight_kg': '1.50',
        'total_value_eur_cents': 2500,
      });

      // A second envelope is refused, and the refusal is shown once errors are
      // revealed; removing it restores a valid declaration.
      await _tap(tester, _button(l.parcelAddProduct));
      await _tap(tester, _chip('Documents'));
      expect(host.last, hasLength(3));
      expect(parsedProducts(host.last, categories), isNull);
      host.setShowErrors(true);
      await tester.pumpAndSettle();
      expect(find.text(l.parcelEnvelopeOnce), findsOneWidget);
      expect(find.text(envelopeWeight), findsNWidgets(2));

      await _tap(tester, find.byIcon(Icons.delete_outline_rounded).last);
      expect(host.last, hasLength(2));
      expect(find.text(l.parcelEnvelopeOnce), findsNothing);
      expect(parsedProducts(host.last, categories), isNotNull);
    },
  );

  testWidgets('weight and value ceilings add up every declared line', (
    tester,
  ) async {
    final categories = _fixtureCatalogue();
    final host = await _pumpEditor(
      tester,
      categories: categories,
      showErrors: true,
      lines: const [
        ProductDraft(
          category: 'clothing',
          subcategory: 'clothes',
          description: 'Blue shirt',
          quantity: '1',
          weight: '60',
          value: '600000',
        ),
        ProductDraft(
          category: 'clothing',
          subcategory: 'clothes',
          description: 'Red dress',
          quantity: '1',
          weight: '60',
          value: '600000',
        ),
      ],
    );
    final l = _l(tester);

    expect(find.text(l.parcelTotalWeightExceeded), findsOneWidget);
    expect(find.text(l.parcelTotalValueExceeded), findsOneWidget);
    expect(parsedProducts(host.last, categories), isNull);

    await _enter(tester, l.parcelLineWeight, '30');
    await _enter(tester, l.parcelLineValue, '100');
    expect(host.last.first.weight, '30');
    expect(host.last.first.value, '100');
    expect(host.last.first.description, 'Blue shirt');
    expect(host.last.last.description, 'Red dress');
    expect(find.text(l.parcelTotalWeightExceeded), findsNothing);
    expect(find.text(l.parcelTotalValueExceeded), findsNothing);
    final declared = parsedProducts(host.last, categories)!;
    expect(
      [for (final line in declared) line.description],
      ['Blue shirt', 'Red dress'],
    );
    expect(declared.first.totalWeightKg, 30);
    expect(declared.first.totalValueEurCents, 10000);
    expect(declared.last.totalWeightKg, 60);
    expect(declared.last.totalValueEurCents, 60000000);
  });

  testWidgets('edit, remove, a stale child and a vanished category', (
    tester,
  ) async {
    final categories = _fixtureCatalogue();
    final host = await _pumpEditor(
      tester,
      categories: categories,
      lines: const [
        ProductDraft(
          category: 'clothing',
          subcategory: 'retired_child',
          description: 'Blue shirt',
          quantity: '1',
          weight: '1',
          value: '10',
        ),
        ProductDraft(
          category: 'other',
          quantity: '1',
          weight: '1',
          value: '10',
        ),
      ],
    );
    final l = _l(tester);

    // A subcategory the catalogue no longer offers is flagged; its siblings
    // stay tappable.
    expect(find.text(l.parcelCategoryUnavailable), findsOneWidget);
    expect(find.text(l.parcelChooseSubcategory), findsOneWidget);
    expect(_chip('Clothes'), findsOneWidget);
    expect(catalogueNodeFor(host.drafts.first, categories), isNull);
    expect(parsedProducts(host.drafts, categories), isNull);

    await _tap(tester, _chip('Shoes'));
    expect(host.last.first.category, 'clothing');
    expect(host.last.first.subcategory, 'shoes');
    expect(host.last.first.description, 'Blue shirt');
    expect(find.text(l.parcelCategoryUnavailable), findsNothing);
    expect(parsedProducts(host.last, categories), isNotNull);

    // Edit the second line from Other to the Documents envelope.
    await _tap(tester, find.byTooltip(l.parcelChangeProduct).last);
    expect(find.text(l.parcelChooseCategory), findsOneWidget);
    await _tap(tester, _chip('Documents'));
    expect(host.last, hasLength(2));
    expect(host.last[1].category, 'documents');
    expect(host.last[1].subcategory, isNull);
    final context = tester.element(find.byType(ProductEditor));
    final envelopeWeight = l.parcelEnvelopeWeight(formatWeight(context, 0.5));
    expect(find.text(envelopeWeight), findsOneWidget);

    // Removing the second line leaves one, so no remove control remains.
    expect(find.byTooltip(l.parcelRemoveProduct), findsNWidgets(2));
    await _tap(tester, find.byTooltip(l.parcelRemoveProduct).last);
    expect(host.last, hasLength(1));
    expect(host.last.single.category, 'clothing');
    expect(host.last.single.subcategory, 'shoes');
    expect(host.last.single.description, 'Blue shirt');
    expect(
      tester
          .widget<TextField>(_input(l.parcelProductDescription))
          .controller
          ?.text,
      'Blue shirt',
    );
    expect(
      parsedProducts(host.last, categories)!.single.description,
      'Blue shirt',
    );
    expect(find.byTooltip(l.parcelRemoveProduct), findsNothing);

    // A category that vanished from the catalogue is reported unavailable.
    host.setLines(const [
      ProductDraft(category: 'gone', quantity: '1', weight: '1', value: '10'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text(l.parcelChooseCategory), findsOneWidget);
    expect(find.text(l.parcelCategoryUnavailable), findsOneWidget);
    expect(parsedProducts(host.drafts, categories), isNull);
  });

  testWidgets('a retired category shows as a disabled selected choice', (
    tester,
  ) async {
    final categories = _retiredCatalogue();
    final host = await _pumpEditor(
      tester,
      categories: categories,
      lines: const [
        ProductDraft(
          category: 'retired',
          quantity: '1',
          weight: '1',
          value: '10',
        ),
      ],
    );
    final l = _l(tester);

    final chip = tester.widget<ChoiceChip>(_chip('Retired'));
    expect(chip.selected, isTrue);
    expect(chip.onSelected, isNull);
    expect(find.text(l.parcelChooseCategory), findsOneWidget);
    expect(parsedProducts(host.drafts, categories), isNull);

    await _tap(tester, _chip('Retired'));
    expect(host.emissions, isEmpty);

    // Any active choice still recovers the line.
    await _tap(tester, _chip('Documents'));
    expect(host.last.single.category, 'documents');
    expect(parsedProducts(host.last, categories), isNotNull);
  });

  testWidgets('grouping opens children and keeps line totals and warnings', (
    tester,
  ) async {
    final categories = _fixtureCatalogue();
    final host = await _pumpEditor(tester, categories: categories);
    final l = _l(tester);

    await _tap(tester, _chip('Clothing'));
    expect(host.last.single.category, 'clothing');
    expect(host.last.single.subcategory, isNull);
    expect(find.text(l.parcelChooseSubcategory), findsOneWidget);
    expect(find.text(l.parcelQuantity), findsNothing);
    expect(_chip('Clothes'), findsOneWidget);
    expect(_chip('Shoes'), findsOneWidget);
    expect(_button(l.actionBack), findsOneWidget);
    expect(parsedProducts(host.last, categories), isNull);

    await _tap(tester, _button(l.actionBack));
    expect(_chip('Clothing'), findsOneWidget);
    await _tap(tester, _chip('Clothing'));
    await _tap(tester, _chip('Clothes'));

    expect(host.last.single.category, 'clothing');
    expect(host.last.single.subcategory, 'clothes');
    expect(find.text('Clothes'), findsOneWidget);
    expect(find.text('Clothing'), findsOneWidget);
    expect(find.text(l.parcelProductDescription), findsOneWidget);
    expect(find.text(l.parcelQuantity), findsOneWidget);
    expect(find.text(l.parcelLineWeight), findsOneWidget);
    expect(find.text(l.parcelLineValue), findsOneWidget);
    expect(find.text(l.parcelLineTotalsHelp), findsOneWidget);
    expect(host.last.single.quantity, '1');
    final quantityField = tester.widget<TextField>(_input(l.parcelQuantity));
    expect(quantityField.controller?.text, '1');
    expect(quantityField.enabled, isNot(false));

    await _enter(tester, l.parcelQuantity, '2');
    await _enter(tester, l.parcelLineWeight, '1.50');
    await _enter(tester, l.parcelLineValue, '25.00');
    expect(host.last.single.quantity, '2');
    expect(host.last.single.weight, '1.50');
    expect(host.last.single.value, '25.00');
    final line = parsedProducts(host.last, categories)!.single;
    expect(line.category, 'clothing');
    expect(line.subcategory, 'clothes');
    expect(line.quantity, 2);
    expect(line.totalWeightKg, 1.5);
    expect(line.totalValueEurCents, 2500);
    expect(line.isEnvelope, isFalse);

    await _tap(tester, find.byTooltip(l.parcelChangeProduct));
    await _tap(tester, _chip('Beauty & care'));
    await _tap(tester, _chip('Perfumes'));
    expect(host.last.single.category, 'beauty_care');
    expect(host.last.single.subcategory, 'perfumes');
    expect(find.text(l.parcelPerfumesWarning), findsOneWidget);
    expect(find.text(l.parcelMedicineWarning), findsNothing);

    await _tap(tester, find.byTooltip(l.parcelChangeProduct));
    await _tap(tester, _chip('Medicine'));
    expect(find.text(l.parcelMedicineWarning), findsOneWidget);
    expect(find.text(l.parcelPerfumesWarning), findsNothing);
  });

  testWidgets(
    'counted lines start at one and edit descriptions independently',
    (tester) async {
      final categories = _fixtureCatalogue();
      final host = await _pumpEditor(
        tester,
        categories: categories,
        showErrors: true,
        lines: const [
          ProductDraft(
            category: 'medicine',
            quantity: '1',
            weight: '60',
            value: '600000',
          ),
          ProductDraft(
            category: 'other',
            quantity: '1',
            weight: '50',
            value: '600000',
          ),
        ],
      );
      final l = _l(tester);

      // Every counted line starts at an editable one with a description field.
      expect(host.last[0].quantity, '1');
      expect(host.last[1].quantity, '1');
      final firstQuantity = tester.widget<TextField>(_input(l.parcelQuantity));
      expect(firstQuantity.controller?.text, '1');
      expect(firstQuantity.enabled, isNot(false));
      final secondQuantity = tester.widget<TextField>(
        _input(l.parcelQuantity, first: false),
      );
      expect(secondQuantity.controller?.text, '1');
      expect(secondQuantity.enabled, isNot(false));
      expect(find.text(l.parcelProductDescription), findsNWidgets(2));

      // Totals are over the ceilings; descriptions do not change them.
      expect(find.text(l.parcelTotalWeightExceeded), findsOneWidget);
      expect(find.text(l.parcelTotalValueExceeded), findsOneWidget);
      expect(parsedProducts(host.last, categories), isNull);

      await _enter(tester, l.parcelProductDescription, '  Blue shirt  ');
      await _enter(tester, l.parcelProductDescription, 'Gift', first: false);
      expect(host.last[0].description, '  Blue shirt  ');
      expect(host.last[1].description, 'Gift');
      expect(host.last[0].weight, '60');
      expect(host.last[1].weight, '50');
      expect(find.text(l.parcelTotalWeightExceeded), findsOneWidget);
      expect(find.text(l.parcelTotalValueExceeded), findsOneWidget);
      expect(parsedProducts(host.last, categories), isNull);

      // Fixing the totals accepts both trimmed descriptions.
      await _enter(tester, l.parcelLineWeight, '30');
      await _enter(tester, l.parcelLineValue, '100');
      final declared = parsedProducts(host.last, categories)!;
      expect(
        [for (final line in declared) line.description],
        ['Blue shirt', 'Gift'],
      );
      expect(declared[0].totalWeightKg, 30);
      expect(declared[0].totalValueEurCents, 10000);
      expect(declared[1].totalWeightKg, 50);
      expect(declared[1].totalValueEurCents, 60000000);

      // A blank description is optional and drops out of the payload.
      await _enter(tester, l.parcelProductDescription, '   ', first: false);
      final optional = parsedProducts(host.last, categories)!;
      expect(optional[1].description, isNull);
      expect(optional[1].toJson().containsKey('description'), isFalse);

      // 2000 Unicode code points pass; 2001 fail with the mirrored error.
      await _enter(tester, l.parcelProductDescription, '😀' * 2000);
      expect(find.text(l.validationTooLong(2000)), findsNothing);
      expect(parsedProducts(host.last, categories), isNotNull);
      await _enter(tester, l.parcelProductDescription, '😀' * 2001);
      expect(find.text(l.validationTooLong(2000)), findsOneWidget);
      expect(parsedProducts(host.last, categories), isNull);
    },
  );

  testWidgets('envelope proof is required, uploaded and sent only on create', (
    tester,
  ) async {
    final categories = _proofCatalogue();
    final backend = FakeBackend()
      ..on('POST', '/api/parcels/proofs', FakeResponse(201, {'id': 501}))
      ..on(
        'POST',
        '/api/parcels/pricing-quote',
        const FakeResponse(200, <String, dynamic>{}),
      );
    final host = await _pumpEditor(
      tester,
      categories: categories,
      lines: const [ProductDraft(category: 'documents')],
      showErrors: true,
      backend: backend,
      pickFile: () async => XFile.fromData(
        Uint8List.fromList(_jpeg),
        name: 'proof.jpg',
        mimeType: 'image/jpeg',
      ),
    );
    final l = _l(tester);
    final context = tester.element(find.byType(ProductEditor));
    const prompt = 'Attach the document';

    // The prompt and the required refusal show before any upload.
    expect(find.text(prompt), findsOneWidget);
    expect(find.text(l.parcelProofRequired), findsOneWidget);
    expect(find.text(l.parcelProofReady), findsNothing);
    expect(_button(l.parcelProofChooseFile), findsOneWidget);
    expect(_button(l.parcelProofTakePhoto), findsOneWidget);
    expect(find.text(l.parcelProductDescription), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text(l.parcelEnvelopeWeight(formatWeight(context, 0.5))),
      findsOneWidget,
    );
    expect(parsedProducts(host.last, categories), isNull);
    final quoteWithout = parsedProducts(
      host.last,
      categories,
      requireProof: false,
    )!;
    expect(quoteWithout.single.proofId, isNull);
    expect(quoteWithout.single.toJson(), {
      'category': 'documents',
      'total_value_eur_cents': 0,
    });

    // Pick a file: the real repository uploads it to the fake server and only
    // the returned id reaches the draft.
    final choose = _button(l.parcelProofChooseFile);
    await tester.ensureVisible(choose);
    await tester.pump();
    await tester.tap(choose);
    await _waitFor(tester, find.text(l.parcelProofReady));
    await tester.pumpAndSettle();

    expect(host.last.single.proofId, 501);
    expect(find.text(l.parcelProofRequired), findsNothing);
    expect(find.text(l.parcelProofReady), findsOneWidget);
    expect(_button(l.parcelProofReplace), findsOneWidget);
    final uploads = backend.to('POST', '/api/parcels/proofs');
    expect(uploads, hasLength(1));
    expect(uploads.single.body['file__content_type'], 'image/jpeg');

    // Create keeps the proof id; quote JSON never carries it.
    final created = parsedProducts(host.last, categories)!;
    expect(created.single.proofId, 501);
    expect(created.single.toJson(), {
      'category': 'documents',
      'total_value_eur_cents': 0,
    });
    expect(created.single.toJson(includeProof: true), {
      'category': 'documents',
      'total_value_eur_cents': 0,
      'proof_id': 501,
    });
    final draft = DeliveryRequestDraft(
      pickupPlaceId: 1,
      deliveryPlaceId: 2,
      readyWindowStart: DateTime.utc(2026, 12, 18, 8),
      readyWindowEnd: DateTime.utc(2026, 12, 18, 12),
      deadlineAt: DateTime.utc(2026, 12, 19, 12),
      products: created,
      title: 'Documents',
      acknowledgements: const SafetyAcknowledgements.none(),
      itemPhotoMediaId: 55,
    );
    expect(draft.toJson()['products'], [
      {'category': 'documents', 'total_value_eur_cents': 0, 'proof_id': 501},
    ]);

    final api = apiClientFor(backend);
    addTearDown(() => api.raw.close(force: true));
    await tester.runAsync(
      () => RequestRepository(api).quotePricingDraft(
        pickupPlaceId: 1,
        deliveryPlaceId: 2,
        products: parsedProducts(host.last, categories, requireProof: false)!,
        readyWindowEnd: DateTime.utc(2026, 12, 18, 12),
        deadlineAt: DateTime.utc(2026, 12, 19, 12),
      ),
    );
    final quoted = backend.lastTo('POST', '/api/parcels/pricing-quote')!;
    expect(quoted.body['products'], [
      {'category': 'documents', 'total_value_eur_cents': 0},
    ]);

    // Changing the selection drops the proof; restoring the saved draft keeps
    // it, and the same id replayed onto another selection is refused.
    await _tap(tester, find.byTooltip(l.parcelChangeProduct));
    await _tap(tester, _chip('Other'));
    expect(host.last.single.category, 'other');
    expect(host.last.single.proofId, isNull);
    expect(find.text(l.parcelProofReady), findsNothing);
    expect(find.text(prompt), findsNothing);

    host.setLines(const [ProductDraft(category: 'documents', proofId: 501)]);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(host.drafts.single.proofId, 501);
    expect(find.text(l.parcelProofReady), findsOneWidget);
    final emitted = host.emissions.length;

    host.setLines(const [
      ProductDraft(
        category: 'other',
        quantity: '1',
        weight: '1',
        value: '10',
        proofId: 501,
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(host.emissions, hasLength(emitted + 1));
    expect(host.emissions.last.single.category, 'other');
    expect(host.emissions.last.single.proofId, isNull);
  });

  testWidgets('a saved draft proof answers the prompt at once', (tester) async {
    final categories = _proofCatalogue();
    final host = await _pumpEditor(
      tester,
      categories: categories,
      showErrors: true,
      lines: const [ProductDraft(category: 'documents', proofId: 77)],
    );
    final l = _l(tester);

    expect(find.text('Attach the document'), findsOneWidget);
    expect(find.text(l.parcelProofReady), findsOneWidget);
    expect(_button(l.parcelProofReplace), findsOneWidget);
    expect(find.text(l.parcelProofRequired), findsNothing);
    expect(find.text(l.parcelQuantity), findsNothing);

    final product = parsedProducts(host.last, categories)!.single;
    expect(product.isEnvelope, isTrue);
    expect(product.proofId, 77);
    expect(product.toJson(includeProof: true), {
      'category': 'documents',
      'total_value_eur_cents': 0,
      'proof_id': 77,
    });

    // Moving the saved proof onto a category without a prompt drops it.
    host.setLines(const [
      ProductDraft(
        category: 'other',
        quantity: '1',
        weight: '1',
        value: '10',
        proofId: 77,
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(host.last.single.proofId, isNull);
    expect(find.text(l.parcelProofReady), findsNothing);
  });

  for (final language in _zeroRefusal.keys) {
    testWidgets('a zero value is refused under the value field ($language)', (
      tester,
    ) async {
      final categories = _fixtureCatalogue();
      final host = await _pumpEditor(
        tester,
        categories: categories,
        showErrors: true,
        locale: Locale(language),
        lines: const [
          ProductDraft(category: 'other', quantity: '1', weight: '1'),
        ],
      );
      final l = _l(tester);
      Finder under(String message) => find.descendant(
        of: find.byType(AppAmountField),
        matching: find.text(message),
      );

      for (final zero in _zeroes) {
        await _enter(tester, l.parcelLineValue, zero);
        expect(under(_zeroRefusal[language]!), findsOneWidget, reason: zero);
        expect(parsedProducts(host.last, categories), isNull, reason: zero);
      }
      for (final cent in ['0.01', '0,01']) {
        await _enter(tester, l.parcelLineValue, cent);
        expect(find.text(_zeroRefusal[language]!), findsNothing, reason: cent);
        expect(
          parsedProducts(host.last, categories)!.single.totalValueEurCents,
          1,
          reason: cent,
        );
      }
      await _enter(tester, l.parcelLineValue, '');
      expect(under(l.validationRequired), findsOneWidget);
      await _enter(tester, l.parcelLineValue, '1000001');
      expect(under(l.parcelLineValueRange), findsOneWidget);
      expect(find.text(_zeroRefusal[language]!), findsNothing);
    });

    testWidgets('quantity runs from 1 to 999 ($language)', (tester) async {
      final categories = _fixtureCatalogue();
      final host = await _pumpEditor(
        tester,
        categories: categories,
        showErrors: true,
        locale: Locale(language),
        lines: const [
          ProductDraft(category: 'other', weight: '1', value: '10'),
        ],
      );
      final l = _l(tester);
      Finder under(String message) => find.descendant(
        of: find.widgetWithText(AppTextField, l.parcelQuantity),
        matching: find.text(message),
      );

      for (final quantity in ['1', '999']) {
        await _enter(tester, l.parcelQuantity, quantity);
        expect(find.text(_quantityRefusal[language]!), findsNothing);
        expect(
          parsedProducts(host.last, categories)!.single.quantity,
          int.parse(quantity),
        );
      }
      for (final quantity in ['0', '1000']) {
        await _enter(tester, l.parcelQuantity, quantity);
        expect(
          under(_quantityRefusal[language]!),
          findsOneWidget,
          reason: quantity,
        );
        expect(parsedProducts(host.last, categories), isNull, reason: quantity);
      }
    });
  }

  test('a zero value refuses every counted line outside documents', () {
    final categories = _pickerCatalogue();
    const valid = ProductDraft(
      category: 'other',
      quantity: '1',
      weight: '1',
      value: '10',
    );
    for (final zero in _zeroes) {
      for (final line in [
        ProductDraft(
          category: 'other',
          quantity: '1',
          weight: '1',
          value: zero,
        ),
        ProductDraft(
          category: 'clothing',
          subcategory: 'clothes',
          quantity: '1',
          weight: '1',
          value: zero,
        ),
        // A staged proof, so the value alone is what refuses it.
        ProductDraft(
          category: 'medicine',
          quantity: '1',
          weight: '1',
          value: zero,
          proofId: 5,
        ),
      ]) {
        for (final requireProof in [true, false]) {
          expect(
            parsedProducts([line], categories, requireProof: requireProof),
            isNull,
            reason: '${line.category} $zero $requireProof',
          );
          expect(
            parsedProducts(
              [valid, line],
              categories,
              requireProof: requireProof,
            ),
            isNull,
            reason: 'mixed ${line.category} $zero $requireProof',
          );
        }
      }
      for (final child in [null, 'books']) {
        final documents = parsedProducts([
          ProductDraft(
            category: 'documents',
            subcategory: child,
            quantity: '1',
            weight: '1',
            value: zero,
          ),
        ], categories);
        expect(documents!.single.isEnvelope, isFalse);
        expect(documents.single.totalValueEurCents, 0, reason: zero);
      }
    }

    final envelope = parsedProducts(const [
      ProductDraft(category: 'documents'),
    ], _fixtureCatalogue());
    expect(envelope!.single.isEnvelope, isTrue);
    expect(envelope.single.totalValueEurCents, 0);
  });

  testWidgets('a zero value under documents shows no refusal', (tester) async {
    await _pumpEditor(
      tester,
      categories: _pickerCatalogue(),
      showErrors: true,
      lines: const [
        ProductDraft(
          category: 'documents',
          quantity: '1',
          weight: '1',
          value: '0',
        ),
      ],
    );

    expect(find.text(_l(tester).validationMustBePositive), findsNothing);
  });

  testWidgets('Arabic RTL at 360 px lays out without exceptions', (
    tester,
  ) async {
    await _pumpEditor(
      tester,
      categories: _pickerCatalogue(),
      lines: _stressLines,
      showErrors: true,
      locale: const Locale('ar'),
      device: _phone360,
    );
    expect(
      Directionality.of(tester.element(find.byType(ProductEditor))),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text at 360 px lays out without exceptions', (
    tester,
  ) async {
    await _pumpEditor(
      tester,
      categories: _pickerCatalogue(),
      lines: _stressLines,
      showErrors: true,
      device: _largeText360,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('envelope weight counts toward the 100 kg ceiling once', (
    tester,
  ) async {
    final categories = _fixtureCatalogue(); // documents envelope is 0.50 kg.
    final host = await _pumpEditor(
      tester,
      categories: categories,
      showErrors: true,
      lines: const [
        ProductDraft(category: 'documents'),
        ProductDraft(
          category: 'clothing',
          subcategory: 'clothes',
          quantity: '1',
          weight: '99.50',
          value: '10',
        ),
      ],
    );
    final l = _l(tester);

    expect(find.text(l.parcelTotalWeightExceeded), findsNothing);
    expect(parsedProducts(host.last, categories), isNotNull);

    await _enter(tester, l.parcelLineWeight, '99.51');
    expect(find.text(l.parcelTotalWeightExceeded), findsOneWidget);
    expect(parsedProducts(host.last, categories), isNull);

    // Two envelopes still show both rules without double-counting weight.
    host.setLines(const [
      ProductDraft(category: 'documents'),
      ProductDraft(category: 'documents'),
      ProductDraft(
        category: 'clothing',
        subcategory: 'clothes',
        quantity: '1',
        weight: '99.50',
        value: '10',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text(l.parcelEnvelopeOnce), findsOneWidget);
    expect(find.text(l.parcelTotalWeightExceeded), findsNothing);
  });

  testWidgets('server proof refusal codes map to specific messages', (
    tester,
  ) async {
    final categories = _proofCatalogue();
    final cases = <(int, String, String Function(L), bool)>[
      (400, 'proof_invalid', (l) => l.parcelProofTypeNotAllowed, false),
      (
        400,
        'proof_type_unsupported',
        (l) => l.parcelProofTypeNotAllowed,
        false,
      ),
      (400, 'proof_file_too_large', (l) => l.parcelProofTooLarge, false),
      (400, 'proof_multiple_files', (l) => l.parcelProofOneFile, false),
      (400, 'proof_file_missing', (l) => l.parcelProofRequired, false),
      (
        503,
        'proof_storage_unavailable',
        (l) => l.proofErrorStorageUnavailable,
        true,
      ),
      (
        400,
        'proof_media_type_unsupported',
        (l) => l.parcelProofUploadFailed,
        false,
      ),
    ];

    for (final (status, code, expected, retryable) in cases) {
      final backend = FakeBackend()
        ..on(
          'POST',
          '/api/parcels/proofs',
          FakeResponse(status, {'code': code, 'detail': 'server detail'}),
        );
      await _pumpEditor(
        tester,
        categories: categories,
        showErrors: true,
        lines: const [ProductDraft(category: 'documents')],
        backend: backend,
        pickFile: () async => XFile.fromData(
          Uint8List.fromList(_jpeg),
          name: 'proof.jpg',
          mimeType: 'image/jpeg',
        ),
      );
      final l = _l(tester);
      await _tap(tester, _button(l.parcelProofChooseFile));
      await _waitFor(tester, find.text(expected(l)));
      expect(
        find.text(l.actionRetry),
        retryable ? findsOneWidget : findsNothing,
      );
      if (code != 'proof_file_missing') {
        expect(find.text(l.parcelProofRequired), findsNothing);
      }
      expect(find.text('server detail'), findsNothing);
    }
  });

  testWidgets(
    'unconfirmed email on proof upload opens verify-email and retries',
    (tester) async {
      var attempts = 0;
      final backend = FakeBackend()
        ..handle('POST', '/api/parcels/proofs', (_) {
          attempts++;
          return attempts == 1
              ? const FakeResponse(403, {
                  'code': 'email_verification_required',
                  'detail': 'confirm email',
                })
              : const FakeResponse(201, {'id': 91});
        });
      final host = await _pumpEditor(
        tester,
        categories: _proofCatalogue(),
        lines: const [ProductDraft(category: 'documents')],
        backend: backend,
        routed: true,
        extraRoutes: [
          GoRoute(
            path: '/verify-email',
            name: Routes.verifyEmail,
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('confirm email'),
              ),
            ),
          ),
        ],
        pickFile: () async => XFile.fromData(
          Uint8List.fromList(_jpeg),
          name: 'proof.jpg',
          mimeType: 'image/jpeg',
        ),
      );
      final l = _l(tester);
      await _tap(tester, _button(l.parcelProofChooseFile));
      await _waitFor(tester, find.text('confirm email'));
      expect(find.text(l.parcelProofUploadFailed), findsNothing);

      await tester.tap(find.text('confirm email'));
      await _waitFor(tester, find.text(l.parcelProofReady));
      expect(attempts, 2);
      expect(host.last.single.proofId, 91);
    },
  );

  testWidgets(
    'replacing a proof clears the old id until the new upload lands',
    (tester) async {
      final second = Completer<FakeResponse>();
      final backend = FakeBackend()
        ..handle('POST', '/api/parcels/proofs', (_) => second.future);
      final host = await _pumpEditor(
        tester,
        categories: _proofCatalogue(),
        showErrors: true,
        lines: const [ProductDraft(category: 'documents', proofId: 5)],
        backend: backend,
        pickFile: () async => XFile.fromData(
          Uint8List.fromList(_jpeg),
          name: 'new.jpg',
          mimeType: 'image/jpeg',
        ),
      );
      final l = _l(tester);
      final replace = _button(l.parcelProofReplace);
      await tester.ensureVisible(replace);
      await tester.pump();
      await tester.tap(replace);
      await _waitFor(tester, find.text(l.parcelProofUploading));
      expect(host.last.single.proofId, isNull);
      expect(parsedProducts(host.last, _proofCatalogue()), isNull);
      expect(find.text(l.parcelProofRequired), findsNothing);

      second.complete(const FakeResponse(201, {'id': 6}));
      await _waitFor(tester, find.text(l.parcelProofReady));
      expect(host.last.single.proofId, 6);
      expect(parsedProducts(host.last, _proofCatalogue())!.single.proofId, 6);
    },
  );

  testWidgets('proof replacement failure leaves no proof attached', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on(
        'POST',
        '/api/parcels/proofs',
        const FakeResponse(400, {'code': 'proof_invalid', 'detail': 'bad'}),
      );
    final host = await _pumpEditor(
      tester,
      categories: _proofCatalogue(),
      showErrors: true,
      lines: const [ProductDraft(category: 'documents', proofId: 5)],
      backend: backend,
      pickFile: () async => XFile.fromData(
        Uint8List.fromList(_jpeg),
        name: 'bad.jpg',
        mimeType: 'image/jpeg',
      ),
    );
    final l = _l(tester);
    await _tap(tester, _button(l.parcelProofReplace));
    await _waitFor(tester, find.text(l.parcelProofTypeNotAllowed));
    expect(host.last.single.proofId, isNull);
    expect(parsedProducts(host.last, _proofCatalogue()), isNull);
    expect(find.text(l.parcelProofRequired), findsNothing);
  });

  testWidgets('proof camera uses item photo limits and awaits onBeforePick', (
    tester,
  ) async {
    var beforeCalls = 0;
    final picker = FakeImagePicker(onPick: (_) async => null);
    await _pumpEditor(
      tester,
      categories: _proofCatalogue(),
      lines: const [ProductDraft(category: 'documents')],
      imagePicker: picker,
      onBeforePick: () async {
        beforeCalls++;
        return false;
      },
    );
    final l = _l(tester);
    await _tap(tester, _button(l.parcelProofTakePhoto));
    expect(beforeCalls, 1);
    expect(picker.picks, isEmpty);

    await _pumpEditor(
      tester,
      categories: _proofCatalogue(),
      lines: const [ProductDraft(category: 'documents')],
      imagePicker: picker,
      onBeforePick: () async {
        beforeCalls++;
        return true;
      },
    );
    await _tap(tester, _button(l.parcelProofTakePhoto));
    expect(beforeCalls, 2);
    expect(picker.imageBounds, [(itemPhotoMaxEdge, itemPhotoMaxEdge)]);
    expect(picker.imageQualities, [itemPhotoQuality]);
  });

  testWidgets(
    'with a head and two lines, deleting the first keeps the second intact',
    (tester) async {
      final categories = _pickerCatalogue();
      final key = GlobalKey<_EditorHostState>();
      final fake = FakeBackend();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(coreFor(fake, signedIn: false)),
          fakeApiClient(fake),
          pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
        ],
      );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _EditorHost(
              key: key,
              categories: categories,
              initialShowErrors: false,
              head: (context, edit) => [
                Row(
                  children: [
                    const Expanded(child: Text('Title head')),
                    if (edit != null)
                      AppIconButton(
                        icon: Icons.edit_outlined,
                        label: L.of(context).requestEditItem,
                        onPressed: edit,
                      ),
                  ],
                ),
              ],
              initialLines: const [
                ProductDraft(
                  category: 'clothing',
                  subcategory: 'shoes',
                  description: 'First item',
                  quantity: '1',
                  weight: '1',
                  value: '10',
                ),
                ProductDraft(
                  category: 'medicine',
                  description: 'Second item',
                  quantity: '2',
                  weight: '0.5',
                  value: '25',
                  proofId: 77,
                ),
              ],
            ),
          ),
        ),
        container: container,
        device: _phone360,
      );
      await tester.pumpAndSettle();
      final host = key.currentState!;
      final l = _l(tester);

      expect(find.byTooltip(l.parcelRemoveProduct), findsNWidgets(2));
      await _tap(tester, find.byTooltip(l.parcelRemoveProduct).first);

      expect(host.last, hasLength(1));
      expect(host.last.single.category, 'medicine');
      expect(host.last.single.description, 'Second item');
      expect(host.last.single.quantity, '2');
      expect(host.last.single.proofId, 77);
      // The surviving line stays closed (it was complete); reopening it shows
      // its own controller text.
      await _tap(tester, find.byTooltip(l.requestEditItem));
      expect(
        tester
            .widget<TextField>(_input(l.parcelProductDescription))
            .controller
            ?.text,
        'Second item',
      );
      expect(find.byTooltip(l.parcelRemoveProduct), findsNothing);
    },
  );
}
