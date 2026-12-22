/// Product-line declaration editor and its pure validation.
///
/// A parcel declares 1 to 20 product lines picked from the server's category
/// tree. Each line is governed by the node the sender selected — its child
/// when a subcategory is chosen, otherwise its root. A child's
/// `requiresApproval`, `proofPrompt`, `isEnvelope` and `defaultWeightKg` never
/// OR with its parent's.
///
/// * [ProductDraft] is the immutable form state of one line; its raw text
///   fields and `proofId` round-trip through [ProductDraft.toJson] unchanged.
/// * [catalogueNodeFor] resolves the node governing a line.
/// * [parsedProducts] is the single pure conversion from drafts to
///   [ParcelProduct]s. It returns null when a line is incomplete, stale, out
///   of range, over a ceiling, duplicated as an envelope, or missing a
///   required proof while `requireProof` is true (the default; the quote
///   passes false).
/// * [ProductEditor] renders and edits the list and reports every change
///   through [onChanged].
///
/// Bounds mirrored from the server: quantity 1 to 999, weight 0.01 to 100 kg
/// per line, value up to EUR 1,000,000 and above zero on every counted line
/// outside `documents`, description up to 2,000 Unicode code points after
/// trim, summed weight at most 100 kg and summed value at most EUR 1,000,000.
library;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money/money.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/json.dart';
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import 'product_proof.dart';

const int _minLines = 1;
const int _maxLines = 20;
const int _minQuantity = 1;
const int _maxQuantity = 999;
const double _minWeightKg = 0.01;
const double _maxWeightKg = 100.0;
const int _maxWeightHundredths = 10000;
const int _maxValueCents = 100000000;
const int _maxValueEuros = _maxValueCents ~/ 100;
const int _maxDescriptionCodePoints = 2000;

final RegExp _digitsPattern = RegExp(r'^\d+$');
final RegExp _centsPattern = RegExp(r'^(\d+)(?:[.,](\d{1,2}))?$');
final RegExp _excessPrecision = RegExp(r'^\d+[.,]\d{3,}$');
final RegExp _weightChars = RegExp(r'[0-9.,]');

/// One declared product line as the sender is still editing it.
///
/// Immutable. Text fields keep the raw strings so an unfinished entry such as
/// `1,` or an empty value survives a draft save untouched; [proofId] is the
/// server id of the staged proof for the line's selected node. No file path
/// or name is ever stored.
@immutable
class ProductDraft {
  const ProductDraft({
    this.category,
    this.subcategory,
    this.description = '',
    this.quantity = '1',
    this.weight = '',
    this.value = '',
    this.proofId,
  });

  factory ProductDraft.fromJson(Map<String, dynamic> json) => ProductDraft(
    category: _keyOrNull(json['category']),
    subcategory: _keyOrNull(json['subcategory']),
    description: readString(json['description']) ?? '',
    quantity: readString(json['quantity']) ?? '1',
    weight: readString(json['weight']) ?? '',
    value: readString(json['value']) ?? '',
    proofId: _proofIdOrNull(json['proofId']),
  );

  /// Root category key, or null while the sender has not chosen one.
  final String? category;

  /// Child key of [category], or null for the root itself.
  final String? subcategory;

  /// Optional plain-text product description, kept as typed.
  final String description;

  /// Whole number of units, kept as typed (ignored for an envelope line).
  final String quantity;

  /// Combined weight of every unit, in kilograms, kept as typed.
  final String weight;

  /// Combined declared value, in euros, kept as typed.
  final String value;

  /// Staged proof id for the selected node, or null when none is staged.
  final int? proofId;

