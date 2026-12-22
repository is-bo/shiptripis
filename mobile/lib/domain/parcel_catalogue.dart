/// The server-managed parcel catalogue and product declarations.
///
/// Categories are data, not an enum: staff can add, relabel or retire a row
/// without a new build, so the app reads the tree from
/// `GET /api/parcels/categories` and renders the keys it is given. The legacy
/// [ItemCategory] enum stays only as the summary-card vocabulary.
///
/// A [ParcelProduct] is both the declaration the sender sends (quote and
/// posting) and the snapshot the server stores back onto the request. The
/// snapshot adds stored labels; [toJson] deliberately sends only the input
/// keys, never the frozen labels.
library;

import 'dart:ui' show Locale;

import 'json.dart';

/// Stored labels of one catalogue row, keyed by language.
class LocalizedLabels {
  const LocalizedLabels({this.en = '', this.fr = '', this.ar = ''});

  factory LocalizedLabels.fromJson(Object? raw) {
    final json = readObject(raw) ?? const <String, dynamic>{};
    return LocalizedLabels(
      en: readText(json['en']),
      fr: readText(json['fr']),
      ar: readText(json['ar']),
    );
  }

  final String en;
  final String fr;
  final String ar;

  bool get isEmpty => en.isEmpty && fr.isEmpty && ar.isEmpty;

  /// The label in [locale]'s language, falling back to whichever of the three
  /// is present rather than returning an empty string.
  String localizedLabel(Locale locale) {
    final preferred = switch (locale.languageCode.toLowerCase()) {
      'fr' => fr,
      'ar' => ar,
      _ => en,
    };
    if (preferred.isNotEmpty) return preferred;
    for (final label in [en, fr, ar]) {
      if (label.isNotEmpty) return label;
    }
    return '';
  }
}

/// One node of the public category tree. Roots carry [children] when they are
/// grouping-only; a node is selectable itself unless the server says otherwise
/// (a leaf with no explicit flag is selectable, a parent is not).
class ParcelCategory {
  const ParcelCategory({
    required this.key,
    required this.labels,
    this.icon,
    this.sortOrder = 0,
    this.warningCode,
    this.requiresApproval = false,
    bool? selectable,
    this.isEnvelope = false,
    this.defaultWeightKg,
    this.proofPrompt,
    this.children = const [],
  }) : _selectable = selectable;

  factory ParcelCategory.fromJson(Map<String, dynamic> json) {
    final rawSelectable = json['selectable'];
    return ParcelCategory(
      key: readText(json['key']),
      labels: LocalizedLabels.fromJson(json['labels']),
      icon: _textOrNull(json['icon']),
      sortOrder: readInt(json['sort_order']) ?? 0,
      warningCode: _textOrNull(json['warning_code']),
      requiresApproval: readBool(json['requires_approval']),
      selectable: rawSelectable == null ? null : readBool(rawSelectable),
      isEnvelope: readText(json['weight_mode']) == 'envelope',
      defaultWeightKg: readDouble(json['default_weight_kg']),
      proofPrompt: _labelsOrNull(json['proof_prompt']),
      children: readObjectList(
        json['children'],
      ).map(ParcelCategory.fromJson).toList(growable: false),
    );
  }

  /// Stable identifier carried by requests and product lines.
  final String key;

  final LocalizedLabels labels;
  final String? icon;
  final int sortOrder;

  /// `medicine`, `perfumes`, or null when the category carries no warning.
  final String? warningCode;

  final bool requiresApproval;

  /// The server's explicit flag; null when omitted.
  final bool? _selectable;

  /// Whether this node may be chosen as a product category. Effective value:
  /// the explicit flag when the server sends one, otherwise true for a leaf
  /// and false for a grouping parent.
  bool get selectable => _selectable ?? children.isEmpty;

  /// `weight_mode == 'envelope'`: a document envelope line carries no
  /// quantity or weight, is priced at [defaultWeightKg], and needs a proof.
  final bool isEnvelope;

  /// The weight the server prices each envelope at; null when not given.
  final double? defaultWeightKg;

  /// Localized prompt asking the sender for the proof file, or null when the
  /// node needs no proof (or the server sent an empty prompt).
  final LocalizedLabels? proofPrompt;

  final List<ParcelCategory> children;

  /// The label in [locale], falling back to the raw [key] when none is stored.
  String localizedLabel(Locale locale) {
    final label = labels.localizedLabel(locale);
    return label.isEmpty ? key : label;
  }

  bool get hasChildren => children.isNotEmpty;
}

