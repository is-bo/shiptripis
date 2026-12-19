/// Naming a delivery request's route on screen.
///
/// A published V1 request's route **is** its two canonical catalogue places,
/// `pickup_place` and `delivery_place`. The `Location` fields beside them are
/// the sender's *optional* preferred meeting points, and since Phase 8F-B the
/// map is optional during creation — so on most requests they are null.
///
/// Three screens read only those optional points and drew the route from
/// them: the request detail showed an empty route card, and the Deliveries and
/// Home rows showed a bare arrow (J7B). Journeys had the identical defect and
/// J1.2 fixed it with [endpointLabel]; requests now go through the same
/// function — the canonical place first, the coarse Location only for a
/// legacy row that has no place, and nothing invented.
///
/// An airport endpoint reads as the spec's locked route stop, `Algiers · ALG`:
/// the city the catalogue says it serves, with the code the sender actually
/// chose. The airport's own name is long enough that a 320-point route line
/// cut it to "Houari Bou…" and lost the code, which is the part that matters.
/// A locality never gains a code it was not given.
library;

import 'package:flutter/widgets.dart';

import '../../domain/canonical_place.dart';
import '../../domain/delivery_request.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart' show MatchParcelProduct;
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../journeys/journey_labels.dart';

/// Where the parcel is collected: the catalogue place (with its IATA code when
/// the sender chose an airport), or an em dash when nothing was recorded.
String requestPickupLabel(L l, DeliveryRequest request) =>
    _endpoint(l, request.pickupPlace, request.pickupLocation);

/// Where the parcel is delivered. See [requestPickupLabel].
String requestDeliveryLabel(L l, DeliveryRequest request) =>
    _endpoint(l, request.deliveryPlace, request.deliveryLocation);

String _endpoint(L l, CanonicalPlace? place, AppLocation? location) {
  final iata = place?.iataCode ?? '';
  final city = place?.matchingLocalityName ?? '';
  if (place != null && place.isAirport && iata.isNotEmpty && city.isNotEmpty) {
    return l.findTravelersStop(city, iata);
  }
  return endpointLabel(place, location);
}

/// Whether both ends of the route are known.
///
/// False only for a historical row that genuinely carries no route. Such a
/// request says "Route not recorded" rather than drawing an arrow between two
/// dashes, and a route is never reconstructed for it.
bool requestHasRoute(DeliveryRequest request) =>
    _endpointKnown(request.pickupPlace, request.pickupLocation) &&
    _endpointKnown(request.deliveryPlace, request.deliveryLocation);

bool _endpointKnown(CanonicalPlace? place, AppLocation? location) =>
    place != null || (location?.coarseLabel.isNotEmpty ?? false);

/// The weight a request is described by, or — for documents, which the
/// server prices without one — the category's own name.
///
/// Empty when there is nothing to say: a category that carries a weight but
/// the request has none.
String requestWeightLabel(
  BuildContext context,
  double? weightKg,
  ItemCategory category,
) => category == ItemCategory.documents
    ? itemCategoryLabel(L.of(context), category)
    : formatWeight(context, weightKg);

/// The sender-facing name of an item category, in the app's language.
String itemCategoryLabel(L l, ItemCategory category) => switch (category) {
  ItemCategory.documents => l.requestCategoryDocuments,
  ItemCategory.smallBox => l.requestCategorySmallBox,
  ItemCategory.electronics => l.requestCategoryElectronics,
  ItemCategory.clothing => l.requestCategoryClothing,
  ItemCategory.other || ItemCategory.unknown => l.requestCategoryOther,
};

/// The stored parent and child labels of one product line, in the app's
/// language. Empty labels are skipped rather than replaced by raw keys.
String productSnapshotLabel(Locale locale, ParcelProduct product) {
  final parent = product.categoryLabels.localizedLabel(locale).trim();
  final child = (product.subcategoryLabels?.localizedLabel(locale) ?? '')
      .trim();
  return [
    if (parent.isNotEmpty) parent,
    if (child.isNotEmpty) child,
  ].join(' · ');
}

/// The name a request is shown under: the sender's free text when present,
/// otherwise the first product line's stored labels, otherwise the item
/// category's own name.
String requestTitleLabel(BuildContext context, L l, DeliveryRequest request) {
  final title = request.title.trim();
  if (title.isNotEmpty) return title;
  if (request.products.isNotEmpty) {
    final label = productSnapshotLabel(
      Localizations.localeOf(context),
      request.products.first,
    );
    // Stored labels only: a legacy row with an empty label must not fall
    // back to a raw key such as "box".
    if (label.isNotEmpty) return label;
  }
  return itemCategoryLabel(l, request.category);
}

/// The localized name of one product line on a match: the current catalogue's
/// labels for its category and, when present, its subcategory, joined by
/// ` · `. A key the catalogue does not list (a custom or retired row) is shown
/// as sent; a catalogue node with no stored label falls back to its key.
String matchProductLineLabel(
  Locale locale,
  MatchParcelProduct product,
  List<ParcelCategory>? categories,
) {
  final tree = categories ?? const <ParcelCategory>[];
  ParcelCategory? root;
  for (final node in tree) {
    if (node.key == product.category) {
      root = node;
      break;
    }
  }
  final categoryLabel = _catalogueLabel(root, product.category, locale);
  final subcategoryKey = product.subcategory;
  String? subcategoryLabel;
  if (subcategoryKey != null) {
    ParcelCategory? child;
    for (final node in root?.children ?? const <ParcelCategory>[]) {
      if (node.key == subcategoryKey) {
        child = node;
        break;
      }
    }
    subcategoryLabel = _catalogueLabel(child, subcategoryKey, locale);
  }
  return [
    if (categoryLabel.isNotEmpty) categoryLabel,
    if (subcategoryLabel != null && subcategoryLabel.isNotEmpty)
      subcategoryLabel,
  ].join(' · ');
}

String _catalogueLabel(ParcelCategory? node, String key, Locale locale) {
  if (node != null) return node.localizedLabel(locale);
  return key.trim();
}