  Map<String, dynamic> toJson() => {
    'category': category,
    'subcategory': subcategory,
    'description': description,
    'quantity': quantity,
    'weight': weight,
    'value': value,
    'proofId': proofId,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductDraft &&
          other.category == category &&
          other.subcategory == subcategory &&
          other.description == description &&
          other.quantity == quantity &&
          other.weight == weight &&
          other.value == value &&
          other.proofId == proofId;

  @override
  int get hashCode => Object.hash(
    category,
    subcategory,
    description,
    quantity,
    weight,
    value,
    proofId,
  );
}

String? _keyOrNull(Object? raw) {
  final text = readString(raw)?.trim();
  return text == null || text.isEmpty ? null : text;
}

int? _proofIdOrNull(Object? raw) {
  final id = readInt(raw);
  return id != null && id > 0 ? id : null;
}

/// The Material icon for a catalogue icon token.
///
/// Unknown or missing tokens (categories staff added later) fall back to a
/// generic parcel glyph rather than failing.
IconData parcelCategoryIcon(String? token) => switch (token) {
  'description' => Icons.description_rounded,
  'checkroom' => Icons.checkroom_rounded,
  'apparel' => Icons.dry_cleaning_rounded,
  'hiking' => Icons.hiking_rounded,
  'watch' => Icons.watch_rounded,
  'devices' => Icons.devices_rounded,
  'smartphone' => Icons.smartphone_rounded,
  'laptop' => Icons.laptop_rounded,
  'headphones' => Icons.headphones_rounded,
  'spa' => Icons.spa_rounded,
  'local_florist' => Icons.local_florist_rounded,
  'brush' => Icons.brush_rounded,
  'soap' => Icons.soap_rounded,
  'restaurant' => Icons.restaurant_rounded,
  'cake' => Icons.cake_rounded,
  'rice_bowl' => Icons.rice_bowl_rounded,
  'local_mall' => Icons.local_mall_rounded,
  'medication' => Icons.medication_rounded,
  'category' => Icons.category_rounded,
  _ => Icons.inventory_2_rounded,
};

/// The node that governs [line]: its child when a subcategory is chosen,
/// otherwise its root (when the root is selectable itself). Null when the
/// line is incomplete or not offered by [categories]. A child carries its own
/// flags and never ORs with its parent's.
ParcelCategory? catalogueNodeFor(
  ProductDraft line,
  List<ParcelCategory> categories,
) {
  for (final root in categories) {
    if (root.key == line.category) return _nodeFor(root, line.subcategory);
  }
  return null;
}

ParcelCategory? _nodeFor(ParcelCategory root, String? subcategory) =>
    subcategory == null
    ? (root.selectable ? root : null)
    : _selectableChild(root, subcategory);

ParcelCategory? _selectableChild(ParcelCategory root, String? key) {
  if (key == null) return null;
  for (final child in root.children) {
    if (child.key == key && child.selectable) return child;
  }
  return null;
}

/// Converts [lines] into the declarations the server accepts, or null when
/// any line is incomplete, unavailable, out of range or over a ceiling, when
/// more than one line is an envelope, or — with [requireProof], the default —
/// when a line whose node has a `proofPrompt` carries no staged proof. The
/// quote passes `requireProof: false`; create and its validation keep it true.
///
/// An envelope line emits `isEnvelope`, quantity 1, the node's configured
/// `defaultWeightKg` and value 0; [ParcelProduct.toJson] omits quantity and
/// weight on the wire and sends value 0. Other lines keep their typed
/// quantity, weight and value, including a non-envelope child of an envelope
/// root; their description is trimmed and carried only when non-empty, at most
/// 2,000 Unicode code points. A category awaiting staff approval is still a
/// valid declaration.
List<ParcelProduct>? parsedProducts(
  List<ProductDraft> lines,
  List<ParcelCategory> categories, {
  bool requireProof = true,
}) {
  if (lines.length < _minLines || lines.length > _maxLines) return null;

  final roots = <String, ParcelCategory>{
    for (final category in categories) category.key: category,
  };
  final products = <ParcelProduct>[];
  var envelopeCount = 0;
  var totalWeightHundredths = 0;
  var totalValueCents = 0;

  for (final line in lines) {
    final root = roots[line.category];
    if (root == null) return null;

    final child = line.subcategory == null
        ? null
        : _selectableChild(root, line.subcategory);
    if (line.subcategory == null ? !root.selectable : child == null) {
      return null;
    }
    final node = child ?? root;
    final proofPrompt = node.proofPrompt;
    final proofId = proofPrompt == null ? null : _proofIdOrNull(line.proofId);
    if (requireProof && proofPrompt != null && proofId == null) return null;

    if (node.isEnvelope) {
      if (++envelopeCount > 1) return null;
      totalWeightHundredths += _envelopeWeightHundredths(node);
      products.add(
        ParcelProduct(
          category: root.key,
          subcategory: child?.key,
          quantity: 1,
          totalWeightKg: node.defaultWeightKg,
          totalValueEurCents: 0,
          isEnvelope: true,
          proofId: proofId,
        ),
      );
      continue;
    }

    final quantity = _quantityValue(line.quantity);
    if (quantity == null) return null;
    final weight = _weightHundredths(line.weight);
    if (weight == null) return null;
    final value = _valueCents(line.value);
    if (value == null || _zeroRefused(value, root.key)) return null;
    final description = line.description.trim();
    if (description.runes.length > _maxDescriptionCodePoints) return null;
    totalWeightHundredths += weight;
    totalValueCents += value;

    products.add(
      ParcelProduct(
        category: root.key,
        subcategory: child?.key,
        description: description.isEmpty ? null : description,
        quantity: quantity,
        totalWeightKg: weight / 100,
        totalValueEurCents: value,
        proofId: proofId,
      ),
    );
  }

  if (totalWeightHundredths > _maxWeightHundredths) return null;
  if (totalValueCents > _maxValueCents) return null;
  return products;
}

int? _quantityValue(String raw) {
  final text = raw.trim();
  if (!_digitsPattern.hasMatch(text)) return null;
  final value = int.tryParse(text);
  if (value == null || value < _minQuantity || value > _maxQuantity) {
    return null;
  }
  return value;
}

int _envelopeWeightHundredths(ParcelCategory node) {
  final kg = node.defaultWeightKg;
  return kg == null ? 0 : (kg * 100).round();
}

int? _weightHundredths(String raw) {
  final kg = parseDecimalInput(raw);
  if (kg == null || !kg.isFinite) return null;
  if (kg < _minWeightKg || kg > _maxWeightKg) return null;
  return (kg * 100).round();
}

int? _valueCents(String raw) {
  final match = _centsPattern.firstMatch(raw.trim());
  if (match == null) return null;
  final euros = int.tryParse(match.group(1)!);
  final cents = int.tryParse((match.group(2) ?? '').padRight(2, '0'));
  if (euros == null || cents == null || euros > _maxValueEuros) return null;
  final total = euros * 100 + cents;
  if (total < 0 || total > _maxValueCents) return null;
  return total;
}

/// The server refuses a declared value of zero on every counted line outside
/// the `documents` root.
bool _zeroRefused(int cents, String? root) => cents == 0 && root != 'documents';

String? _quantityProblem(L l, String raw) {
  final text = raw.trim();
  if (text.isEmpty) return l.validationRequired;
  if (!_digitsPattern.hasMatch(text)) return l.validationNumberInvalid;
  return _quantityValue(text) == null ? l.parcelQuantityRange : null;
}

String? _weightProblem(L l, String raw) {
  final text = raw.trim();
  if (text.isEmpty) return l.validationRequired;
  final kg = parseDecimalInput(text);
  if (kg == null || !kg.isFinite) return l.validationNumberInvalid;
  if (kg <= 0) return l.validationMustBePositive;
  if (kg < _minWeightKg || kg > _maxWeightKg) {
    return l.validationWeightRange(
      _minWeightKg.toStringAsFixed(2),
      _maxWeightKg.toStringAsFixed(0),
    );
  }
  return null;
}

String? _valueProblem(L l, String raw, String? root) {
  final text = raw.trim();
  if (text.isEmpty) return l.validationRequired;
  if (_excessPrecision.hasMatch(text)) return l.validationMoneyPrecision;
  if (!_centsPattern.hasMatch(text)) return l.validationNumberInvalid;
  final cents = _valueCents(text);
  if (cents == null) return l.parcelLineValueRange;
  return _zeroRefused(cents, root) ? l.validationMustBePositive : null;
}

String? _descriptionProblem(L l, String raw) =>
    raw.trim().runes.length > _maxDescriptionCodePoints
    ? l.validationTooLong(_maxDescriptionCodePoints)
    : null;

typedef _Selection = ({
  ParcelCategory root,
  ParcelCategory? child,
  ParcelCategory node,
});

enum _Picker { closed, roots, children }

/// Edits a parcel's product lines against the server's category tree.
///
/// A selectable root is selected in one tap even when it groups children; its
/// selectable children then show as optional chips below the selection. A
/// root that is not selectable opens its children instead. An envelope line
/// hides quantity, weight and value, shows its configured weight when one is
/// set, and shows the proof prompt and widget when its node carries one.
/// Medicine and perfume warnings are listed once each; approval is the
/// selected node's own flag.
///
/// Text controllers persist across parent rebuilds and are only rewritten
/// when the incoming text differs, so typing never loses the cursor. The
/// widget is read-only when [enabled] is false.
class ProductEditor extends StatefulWidget {
  const ProductEditor({
    required this.lines,
    required this.categories,
    required this.onChanged,
    this.showErrors = false,
    this.enabled = true,
    this.onBeforePick,
    this.head,
    this.startOpen = false,
    super.key,
  });

