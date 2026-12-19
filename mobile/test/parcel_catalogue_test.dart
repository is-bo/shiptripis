/// Parcel catalogue, product declarations and the offer product projection.
///
/// Contract tests over the real models, the `parsedProducts` boundary and the
/// public `GET /api/parcels/categories` wire shape. No proof file is uploaded:
/// proof staging is exercised through the staged id alone.
library;

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/offer.dart';
import 'package:shiptrip/domain/parcel_catalogue.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/request_labels.dart';

import 'support/discovery_harness.dart' show discoveryContainer;
import 'support/fake_api.dart';

Map<String, dynamic> _category(
  String key, {
  String? en,
  String? fr,
  String? ar,
  int sortOrder = 0,
  String? icon,
  String? warningCode,
  bool? requiresApproval,
  bool? selectable,
  String? weightMode,
  Object? defaultWeightKg,
  Map<String, dynamic>? proofPrompt,
  List<Map<String, dynamic>> children = const [],
}) => {
  'key': key,
  'labels': {'en': ?en, 'fr': ?fr, 'ar': ?ar},
  'icon': ?icon,
  'sort_order': sortOrder,
  'warning_code': warningCode,
  'requires_approval': ?requiresApproval,
  'selectable': ?selectable,
  'weight_mode': ?weightMode,
  'default_weight_kg': ?defaultWeightKg,
  'proof_prompt': ?proofPrompt,
  'children': children,
};

ParcelCategory _node(
  String key, {
  String? en,
  String? fr,
  String? ar,
  String? warningCode,
  bool? requiresApproval,
  bool? selectable,
  String? weightMode,
  Object? defaultWeightKg,
  Map<String, dynamic>? proofPrompt,
  List<Map<String, dynamic>> children = const [],
}) => ParcelCategory.fromJson(
  _category(
    key,
    en: en ?? key,
    fr: fr,
    ar: ar,
    warningCode: warningCode,
    requiresApproval: requiresApproval,
    selectable: selectable,
    weightMode: weightMode,
    defaultWeightKg: defaultWeightKg,
    proofPrompt: proofPrompt,
    children: children,
  ),
);

List<ParcelCategory> _catalogue() => [
  _node('documents', en: 'Documents', fr: 'Documents', ar: 'مستندات'),
  _node(
    'clothing',
    en: 'Clothing',
    fr: 'Habillement',
    ar: 'الملابس',
    children: [
      _category('clothes', en: 'Clothes', fr: 'Vêtements', ar: 'ملابس'),
      _category('shoes', en: 'Shoes', fr: 'Chaussures', ar: 'أحذية'),
    ],
  ),
  _node(
    'envelope_docs',
    en: 'Envelope',
    fr: 'Enveloppe',
    ar: 'مظروف',
    weightMode: 'envelope',
    defaultWeightKg: '0.50',
    proofPrompt: {
      'en': 'Attach the document',
      'fr': 'Joignez le document',
      'ar': 'أرفق المستند',
    },
  ),
  _node(
    'envelope_root',
    en: 'Outer envelope',
    weightMode: 'envelope',
    defaultWeightKg: 1.25,
    children: [_category('normal_child', en: 'Normal child')],
  ),
  _node('medicine', en: 'Medicine', warningCode: 'medicine'),
  _node('restricted', en: 'Restricted', requiresApproval: true),
];

