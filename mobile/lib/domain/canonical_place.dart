import 'json.dart';

enum CanonicalPlaceType { locality, airport, adminRegion, unknown }

enum CanonicalPlaceSearchRelation { directMatch, servesPlace, nearby, unknown }

/// Stable geography-catalogue identity.  Names are presentation only; the
/// server resolves [matchingLocalityId] and compatibility never compares text.
class CanonicalPlace {
  const CanonicalPlace({
    required this.id,
    required this.countryCode,
    required this.type,
    required this.name,
    required this.displayLabel,
    required this.parentName,
    required this.parentAdminLevel,
    required this.matchingLocalityId,
    this.iataCode,
    this.matchingLocalityName,
    this.latitude,
    this.longitude,
    this.timeZone,
    this.availableForMatching = true,
    this.searchRelation = CanonicalPlaceSearchRelation.unknown,
    this.searchContextName,
    this.searchContextId,
    this.searchDistanceKm,
  });

  factory CanonicalPlace.fromJson(Map<String, dynamic> json) {
    final matching = readObject(json['matching_locality']);
    final searchContext = readObject(json['search_context']);
    return CanonicalPlace(
      id: readInt(json['id']) ?? 0,
      countryCode: readText(json['country_code']),
      type: readEnum(
        json['place_type'],
        CanonicalPlaceType.values,
        fallback: CanonicalPlaceType.unknown,
        aliases: const {'admin_region': CanonicalPlaceType.adminRegion},
      ),
      name: readText(json['name']),
      displayLabel: readText(json['display_label']),
      parentName: readText(json['parent_name']),
      parentAdminLevel: readText(json['parent_admin_level']),
      iataCode: readString(json['iata_code']),
      matchingLocalityId:
          readInt(json['matching_locality_id']) ?? readInt(matching?['id']),
      matchingLocalityName:
          readString(json['matching_locality_name']) ??
          readString(matching?['name']),
      latitude: readDouble(json['latitude']),
      longitude: readDouble(json['longitude']),
      timeZone: readString(json['time_zone']),
      availableForMatching: json['available_for_matching'] != false,
      searchRelation: readEnum(
        json['search_relation'],
        CanonicalPlaceSearchRelation.values,
        fallback: CanonicalPlaceSearchRelation.unknown,
      ),
      searchContextName: readString(searchContext?['name']),
      searchContextId: readInt(searchContext?['id']),
      searchDistanceKm: readDouble(json['search_distance_km']),
    );
  }

  final int id;
  final String countryCode;
  final CanonicalPlaceType type;
  final String name;
  final String displayLabel;
  final String parentName;

  /// The parent's own administrative tier as the reviewed catalogue records it
  /// — `wilaya`, `department`, `province`, `state` and so on. Empty when the
  /// source names no tier. Presentation only: the client never derives a tier
  /// from a country or a name.
  final String parentAdminLevel;
  final String? iataCode;
  final int? matchingLocalityId;
  final String? matchingLocalityName;
  final double? latitude;
  final double? longitude;

  /// The IANA zone a clock at this place follows (`Europe/Paris`,
  /// `Atlantic/Canary`), decided by the server from the catalogue. Journey
  /// times are read and entered in it; see `PlaceClock`.
  final String? timeZone;
  final bool availableForMatching;

  /// Why this airport appeared for the current search. Presentation only:
  /// selection and matching continue to use [id] and [matchingLocalityId].
  final CanonicalPlaceSearchRelation searchRelation;
  final String? searchContextName;

  /// The catalogue id of the city this airport was recommended for, when the
  /// server explained the recommendation. Never used for matching — only to
  /// tell an airport of *this* city apart from one nearby.
  final int? searchContextId;
  final double? searchDistanceKm;

  bool get isAirport => type == CanonicalPlaceType.airport;

  /// Whether this airport belongs to [city]: the catalogue resolves it to the
  /// city, or the search said it serves the city. A nearby airport only shares
  /// the search context and is not the city's own.
  bool servesCity(CanonicalPlace city) {
    final locality = matchingLocalityId;
    if (locality != null &&
        (locality == city.id || locality == city.matchingLocalityId)) {
      return true;
    }
    return _searchContextIs(city) &&
        searchRelation == CanonicalPlaceSearchRelation.servesPlace;
  }

  /// Whether this airport surfaced for [city] at all — served or nearby. A
  /// nearby airport is a labelled suggestion the traveller may pick themselves,
  /// never an automatic answer.
  bool isSuggestedFor(CanonicalPlace city) =>
      servesCity(city) || _searchContextIs(city);

  bool _searchContextIs(CanonicalPlace city) {
    final context = searchContextId;
    return context != null &&
        (context == city.id || context == city.matchingLocalityId);
  }
}

class GeographyCountry {
  const GeographyCountry({required this.code, required this.name});

  factory GeographyCountry.fromJson(Map<String, dynamic> json) =>
      GeographyCountry(
        code: readText(json['code']).toUpperCase(),
        name: readText(json['name']),
      );

  final String code;
  final String name;
}