  /// The declared lines, 1 to 20. An empty list is treated as one blank line.
  final List<ProductDraft> lines;

  /// The selectable category tree, already filtered for the destination.
  final List<ParcelCategory> categories;

  /// Called with the full list of drafts after every change.
  final ValueChanged<List<ProductDraft>> onChanged;

  /// Shows field and aggregate validation errors when true.
  final bool showErrors;

  /// When false, categories, fields and add/remove controls are read-only.
  final bool enabled;

  /// Forwarded to [ProductProof.onBeforePick] to checkpoint before picking.
  final Future<bool> Function()? onBeforePick;

  /// Opens the first line's card in place of its category row: the posting
  /// form puts the photo and the name there, the kind being chosen on the page
  /// before. A line that is complete when the editor opens then shows as its
  /// figures, and `edit` brings its fields back; `edit` is null while they
  /// are on screen.
  final List<Widget> Function(BuildContext context, VoidCallback? edit)? head;

  /// Opens the first line with its fields even if they are complete, because
  /// something in [head] is not.
  final bool startOpen;

  @override
  State<ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<ProductEditor> {
  final List<_ProductLine> _lines = [];
  int _nextId = 0;
  bool _synced = false;

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
    if (widget.head == null) return;
    for (final (i, line) in _lines.indexed) {
      line.closed =
          !(i == 0 && widget.startOpen) &&
          _lineNode(line)?.isEnvelope == false &&
          parsedProducts([line.draft], widget.categories) != null;
    }
  }