void main() {
  group('catalogue labels', () {
    test('stored labels parse and pick the requested language', () {
      final labels = LocalizedLabels.fromJson({
        'en': 'Documents',
        'fr': 'Documents',
        'ar': 'مستندات',
      });
      expect(labels.en, 'Documents');
      expect(labels.fr, 'Documents');
      expect(labels.ar, 'مستندات');
      expect(labels.localizedLabel(const Locale('en')), 'Documents');
      expect(labels.localizedLabel(const Locale('fr')), 'Documents');
      expect(labels.localizedLabel(const Locale('ar')), 'مستندات');
      expect(labels.localizedLabel(const Locale('es')), 'Documents');
      expect(labels.isEmpty, isFalse);
    });

    test('a missing language borrows any stored label before giving up', () {
      expect(
        const LocalizedLabels(
          fr: 'Habillement',
        ).localizedLabel(const Locale('ar')),
        'Habillement',
      );
      expect(
        const LocalizedLabels(ar: 'الملابس').localizedLabel(const Locale('en')),
        'الملابس',
      );
      expect(
        const LocalizedLabels(
          en: 'Clothing',
        ).localizedLabel(const Locale('fr')),
        'Clothing',
      );
      expect(const LocalizedLabels().localizedLabel(const Locale('en')), '');
      expect(const LocalizedLabels().isEmpty, isTrue);
    });

    test('a category with no stored label falls back to its key', () {
      final node = ParcelCategory.fromJson({'key': 'custom_row'});
      expect(node.localizedLabel(const Locale('en')), 'custom_row');
      expect(node.labels.isEmpty, isTrue);
    });
  });

  group('catalogue nodes', () {
    test('warnings, icons, order and approval flags come from the row', () {
      final medicine = ParcelCategory.fromJson(
        _category(
          'medicine',
          en: 'Medicine',
          warningCode: 'medicine',
          icon: 'medication',
        ),
      );
      expect(medicine.warningCode, 'medicine');
      expect(medicine.icon, 'medication');
      expect(medicine.requiresApproval, isFalse);

      final perfumes = _node('perfumes', warningCode: 'perfumes');
      expect(perfumes.warningCode, 'perfumes');

      final plain = _node('documents');
      expect(plain.warningCode, isNull);
      expect(plain.icon, isNull);

      final restricted = _node('restricted', requiresApproval: true);
      expect(restricted.requiresApproval, isTrue);

      final sorted = ParcelCategory.fromJson(
        _category('sorted', sortOrder: 7, en: 'Sorted'),
      );
      expect(sorted.sortOrder, 7);
    });

    test('selectable is the explicit flag when sent, else leaf-only', () {
      final leaf = _node('documents');
      expect(leaf.selectable, isTrue);

      final parent = _node(
        'clothing',
        children: [_category('clothes', en: 'Clothes')],
      );
      expect(parent.selectable, isFalse);

      final explicitParent = _node(
        'mixed',
        selectable: true,
        children: [_category('child', en: 'Child')],
      );
      expect(explicitParent.selectable, isTrue);

      final explicitLeafOff = _node('retired', selectable: false);
      expect(explicitLeafOff.selectable, isFalse);
    });

    test('weight_mode envelope, default weight and proof prompt parse', () {
      final envelope = _node(
        'envelope_docs',
        weightMode: 'envelope',
        defaultWeightKg: '0.50',
        proofPrompt: {
          'en': 'Attach the document',
          'fr': 'Joignez le document',
          'ar': 'أرفق المستند',
        },
      );
      expect(envelope.isEnvelope, isTrue);
      expect(envelope.defaultWeightKg, 0.5);
      expect(envelope.proofPrompt, isNotNull);
      expect(
        envelope.proofPrompt!.localizedLabel(const Locale('ar')),
        'أرفق المستند',
      );

      final weighted = _node('clothing', weightMode: 'weight');
      expect(weighted.isEnvelope, isFalse);
      expect(weighted.defaultWeightKg, isNull);
      expect(weighted.proofPrompt, isNull);

      final emptyPrompt = _node(
        'documents',
        proofPrompt: {'en': '', 'fr': '', 'ar': ''},
      );
      expect(emptyPrompt.proofPrompt, isNull);
    });

    test('children keep their own flags and never inherit the parent\'s', () {
      final root = ParcelCategory.fromJson(
        _category(
          'clothing',
          en: 'Clothing',
          requiresApproval: true,
          weightMode: 'envelope',
          defaultWeightKg: '2.00',
          proofPrompt: {'en': 'Attach'},
          children: [
            _category('clothes', en: 'Clothes', requiresApproval: false),
          ],
        ),
      );
      expect(root.requiresApproval, isTrue);
      expect(root.isEnvelope, isTrue);
      expect(root.children.single.requiresApproval, isFalse);
      expect(root.children.single.isEnvelope, isFalse);
      expect(root.children.single.defaultWeightKg, isNull);
      expect(root.children.single.proofPrompt, isNull);
      expect(root.children.single.selectable, isTrue);
    });
  });

  group('product line labels on an offer', () {
    test('a known category and subcategory use the catalogue labels', () {
      final product = MatchParcelProduct(
        category: 'clothing',
        subcategory: 'clothes',
        quantity: 2,
        totalWeightKg: 1.5,
      );
      final roots = _catalogue();
      expect(
        matchProductLineLabel(const Locale('en'), product, roots),
        'Clothing · Clothes',
      );
      expect(
        matchProductLineLabel(const Locale('fr'), product, roots),
        'Habillement · Vêtements',
      );
      expect(
        matchProductLineLabel(const Locale('ar'), product, roots),
        'الملابس · ملابس',
      );
    });

    test('an unknown custom key renders as sent, and the root still '
        'resolves the known parent', () {
      const custom = MatchParcelProduct(
        category: 'custom_medicine',
        quantity: 1,
      );
      final roots = _catalogue();
      expect(
        matchProductLineLabel(const Locale('en'), custom, roots),
        'custom_medicine',
      );

      const partial = MatchParcelProduct(
        category: 'clothing',
        subcategory: 'unknown_child',
        quantity: 1,
      );
      expect(
        matchProductLineLabel(const Locale('fr'), partial, roots),
        'Habillement · unknown_child',
      );
    });

    test('without a catalogue the keys are shown, never hidden', () {
      const product = MatchParcelProduct(category: 'documents', quantity: 1);
      expect(
        matchProductLineLabel(const Locale('en'), product, null),
        'documents',
      );
      const paired = MatchParcelProduct(
        category: 'clothing',
        subcategory: 'clothes',
        quantity: 1,
      );
      expect(
        matchProductLineLabel(const Locale('ar'), paired, const []),
        'clothing · clothes',
      );
      expect(
        matchProductLineLabel(
          const Locale('en'),
          const MatchParcelProduct(category: '', quantity: 0),
          const [],
        ),
        '',
      );
    });
  });

  group('product declarations (parsedProducts)', () {
    test('a line resolves to its declared product', () {
      final roots = _catalogue();
      final products = parsedProducts(const [
        ProductDraft(
          category: 'clothing',
          subcategory: 'clothes',
          description: '  Blue shirt  ',
          quantity: '2',
          weight: '1.50',
          value: '25.00',
        ),
      ], roots);
      expect(products, isNotNull);
      final line = products!.single;
      expect(line.category, 'clothing');
      expect(line.subcategory, 'clothes');
      expect(line.description, 'Blue shirt');
      expect(line.quantity, 2);
      expect(line.totalWeightKg, 1.5);
      expect(line.totalValueEurCents, 2500);
      expect(line.isEnvelope, isFalse);
    });

    test('description is optional, trimmed and capped at 2000 code points', () {
      final roots = _catalogue();
      final blank = parsedProducts(const [
        ProductDraft(
          category: 'documents',
          description: '   ',
          quantity: '1',
          weight: '1',
          value: '1',
        ),
      ], roots)!.single;
      expect(blank.description, isNull);
      expect(blank.toJson().containsKey('description'), isFalse);

      final trimmed = parsedProducts(const [
        ProductDraft(
          category: 'documents',
          description: '  Blue shirt  ',
          quantity: '1',
          weight: '1',
          value: '1',
        ),
      ], roots)!.single;
      expect(trimmed.description, 'Blue shirt');
      expect(trimmed.toJson()['description'], 'Blue shirt');

      // Emoji are one code point each but two UTF-16 units: the limit counts
      // Unicode code points after trimming.
      final atLimit = parsedProducts([
        ProductDraft(
          category: 'documents',
          description: '  ${'😀' * 2000}  ',
          quantity: '1',
          weight: '1',
          value: '1',
        ),
      ], roots)!.single;
      expect(atLimit.description!.runes.length, 2000);
      expect(atLimit.toJson()['description'], '😀' * 2000);
      expect(
        parsedProducts([
          ProductDraft(
            category: 'documents',
            description: '😀' * 2001,
            quantity: '1',
            weight: '1',
            value: '1',
          ),
        ], roots),
        isNull,
      );
    });

    test('catalogueNodeFor refuses unknown, grouping and non-selectable '
        'choices', () {
      final roots = _catalogue();
      switch (catalogueNodeFor(
        const ProductDraft(category: 'clothing'),
        roots,
      )) {
        case null:
          break;
        default:
          fail('a grouping root must not be selectable directly');
      }
      expect(
        catalogueNodeFor(
          const ProductDraft(category: 'clothing', subcategory: 'clothes'),
          roots,
        )?.key,
        'clothes',
      );
      expect(
        catalogueNodeFor(const ProductDraft(category: 'documents'), roots)?.key,
        'documents',
      );
      switch (catalogueNodeFor(
        const ProductDraft(category: 'unknown'),
        roots,
      )) {
        case null:
          break;
        default:
          fail('an unknown root must not resolve');
      }
    });

    test('a child keeps its own flags rather than its parent\'s', () {
      final roots = _catalogue();
      final child = catalogueNodeFor(
        const ProductDraft(category: 'clothing', subcategory: 'clothes'),
        roots,
      );
      expect(child?.key, 'clothes');
      expect(child?.requiresApproval, isFalse);
    });

    test('refuses missing or ineligible lines and out-of-bounds facts', () {
      final roots = _catalogue();
      expect(parsedProducts(const [], roots), isNull);
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'clothing',
            quantity: '1',
            weight: '1',
            value: '1',
          ),
        ], roots),
        isNull,
      );
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'unknown',
            quantity: '1',
            weight: '1',
            value: '1',
          ),
        ], roots),
        isNull,
      );
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'clothing',
            subcategory: 'unknown',
            quantity: '1',
            weight: '1',
            value: '1',
          ),
        ], roots),
        isNull,
      );
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'documents',
            quantity: '0',
            weight: '1',
            value: '1',
          ),
        ], roots),
        isNull,
      );
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'documents',
            quantity: '1',
            weight: '100.01',
            value: '1',
          ),
        ], roots),
        isNull,
      );
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'documents',
            quantity: '1',
            weight: '1.00',
            value: '1.00',
            proofId: null,
          ),
        ], roots),
        isNotNull,
      );
      // Total line weight above 100 kg is refused.
      expect(
        parsedProducts(const [
          ProductDraft(
            category: 'documents',
            quantity: '1',
            weight: '80',
            value: '1',
          ),
          ProductDraft(
            category: 'documents',
            quantity: '1',
            weight: '20.01',
            value: '1',
          ),
        ], roots),
        isNull,
      );
    });

    test('an envelope line omits quantity and weight and is unique', () {
      final roots = _catalogue();
      final products = parsedProducts(const [
        ProductDraft(
          category: 'envelope_docs',
          description: 'Must not leak',
          quantity: '9',
          weight: '9',
          value: '9',
          proofId: 77,
        ),
      ], roots);
      expect(products, isNotNull);
      final line = products!.single;
      expect(line.isEnvelope, isTrue);
      expect(line.description, isNull);
      expect(line.quantity, 1);
      expect(line.totalWeightKg, 0.5);
      expect(line.totalValueEurCents, 0);
      expect(line.proofId, 77);
      expect(line.toJson(), {
        'category': 'envelope_docs',
        'total_value_eur_cents': 0,
      });

      // Two envelope lines on one parcel are refused.
      expect(
        parsedProducts(const [
          ProductDraft(category: 'envelope_docs', proofId: 1),
          ProductDraft(category: 'envelope_docs', proofId: 2),
        ], roots),
        isNull,
      );
    });

    test('a non-envelope child of an envelope root keeps typed values', () {
      final roots = _catalogue();
      final products = parsedProducts(const [
        ProductDraft(
          category: 'envelope_root',
          subcategory: 'normal_child',
          description: '  Toy  ',
          quantity: '3',
          weight: '2.00',
          value: '10.00',
        ),
      ], roots);
      expect(products, isNotNull);
      final line = products!.single;
      expect(line.isEnvelope, isFalse);
      expect(line.description, 'Toy');
      expect(line.quantity, 3);
      expect(line.totalWeightKg, 2.0);
      expect(line.totalValueEurCents, 1000);
    });

    test('a product draft round-trips its description through JSON', () {
      const draft = ProductDraft(
        category: 'clothing',
        subcategory: 'clothes',
        description: '  Blue shirt  ',
        quantity: '2',
        weight: '1.50',
        value: '25.00',
        proofId: 9,
      );
      expect(ProductDraft.fromJson(draft.toJson()), draft);
      expect(draft.toJson()['description'], '  Blue shirt  ');
      expect(
        ProductDraft.fromJson(const {'category': 'documents'}).description,
        '',
      );
    });

    test('a proof prompt requires a staged proof at create, not at quote', () {
      final roots = _catalogue();
      const noProof = ProductDraft(category: 'envelope_docs');
      expect(parsedProducts(const [noProof], roots), isNull);

      final quote = parsedProducts(const [noProof], roots, requireProof: false);
      expect(quote, isNotNull);
      final quoteLine = quote!.single;
      expect(quoteLine.proofId, isNull);
      expect(quoteLine.toJson(includeProof: true), {
        'category': 'envelope_docs',
        'total_value_eur_cents': 0,
      });

      const withProof = ProductDraft(category: 'envelope_docs', proofId: 12);
      final created = parsedProducts(const [withProof], roots);
      expect(created, isNotNull);
      final createdLine = created!.single;
      expect(createdLine.proofId, 12);
      expect(createdLine.toJson(includeProof: true), {
        'category': 'envelope_docs',
        'total_value_eur_cents': 0,
        'proof_id': 12,
      });

      // A node without a prompt never carries a stale proof id.
      final plain = parsedProducts(const [
        ProductDraft(
          category: 'documents',
          quantity: '1',
          weight: '1',
          value: '1',
          proofId: 12,
        ),
      ], roots);
      expect(plain!.single.proofId, isNull);
    });
  });

  group('product JSON', () {
    test('input sends only declared fields, never stored labels', () {
      const product = ParcelProduct(
        category: 'clothing',
        subcategory: 'clothes',
        description: '  Blue shirt  ',
        quantity: 2,
        totalWeightKg: 1.5,
        totalValueEurCents: 2500,
        proofId: 9,
      );
      expect(product.toJson(), {
        'category': 'clothing',
        'subcategory': 'clothes',
        'description': 'Blue shirt',
        'quantity': 2,
        'total_weight_kg': '1.50',
        'total_value_eur_cents': 2500,
      });
      expect(product.toJson(includeProof: true), {
        'category': 'clothing',
        'subcategory': 'clothes',
        'description': 'Blue shirt',
        'quantity': 2,
        'total_weight_kg': '1.50',
        'total_value_eur_cents': 2500,
        'proof_id': 9,
      });
    });

    test('a blank description is omitted from the payload', () {
      const product = ParcelProduct(
        category: 'documents',
        description: '   ',
        quantity: 1,
        totalWeightKg: 1.0,
        totalValueEurCents: 100,
      );
      expect(product.toJson(), {
        'category': 'documents',
        'quantity': 1,
        'total_weight_kg': '1.00',
        'total_value_eur_cents': 100,
      });
    });

    test('an envelope omits quantity and weight whatever was typed', () {
      const product = ParcelProduct(
        category: 'documents',
        description: 'Must not leak',
        quantity: 4,
        totalWeightKg: 3.0,
        totalValueEurCents: 9999,
        isEnvelope: true,
        proofId: 12,
      );
      expect(product.toJson(), {
        'category': 'documents',
        'total_value_eur_cents': 0,
      });
      expect(product.toJson(includeProof: true), {
        'category': 'documents',
        'total_value_eur_cents': 0,
        'proof_id': 12,
      });
    });

    test('a stored envelope is the line with a null weight, an actual line '
        'has one', () {
      final envelope = ParcelProduct.fromJson({
        'category': 'envelope_docs',
        'quantity': 1,
        'total_weight_kg': null,
        'total_value_eur_cents': 0,
      });
      expect(envelope.isEnvelope, isTrue);
      expect(envelope.totalWeightKg, isNull);
      expect(envelope.quantity, 1);
      expect(envelope.description, isNull);

      final actual = ParcelProduct.fromJson({
        'category': 'documents',
        'description': '  Blue shirt  ',
        'quantity': 2,
        'total_weight_kg': '1.50',
        'total_value_eur_cents': 500,
      });
      expect(actual.isEnvelope, isFalse);
      expect(actual.totalWeightKg, 1.5);
      expect(actual.quantity, 2);
      expect(actual.description, 'Blue shirt');
    });

    test(
      'a snapshot keeps its labels, and equals the line it was posted as',
      () {
        final snapshot = ParcelProduct.fromJson({
          'category': 'clothing',
          'subcategory': 'clothes',
          'category_labels': {
            'en': 'Clothing',
            'fr': 'Habillement',
            'ar': 'الملابس',
          },
          'subcategory_labels': {
            'en': 'Clothes',
            'fr': 'Vêtements',
            'ar': 'ملابس',
          },
          'description': '  Blue shirt  ',
          'quantity': 2,
          'total_weight_kg': '1.50',
          'total_value_eur_cents': 12345,
          'proof_id': 4,
        });
        expect(snapshot.category, 'clothing');
        expect(snapshot.subcategory, 'clothes');
        expect(snapshot.quantity, 2);
        expect(snapshot.totalWeightKg, 1.5);
        expect(snapshot.totalValueEurCents, 12345);
        expect(snapshot.proofId, 4);
        expect(snapshot.description, 'Blue shirt');
        expect(
          snapshot.localizedCategoryLabel(const Locale('fr')),
          'Habillement',
        );
        expect(snapshot.localizedSubcategoryLabel(const Locale('ar')), 'ملابس');
        expect(
          snapshot.localizedSubcategoryLabel(const Locale('en')),
          'Clothes',
        );
        expect(snapshot.toJson(), {
          'category': 'clothing',
          'subcategory': 'clothes',
          'description': 'Blue shirt',
          'quantity': 2,
          'total_weight_kg': '1.50',
          'total_value_eur_cents': 12345,
        });

        const posted = ParcelProduct(
          category: 'clothing',
          subcategory: 'clothes',
          description: 'Blue shirt',
          quantity: 2,
          totalWeightKg: 1.5,
          totalValueEurCents: 12345,
          proofId: 4,
        );
        expect(snapshot, posted);
        expect(snapshot.hashCode, posted.hashCode);
        expect(
          snapshot ==
              const ParcelProduct(
                category: 'clothing',
                subcategory: 'clothes',
                quantity: 2,
                totalWeightKg: 1.5,
                totalValueEurCents: 12345,
                proofId: 4,
              ),
          isFalse,
        );

        final noLabels = ParcelProduct.fromJson({
          'category': 'custom_key',
          'quantity': 1,
          'total_value_eur_cents': 0,
        });
        expect(
          noLabels.localizedCategoryLabel(const Locale('en')),
          'custom_key',
        );
        expect(noLabels.localizedSubcategoryLabel(const Locale('en')), isNull);
        expect(noLabels.description, isNull);
      },
    );
  });

  group('catalogue wire contract', () {
    FakeBackend backendWith(FakeResponse response) {
      final backend = FakeBackend();
      backend.on('GET', '/api/parcels/categories', response);
      return backend;
    }

    test(
      'the provider reads the public unfiltered catalogue with no bearer',
      () async {
        final backend = backendWith(
          FakeResponse(200, {
            'categories': [
              _category(
                'documents',
                en: 'Documents',
                fr: 'Documents',
                ar: 'مستندات',
              ),
              _category(
                'clothing',
                en: 'Clothing',
                children: [
                  _category(
                    'clothes',
                    en: 'Clothes',
                    fr: 'Vêtements',
                    ar: 'ملابس',
                  ),
                ],
              ),
            ],
          }),
        );
        final container = discoveryContainer(backend);
        addTearDown(container.dispose);
        final subscription = container.listen(
          parcelCategoriesProvider(null),
          (_, _) {},
        );
        addTearDown(subscription.close);

        final roots = await container.read(
          parcelCategoriesProvider(null).future,
        );

        expect(roots.map((root) => root.key), ['documents', 'clothing']);
        expect(roots[1].children.single.key, 'clothes');
        expect(
          roots[1].children.single.localizedLabel(const Locale('ar')),
          'ملابس',
        );
        final sent = backend.lastTo('GET', '/api/parcels/categories')!;
        expect(sent.query, isEmpty);
        expect(sent.headers['Authorization'], isNull);
      },
    );

    test('a delivery place is sent as delivery_place_id', () async {
      final backend = backendWith(
        FakeResponse(200, {
          'categories': [_category('documents', en: 'Documents')],
        }),
      );
      final container = discoveryContainer(backend);
      addTearDown(container.dispose);
      final subscription = container.listen(
        parcelCategoriesProvider(17),
        (_, _) {},
      );
      addTearDown(subscription.close);

      final roots = await container.read(parcelCategoriesProvider(17).future);

      expect(roots.single.key, 'documents');
      final sent = backend.lastTo('GET', '/api/parcels/categories')!;
      expect(sent.query, {'delivery_place_id': 17});
    });

    test('an invalid delivery place surfaces the server refusal', () async {
      final backend = backendWith(
        const FakeResponse(400, {
          'code': 'invalid_delivery_place',
          'detail': 'Invalid delivery place.',
        }),
      );
      final container = discoveryContainer(backend);
      addTearDown(container.dispose);
      final subscription = container.listen(
        parcelCategoriesProvider(999),
        (_, _) {},
      );
      addTearDown(subscription.close);

      await expectLater(
        container.read(parcelCategoriesProvider(999).future),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 400)
              .having((error) => error.kind, 'kind', ApiFailureKind.validation)
              .having(
                (error) => error.code.raw,
                'code',
                'invalid_delivery_place',
              ),
        ),
      );
    });
  });

  group('match parcel projection', () {
    test('offer product lines carry four allowlisted fields and no value', () {
      final match = Match.fromJson({
        'id': 77,
        'parcel_id': 12,
        'sender_id': 42,
        'traveler_id': 99,
        'sender_name': 'Amina',
        'traveler_name': 'Karim',
        'status': 'pending',
        'parcel': {
          'id': 12,
          'kind': 'delivery',
          'products': [
            {'category': 'documents', 'quantity': 1, 'total_weight_kg': null},
            {
              'category': 'clothing',
              'subcategory': 'clothes',
              'quantity': 2,
              'total_weight_kg': '1.50',
              // Not part of the projection; never exposed even if sent.
              'total_value_eur_cents': 12345,
              'category_labels': {'en': 'Clothing'},
            },
          ],
        },
      });

      final products = match.parcel!.products;
      expect(products, hasLength(2));
      expect(products[0].category, 'documents');
      expect(products[0].subcategory, isNull);
      expect(products[0].quantity, 1);
      expect(products[0].totalWeightKg, isNull);
      expect(products[1].category, 'clothing');
      expect(products[1].subcategory, 'clothes');
      expect(products[1].quantity, 2);
      expect(products[1].totalWeightKg, 1.5);
    });

    test('a missing or malformed products list never crashes the match', () {
      final withoutProducts = Match.fromJson({
        'id': 77,
        'parcel_id': 12,
        'sender_id': 42,
        'traveler_id': 99,
        'sender_name': 'Amina',
        'traveler_name': 'Karim',
        'status': 'pending',
        'parcel': {'id': 12, 'kind': 'delivery'},
      });
      expect(withoutProducts.parcel!.products, isEmpty);

      final mixed = Match.fromJson({
        'id': 77,
        'parcel_id': 12,
        'sender_id': 42,
        'traveler_id': 99,
        'sender_name': 'Amina',
        'traveler_name': 'Karim',
        'status': 'pending',
        'parcel': {
          'id': 12,
          'kind': 'delivery',
          'products': [
            'not a line',
            {'category': 'documents', 'quantity': '3', 'subcategory': '  '},
          ],
        },
      });
      expect(mixed.parcel!.products, hasLength(1));
      expect(mixed.parcel!.products.single.category, 'documents');
      expect(mixed.parcel!.products.single.quantity, 3);
      expect(mixed.parcel!.products.single.subcategory, isNull);
    });
  });

  group('owner-only request snapshots', () {
    test('the owner payload carries products, labels and declared value', () {
      final owner = DeliveryRequest.fromJson({
        'id': 10,
        'sender_id': 42,
        'status': 'open',
        'schema_version': 3,
        'category': 'clothing',
        'products': [
          {
            'category': 'clothing',
            'subcategory': 'clothes',
            'category_labels': {
              'en': 'Clothing',
              'fr': 'Habillement',
              'ar': 'الملابس',
            },
            'subcategory_labels': {
              'en': 'Clothes',
              'fr': 'Vêtements',
              'ar': 'ملابس',
            },
            'quantity': 2,
            'total_weight_kg': '1.50',
            'total_value_eur_cents': 12345,
            'description': '  Blue shirt  ',
          },
        ],
        'declared_value_eur_cents': 12345,
        'tracking_number': 'WSL-7K3M9QXD',
      });

      expect(owner.status, RequestStatus.open);
      expect(owner.products.single.category, 'clothing');
      expect(owner.products.single.subcategory, 'clothes');
      expect(owner.products.single.description, 'Blue shirt');
      expect(owner.products.single.quantity, 2);
      expect(owner.products.single.totalWeightKg, 1.5);
      expect(owner.products.single.totalValueEurCents, 12345);
      expect(
        owner.products.single.categoryLabels.localizedLabel(const Locale('en')),
        'Clothing',
      );
      expect(owner.declaredValue?.minorUnits, 12345);
      expect(owner.trackingNumber, 'WSL-7K3M9QXD');
    });

    test('a non-owner payload omits products, value and tracking number', () {
      final other = DeliveryRequest.fromJson({
        'id': 10,
        'sender_id': 42,
        'status': 'open',
        'schema_version': 3,
        'category': 'clothing',
      });

      expect(other.products, isEmpty);
      expect(other.declaredValue, isNull);
      expect(other.trackingNumber, isNull);
    });

    test('request status and approval flag parse from the payload', () {
      final pending = DeliveryRequest.fromJson({
        'id': 10,
        'sender_id': 42,
        'status': 'pending_approval',
        'requires_approval': true,
        'schema_version': 3,
      });

      expect(pending.status, RequestStatus.pendingApproval);
      expect(pending.requiresApproval, isTrue);
      expect(
        DeliveryRequest.fromJson({
          'id': 10,
          'status': 'open',
          'schema_version': 3,
        }).requiresApproval,
        isFalse,
      );
    });
  });

  group('quote vs create product bodies', () {
    test(
      'proof_id is only in the create input, never the draft quote',
      () async {
        final backend = FakeBackend()
          ..on(
            'POST',
            '/api/parcels/pricing-quote',
            const FakeResponse(200, <String, dynamic>{}),
          );
        final api = apiClientFor(backend);
        addTearDown(() => api.raw.close(force: true));
        final repository = RequestRepository(api);

        const products = [
          ParcelProduct(
            category: 'documents',
            quantity: 5,
            totalWeightKg: 4.0,
            totalValueEurCents: 5000,
            isEnvelope: true,
            proofId: 77,
          ),
        ];

        await repository.quotePricingDraft(
          pickupPlaceId: 1,
          deliveryPlaceId: 2,
          products: products,
          readyWindowEnd: DateTime.utc(2026, 12, 18, 12),
          deadlineAt: DateTime.utc(2026, 12, 19, 12),
        );

        final quote = backend.lastTo('POST', '/api/parcels/pricing-quote')!;
        final quoteProducts = quote.body['products'] as List;
        expect(quoteProducts.single, {
          'category': 'documents',
          'total_value_eur_cents': 0,
        });

        final draft = DeliveryRequestDraft(
          pickupPlaceId: 1,
          deliveryPlaceId: 2,
          readyWindowStart: DateTime.utc(2026, 12, 18, 8),
          readyWindowEnd: DateTime.utc(2026, 12, 18, 12),
          deadlineAt: DateTime.utc(2026, 12, 19, 12),
          products: products,
          title: 'Passport',
          acknowledgements: const SafetyAcknowledgements.none(),
          itemPhotoMediaId: 55,
        );

        expect(draft.toJson()['products'], [
          {'category': 'documents', 'total_value_eur_cents': 0, 'proof_id': 77},
        ]);
      },
    );
  });
}