/// One declared product line: the sender's input, or the server's snapshot
/// with its stored labels.
///
/// Equality covers the input fields only — the labels are a rendering fact
/// frozen by the server, so a locally built line equals the snapshot it was
/// posted as.
class ParcelProduct {
  const ParcelProduct({
    required this.category,
    this.subcategory,
    this.description,
    required this.quantity,
    this.totalWeightKg,
    required this.totalValueEurCents,
    this.isEnvelope = false,
    this.proofId,
    this.categoryLabels = const LocalizedLabels(),
    this.subcategoryLabels,
  });

  factory ParcelProduct.fromJson(Map<String, dynamic> json) {
    final subcategory = _textOrNull(json['subcategory']);
    final subcategoryLabels = readObject(json['subcategory_labels']);
    final totalWeightKg = readDouble(json['total_weight_kg']);
    return ParcelProduct(
      category: readText(json['category']),
      subcategory: subcategory,
      description: _textOrNull(json['description']),
      quantity: readInt(json['quantity']) ?? 0,
      totalWeightKg: totalWeightKg,
      totalValueEurCents: readInt(json['total_value_eur_cents']) ?? 0,
      isEnvelope: totalWeightKg == null,
      proofId: readInt(json['proof_id']),
      categoryLabels: LocalizedLabels.fromJson(json['category_labels']),
      subcategoryLabels: subcategoryLabels == null
          ? null
          : LocalizedLabels.fromJson(subcategoryLabels),
    );
  }

  /// Root category key.
  final String category;

  /// Child key, required when [category] has children; null otherwise.
  final String? subcategory;

  /// Optional plain-text description of a counted line, trimmed; null when
  /// empty or on an envelope line.
  final String? description;

  final int quantity;

  /// Combined weight of every unit in the line, not the parcel's total.
  /// Absent for any stored envelope line.
  final double? totalWeightKg;

  /// Combined declared value of every unit in the line, in EUR cents.
  final int totalValueEurCents;

  /// An envelope line: quantity and weight are omitted from the wire and the
  /// declared value is always zero. At most one line per parcel. On a stored
  /// snapshot it is read from a null [totalWeightKg], since actual lines
  /// always carry a weight.
  final bool isEnvelope;

  /// The staged proof from `RequestRepository.stageProductProof`. Required at
  /// create on any line whose category has a proof prompt, envelope or actual,
  /// and never sent on the quote.
  final int? proofId;

  /// Frozen by the server on the stored snapshot; empty on sender input.
  final LocalizedLabels categoryLabels;
  final LocalizedLabels? subcategoryLabels;

  /// The input shape only: stored labels are server facts, never sent back.
  ///
  /// [includeProof] is true only for the create body: the quote leaves the
  /// proof out because it has not been asked for yet.
  Map<String, dynamic> toJson({bool includeProof = false}) {
    final description = this.description?.trim();
    return {
      'category': category,
      if (subcategory != null) 'subcategory': subcategory,
      if (!isEnvelope) ...{
        if (description != null && description.isNotEmpty)
          'description': description,
        'quantity': quantity,
        if (totalWeightKg != null)
          'total_weight_kg': totalWeightKg!.toStringAsFixed(2),
        'total_value_eur_cents': totalValueEurCents,
      } else
        'total_value_eur_cents': 0,
      if (includeProof && proofId != null) 'proof_id': proofId,
    };
  }

  /// The stored category label in [locale], falling back to the raw key.
  String localizedCategoryLabel(Locale locale) {
    final label = categoryLabels.localizedLabel(locale);
    return label.isEmpty ? category : label;
  }

  /// The stored subcategory label in [locale], falling back to the raw key;
  /// null when the line has no subcategory.
  String? localizedSubcategoryLabel(Locale locale) {
    final key = subcategory;
    if (key == null) return null;
    final label = subcategoryLabels?.localizedLabel(locale) ?? '';
    return label.isEmpty ? key : label;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParcelProduct &&
          other.category == category &&
          other.subcategory == subcategory &&
          other.description == description &&
          other.quantity == quantity &&
          other.totalWeightKg == totalWeightKg &&
          other.totalValueEurCents == totalValueEurCents &&
          other.isEnvelope == isEnvelope &&
          other.proofId == proofId;

  @override
  int get hashCode => Object.hash(
    category,
    subcategory,
    description,
    quantity,
    totalWeightKg,
    totalValueEurCents,
    isEnvelope,
    proofId,
  );
}

LocalizedLabels? _labelsOrNull(Object? raw) {
  final json = readObject(raw);
  if (json == null) return null;
  final labels = LocalizedLabels.fromJson(json);
  return labels.isEmpty ? null : labels;
}

String? _textOrNull(Object? raw) {
  final text = readString(raw)?.trim();
  return text == null || text.isEmpty ? null : text;
}