  @override
  void didUpdateWidget(ProductEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final linesChanged = !listEquals(oldWidget.lines, widget.lines);
    final categoriesChanged = !listEquals(
      oldWidget.categories,
      widget.categories,
    );
    if (!linesChanged && !categoriesChanged) return;
    // An echo of our own onChanged carries the drafts we already show; only an
    // outside change (restored draft, reset, refreshed catalogue) is applied,
    // and it closes any picker left open on the old state.
    if (categoriesChanged || !listEquals(widget.lines, _currentDrafts())) {
      _syncFromWidget();
    }
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  List<ProductDraft> _currentDrafts() => [
    for (final line in _lines) line.draft,
  ];

  void _syncFromWidget() {
    final normalized = _normalized(widget.lines);
    final updating = _synced;
    _synced = true;
    while (_lines.length > normalized.length) {
      final removed = _lines.removeLast();
      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
    }
    while (_lines.length < normalized.length) {
      _lines.add(_ProductLine(_nextId++, const ProductDraft()));
    }
    var invalidated = false;
    for (var i = 0; i < normalized.length; i++) {
      final line = _lines[i];
      final draft = normalized[i];
      final sameSelection =
          line.category == draft.category &&
          line.subcategory == draft.subcategory;
      final sameProof =
          sameSelection &&
          line.proofId == draft.proofId &&
          line.proofId != null;
      final oldPrompt = line.proofPrompt;
      final oldProofId = line.proofId;
      line.category = draft.category;
      line.subcategory = draft.subcategory;
      line.proofId = draft.proofId;
      line.picker = _Picker.closed;
      if (line.draft != draft) line.closed = false;
      _setText(line.quantity, draft.quantity);
      _setText(line.weight, draft.weight);
      _setText(line.value, draft.value);
      _setText(line.description, draft.description);
      if (line.proofId == null) {
        line.proofPrompt = null;
        continue;
      }
      if (updating &&
          !sameSelection &&
          oldProofId != null &&
          oldProofId == draft.proofId) {
        // A proof replayed onto another selection is never trusted.
        line.proofId = null;
        line.proofPrompt = null;
        invalidated = true;
        continue;
      }
      final node = _nodeForDraft(draft);
      final newPrompt = _promptKey(node);
      if (node == null) {
        // A stale choice keeps its proof and prompt until the sender reselects;
        // it cannot pass validation while the node is unavailable.
        line.proofPrompt = sameSelection ? oldPrompt : null;
      } else if (newPrompt == null ||
          (sameProof && oldPrompt != null && oldPrompt != newPrompt)) {
        // The prompt changed or disappeared: the old proof no longer answers it.
        line.proofId = null;
        line.proofPrompt = null;
        invalidated = true;
      } else {
        line.proofPrompt = newPrompt;
      }
    }
    if (invalidated) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _emit();
      });
    }
  }

  List<ProductDraft> _normalized(List<ProductDraft> incoming) {
    final capped = incoming.length > _maxLines
        ? incoming.sublist(0, _maxLines)
        : incoming;
    return capped.isEmpty ? const [ProductDraft()] : capped;
  }

  String? _promptKey(ParcelCategory? node) {
    final prompt = node?.proofPrompt;
    return prompt == null ? null : '${prompt.en}|${prompt.fr}|${prompt.ar}';
  }

  ParcelCategory? _nodeForDraft(ProductDraft draft) {
    final root = _rootOf(draft.category);
    return root == null ? null : _nodeFor(root, draft.subcategory);
  }

  void _setText(TextEditingController controller, String text) {
    if (controller.text == text) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _emit() => widget.onChanged(_currentDrafts());

  ParcelCategory? _rootOf(String? key) {
    if (key == null) return null;
    for (final category in widget.categories) {
      if (category.key == key) return category;
    }
    return null;
  }

  ParcelCategory? _lineNode(_ProductLine line) {
    final root = _rootOf(line.category);
    return root == null ? null : _nodeFor(root, line.subcategory);
  }

  void _addLine() {
    if (!widget.enabled || _lines.length >= _maxLines) return;
    setState(() => _lines.add(_ProductLine(_nextId++, const ProductDraft())));
    _emit();
  }

  void _removeLine(int index) {
    if (!widget.enabled || _lines.length <= _minLines) return;
    if (index < 0 || index >= _lines.length) return;
    final removed = _lines[index];
    setState(() => _lines.removeAt(index));
    // The row's TextFields and proof widget unmount next frame; dispose after.
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
    _emit();
  }

  void _chooseRoot(_ProductLine line, ParcelCategory root) {
    if (!widget.enabled) return;
    final changed =
        line.category != root.key ||
        (root.selectable && line.subcategory != null);
    setState(() {
      line.category = root.key;
      if (root.selectable || changed) line.subcategory = null;
      if (changed) {
        line.proofId = null;
        line.proofPrompt = null;
      }
      line.picker = !root.selectable && root.hasChildren
          ? _Picker.children
          : _Picker.closed;
    });
    if (changed) _emit();
  }

  void _chooseChild(_ProductLine line, String? childKey) {
    if (!widget.enabled) return;
    final changed = line.subcategory != childKey;
    if (!changed && line.picker == _Picker.closed) return;
    setState(() {
      line.subcategory = childKey;
      if (changed) {
        line.proofId = null;
        line.proofPrompt = null;
      }
      line.picker = _Picker.closed;
    });
    if (changed) _emit();
  }

  void _openPicker(_ProductLine line) {
    if (!widget.enabled) return;
    setState(() => line.picker = _Picker.roots);
  }

  void _backToRoots(_ProductLine line) {
    if (!widget.enabled) return;
    setState(() => line.picker = _Picker.roots);
  }

  void _onProofChanged(
    _ProductLine line,
    String category,
    String? subcategory,
    int? proofId,
  ) {
    if (!mounted || !widget.enabled) return;
    // A callback from a widget whose line or selection was replaced is stale.
    if (!_lines.contains(line) ||
        line.category != category ||
        line.subcategory != subcategory) {
      return;
    }
    final node = _lineNode(line);
    final promptKey = _promptKey(node);
    final value = _proofIdOrNull(proofId);
    if (value != null && promptKey == null) return;
    if (line.proofId == value) return;
    setState(() {
      line.proofId = value;
      line.proofPrompt = value == null ? null : promptKey;
    });
    _emit();
  }

  void _onTextChanged(String _) {
    _emit();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    var envelopeCount = 0;
    var totalWeightHundredths = 0;
    var totalValueCents = 0;
    var allUsable = true;
    for (final line in _lines) {
      final node = _lineNode(line);
      if (node == null) {
        allUsable = false;
        continue;
      }
      if (node.isEnvelope) {
        if (++envelopeCount == 1) {
          totalWeightHundredths += _envelopeWeightHundredths(node);
        }
        continue;
      }
      totalWeightHundredths += _weightHundredths(line.weight.text) ?? 0;
      totalValueCents += _valueCents(line.value.text) ?? 0;
    }

    final children = <Widget>[];
    for (var i = 0; i < _lines.length; i++) {
      if (i > 0) children.add(const SizedBox(height: AppSpace.md));
      children.add(_buildLine(context, l, i));
    }
    if (widget.showErrors) {
      for (final message in [
        if (envelopeCount > 1) l.parcelEnvelopeOnce,
        if (totalWeightHundredths > _maxWeightHundredths)
          l.parcelTotalWeightExceeded,
        if (totalValueCents > _maxValueCents) l.parcelTotalValueExceeded,
      ]) {
        children.add(const SizedBox(height: AppSpace.md));
        children.add(
          InfoNotice(
            message: message,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        );
      }
    }
    if (allUsable && _lines.length < _maxLines) {
      children.add(const SizedBox(height: AppSpace.md));
      children.add(
        AppButton(
          label: l.parcelAddProduct,
          icon: Icons.add_rounded,
          variant: AppButtonVariant.tertiary,
          onPressed: widget.enabled ? _addLine : null,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildLine(BuildContext context, L l, int index) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final line = _lines[index];
    final root = _rootOf(line.category);
    final child = root == null
        ? null
        : _selectableChild(root, line.subcategory);
    final node = root == null ? null : _nodeFor(root, line.subcategory);
    final staleChild =
        root != null && line.subcategory != null && child == null;
    final selected =
        root == null || node == null || line.picker != _Picker.closed
        ? null
        : (root: root, child: child, node: node);
    final showChildren =
        selected == null &&
        root != null &&
        root.hasChildren &&
        line.picker != _Picker.roots &&
        (line.picker == _Picker.children ||
            (!root.selectable && child == null) ||
            staleChild);

    final IconData icon;
    final String title;
    String? subtitle;
    if (selected != null) {
      icon = parcelCategoryIcon(selected.node.icon);
      title = selected.node.localizedLabel(locale);
      if (selected.child != null) {
        subtitle = selected.root.localizedLabel(locale);
      }
    } else if (root != null && showChildren) {
      icon = parcelCategoryIcon(root.icon);
      title = root.localizedLabel(locale);
      subtitle = l.parcelChooseSubcategory;
    } else {
      icon = parcelCategoryIcon(root?.icon ?? 'category');
      title = l.parcelChooseCategory;
    }

    final head = index == 0 ? widget.head : null;
    final closed = line.closed && selected != null;
    void edit() => setState(() => line.closed = false);
    final header = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.brandSoft,
            borderRadius: AppRadius.rSm,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: AppIconSize.large, color: c.brandInk),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: text.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Text(
                    subtitle,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        if (selected != null && (head == null || !closed))
          AppIconButton(
            icon: Icons.edit_outlined,
            label: closed ? l.requestEditItem : l.parcelChangeProduct,
            onPressed: !widget.enabled
                ? null
                : closed
                ? edit
                : () => _openPicker(line),
          ),
        if (root != null && showChildren)
          AppButton(
            label: l.actionBack,
            icon: Icons.arrow_back_rounded,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: widget.enabled ? () => _backToRoots(line) : null,
          ),
        if (_lines.length > _minLines)
          AppIconButton(
            icon: Icons.delete_outline_rounded,
            label: l.parcelRemoveProduct,
            onPressed: widget.enabled ? () => _removeLine(index) : null,
          ),
      ],
    );

    final body = <Widget>[];
    if (closed) {
      body.add(const SizedBox(height: AppSpace.md));
      for (final notice in _productNotices(l, root!, child, node!)) {
        body
          ..add(notice)
          ..add(const SizedBox(height: AppSpace.md));
      }
      body.add(
        _ItemFigures(
          weight: formatWeight(
            context,
            _weightHundredths(line.weight.text)! / 100,
          ),
          worth: Money.eurCents(_valueCents(line.value.text)!).format(locale),
          items: line.quantity.text.trim(),
        ),
      );
    } else if (selected != null) {
      body.addAll(_productBody(context, l, line, selected));
    } else if (root != null && showChildren) {
      body.add(const SizedBox(height: AppSpace.sm));
      body.add(
        _categoryChips(
          context,
          [
            for (final option in root.children)
              if (option.selectable) option,
          ],
          child?.key,
          (option) => _chooseChild(line, option.key),
        ),
      );
      if (line.subcategory != null && child == null) {
        body.add(const SizedBox(height: AppSpace.sm));
        body.add(
          InfoNotice(
            message: l.parcelCategoryUnavailable,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        );
      } else if (widget.showErrors && child == null) {
        body.add(_inlineError(context, l.validationSelectOne));
      }
    } else {
      body.add(const SizedBox(height: AppSpace.sm));
      body.add(
        _categoryChips(
          context,
          widget.categories,
          line.category,
          (option) => _chooseRoot(line, option),
        ),
      );
      if (line.category != null && root == null) {
        body.add(const SizedBox(height: AppSpace.sm));
        body.add(
          InfoNotice(
            message: l.parcelCategoryUnavailable,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        );
      } else if (widget.showErrors && line.category == null) {
        body.add(_inlineError(context, l.validationSelectOne));
      }
    }

    final showHeader =
        head == null || selected == null || _lines.length > _minLines;
    return AppCard(
      key: ValueKey<int>(line.id),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...?head?.call(context, closed && widget.enabled ? edit : null),
          if (head != null && showHeader) const SizedBox(height: AppSpace.md),
          // The kind of the first line was chosen on the page before; it comes
          // back when that choice no longer stands or there are several items.
          if (showHeader) header,
          ...body,
        ],
      ),
    );
  }

  List<Widget> _productBody(
    BuildContext context,
    L l,
    _ProductLine line,
    _Selection selected,
  ) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final root = selected.root;
    final child = selected.child;
    final node = selected.node;
    final sections = <List<Widget>>[];

    if (root.selectable && root.hasChildren) {
      final options = [
        for (final option in root.children)
          if (option.selectable) option,
      ];
      if (options.isNotEmpty) {
        sections.add([
          Text(
            l.parcelOptionalType,
            style: text.bodySmall?.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: AppSpace.sm),
          _categoryChips(
            context,
            options,
            child?.key,
            (option) => _chooseChild(
              line,
              option.key == child?.key ? null : option.key,
            ),
          ),
        ]);
      }
    }

    for (final notice in _productNotices(l, root, child, node)) {
      sections.add([notice]);
    }

    final prompt = node.proofPrompt;
    if (node.isEnvelope) {
      final weight = node.defaultWeightKg;
      if (weight != null) {
        sections.add([
          Text(
            l.parcelEnvelopeWeight(formatWeight(context, weight)),
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ]);
      }
    } else {
      sections.add([
        Text(
          l.parcelLineTotalsHelp,
          style: text.bodySmall?.copyWith(color: c.textTertiary),
        ),
        const SizedBox(height: AppSpace.sm),
        ..._productFields(l, line),
      ]);
    }

    if (prompt != null) {
      sections.add([
        ProductProof(
          key: ValueKey('${line.id}:${root.key}:${child?.key ?? ''}'),
          prompt: prompt.localizedLabel(locale),
          proofId: line.proofId,
          enabled: widget.enabled,
          onBeforePick: widget.onBeforePick,
          showRequiredError: widget.showErrors && line.proofId == null,
          onChanged: (id) => _onProofChanged(line, root.key, child?.key, id),
        ),
      ]);
    }

    if (sections.isEmpty) return const [];
    return [
      const SizedBox(height: AppSpace.md),
      for (var i = 0; i < sections.length; i++) ...[
        if (i > 0) const SizedBox(height: AppSpace.md),
        ...sections[i],
      ],
    ];
  }

  List<Widget> _productNotices(
    L l,
    ParcelCategory root,
    ParcelCategory? child,
    ParcelCategory node,
  ) {
    final notices = <Widget>[];
    final warnings = <String>{?root.warningCode, ?child?.warningCode};
    for (final warning in warnings) {
      final message = switch (warning) {
        'medicine' => l.parcelMedicineWarning,
        'perfumes' => l.parcelPerfumesWarning,
        _ => null,
      };
      if (message == null) continue;
      notices.add(
        InfoNotice(
          message: message,
          tone: StatusTone.action,
          icon: Icons.warning_amber_rounded,
        ),
      );
    }
    if (node.requiresApproval) {
      notices.add(
        InfoNotice(
          message: l.parcelApprovalNotice,
          tone: StatusTone.progress,
          icon: Icons.fact_check_outlined,
        ),
      );
    }
    return notices;
  }

  List<Widget> _productFields(L l, _ProductLine line) {
    final description = AppTextField(
      label: l.parcelProductDescription,
      hint: l.parcelProductDescriptionHint,
      controller: line.description,
      enabled: widget.enabled,
      minLines: 1,
      maxLines: 3,
      errorText: widget.showErrors
          ? _descriptionProblem(l, line.description.text)
          : null,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.next,
      onChanged: _onTextChanged,
    );
    final quantity = AppTextField(
      label: l.parcelQuantity,
      controller: line.quantity,
      isRequired: true,
      enabled: widget.enabled,
      errorText: widget.showErrors
          ? _quantityProblem(l, line.quantity.text)
          : null,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
      onChanged: _onTextChanged,
    );
    final weight = AppTextField(
      label: l.parcelLineWeight,
      controller: line.weight,
      unit: l.requestWeightUnit,
      isRequired: true,
      enabled: widget.enabled,
      errorText: widget.showErrors ? _weightProblem(l, line.weight.text) : null,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.allow(_weightChars),
        LengthLimitingTextInputFormatter(6),
      ],
      onChanged: _onTextChanged,
    );

    final value = AppAmountField(
      label: l.parcelLineValue,
      controller: line.value,
      isRequired: true,
      enabled: widget.enabled,
      errorText: widget.showErrors
          ? _valueProblem(l, line.value.text, line.category)
          : null,
      onChanged: _onTextChanged,
    );

    return [
      LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.25;
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [weight, value],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: weight),
              const SizedBox(width: AppSpace.md),
              Expanded(child: value),
            ],
          );
        },
      ),
      quantity,
      description,
    ];
  }

  Widget _categoryChips(
    BuildContext context,
    List<ParcelCategory> options,
    String? selectedKey,
    ValueChanged<ParcelCategory> onSelected,
  ) {
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.sm,
      children: [
        for (final option in options)
          ChoiceChip(
            avatar: Icon(
              parcelCategoryIcon(option.icon),
              size: AppIconSize.small,
              color: !widget.enabled
                  ? c.textTertiary
                  : option.key == selectedKey
                  ? c.onBrand
                  : c.textSecondary,
            ),
            label: Text(
              option.localizedLabel(locale),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            selected: option.key == selectedKey,
            onSelected:
                widget.enabled && (option.selectable || option.hasChildren)
                ? (_) => onSelected(option)
                : null,
          ),
      ],
    );
  }

  Widget _inlineError(BuildContext context, String message) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.sm),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.danger),
      ),
    ),
  );
}

class _ProductLine {
  _ProductLine(this.id, ProductDraft draft)
    : category = draft.category,
      subcategory = draft.subcategory,
      proofId = draft.proofId,
      quantity = TextEditingController(text: draft.quantity),
      weight = TextEditingController(text: draft.weight),
      value = TextEditingController(text: draft.value),
      description = TextEditingController(text: draft.description);

  final int id;
  String? category;
  String? subcategory;
  int? proofId;
  String? proofPrompt;
  _Picker picker = _Picker.closed;

  /// Shown as its figures rather than its fields.
  bool closed = false;
  final TextEditingController quantity;
  final TextEditingController weight;
  final TextEditingController value;
  final TextEditingController description;

  ProductDraft get draft => ProductDraft(
    category: category,
    subcategory: subcategory,
    description: description.text,
    quantity: quantity.text,
    weight: weight.text,
    value: value.text,
    proofId: proofId,
  );

  void dispose() {
    quantity.dispose();
    weight.dispose();
    value.dispose();
    description.dispose();
  }
}

/// A complete line at a glance: weight, worth and how many.
class _ItemFigures extends StatelessWidget {
  const _ItemFigures({
    required this.weight,
    required this.worth,
    required this.items,
  });

  final String weight;
  final String worth;
  final String items;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final figures = [
      (weight, l.requestFactWeight),
      (worth, l.requestFactWorth),
      (items, l.requestFactItems),
    ];
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        children: [
          for (final (figure, name) in figures)
            DetailRow(label: name, value: Text(figure)),
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        children: [
          for (final (i, (figure, name)) in figures.indexed) ...[
            if (i > 0) const VerticalDivider(width: 1),
            Expanded(
              child: MergeSemantics(
                child: Column(
                  children: [
                    Text(
                      figure,
                      textAlign: TextAlign.center,
                      style: text.titleMedium,
                    ),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: text.labelMedium?.copyWith(
                        fontWeight: FontWeight.w400,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
