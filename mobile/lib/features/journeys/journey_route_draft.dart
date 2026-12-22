/// A journey route while it is being built or edited, expressed as **stops**.
///
/// ## Why this exists
///
/// The first version of this screen asked people to think in *legs*. Picking
/// Jijel and Paris produced one leg, Jijel → Paris, and "Add a leg" appended
/// to the end of the chain. So a traveller who then wanted
/// Jijel → Algiers → Paris had no way in: adding a stop put it *after* Paris.
/// The only route to the answer was to delete Paris, add Algiers, and add
/// Paris again. Real-device QA found exactly that, and it is not a copy
/// problem — it is the wrong noun.
///
/// People think in stops. So this model holds stops, and derives the legs
/// between them. Inserting Algiers between Jijel and Paris splits one segment
/// into two; the destination never has to be taken apart to reach the middle.
///
/// ## The chain cannot come apart
///
/// A leg's endpoints are never typed. Segment *k* runs from stop *k* to stop
/// *k+1*, so three of the server's rules are structurally impossible to break
/// rather than merely validated: positions are contiguous from zero, the
/// first leg begins where the journey does, and each leg starts where the
/// last one ended.
///
/// ## A stop is a place, and sometimes an airport at that place
///
/// The catalogue resolves CDG to Paris and ALG to Algiers, so an airport is
/// not a separate stop from the city it serves — it is *how that stop is
/// reached by air*. Two consecutive stops must be different localities, which
/// is why "CDG then Paris" is not a leg and "Jijel then Algiers/ALG" is. A
/// stop therefore carries an optional [RouteStopDraft.airport], and the
/// endpoint actually sent is that airport when one is chosen.
///
/// This is what keeps the airport transition honest. A city never silently
/// becomes an airport: when a segment must fly, the editor asks which airport,
/// and the route then reads
///
///     Jijel  —drive→  Algiers (ALG)  —flight→  Paris (CDG)
///
/// ## A ferry runs between cities, never airports
///
/// A sea segment joins two port *cities*, so it ignores the airport a stop was
/// reached by: Marseille —sea→ Algiers is sent as Marseille and Algiers even
/// when the same stops also carry airports for a flight on the other side.
///
/// ## Which routes the trip offers
///
/// A trip with three or more stops offers every ordered pickup → drop-off
/// pair, and a traveller can switch pairs off. The choice is held by stop
/// identity rather than position, so inserting, removing or reordering a stop
/// never moves a decision onto a different pair; the last pair on stays on.
library;

import 'package:flutter/widgets.dart';

import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/forms.dart' show parseDecimalInput;
import '../../domain/canonical_place.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/journey.dart';
import '../../domain/parcel_catalogue.dart';
import '../../domain/sea_crossings.dart';
import '../../domain/transport_mode.dart';
import '../../domain/transport_rules.dart';

/// The server's own ceiling, enforced here so nobody builds a 21st leg only
/// to have the whole journey refused.
const int maxJourneyLegs = 20;

/// The per-leg weight ceiling shared with the server. It is a typo guard, not
/// a commercial limit, so it is far above anything one person carries.
const double maxJourneyLegCapacityKg = 20000.0;

/// The optional per-leg parcel limit, as the server bounds it.
const int maxJourneyLegParcels = 10000;

/// The longest handover note the server stores.
const int maxStopNoteLength = 280;

ItemCategory? _legacyCategory(String key) => switch (key) {
  'documents' => ItemCategory.documents,
  'small_box' => ItemCategory.smallBox,
  'electronics' => ItemCategory.electronics,
  'clothing' => ItemCategory.clothing,
  'other' => ItemCategory.other,
  _ => null,
};

/// Localized names of the categories the traveller really refuses, in the
/// loaded catalogue's order. A group whose selectable nodes are all refused
/// reads by its group label; a partial refusal names only the refused
/// selectable nodes, the directly selectable root included. A saved key the
/// catalogue no longer lists follows if it has a legacy name and is otherwise
/// left out: a raw key is never returned.
List<String> refusedCategoryLabels({
  required Iterable<String> refusedKeys,
  required List<ParcelCategory> roots,
  required Locale locale,
  required String Function(ItemCategory) legacyLabel,
  Map<String, bool> exceptions = const {},
}) {
  final refused = refusedKeys.toSet();
  final labels = <String>[];
  for (final root in roots) {
    final rootCarried = !refused.contains(root.key);
    final selectable = <ParcelCategory>[
      if (root.selectable) root,
      for (final child in root.children)
        if (child.selectable) child,
    ];
    final declined = [
      for (final node in selectable)
        if (!(node.key == root.key
            ? rootCarried
            : exceptions[node.key] ?? rootCarried))
          node,
    ];
    if (declined.isEmpty) continue;
    if (declined.length == selectable.length) {
      labels.add(root.localizedLabel(locale));
    } else {
      labels.addAll([for (final node in declined) node.localizedLabel(locale)]);
    }
  }
  final rootKeys = {for (final root in roots) root.key};
  final childKeys = {
    for (final root in roots)
      for (final child in root.children) child.key,
  };
  final unlisted = {
    ...refused,
    for (final entry in exceptions.entries)
      if (!entry.value && !childKeys.contains(entry.key)) entry.key,
  }.difference(rootKeys);
  for (final key in unlisted) {
    final legacy = _legacyCategory(key);
    if (legacy != null) labels.add(legacyLabel(legacy));
  }
  return labels;
}

/// The offered journey times per mode, as the traveller thinks of them.
const Map<LegMode, List<Duration>> journeyDurationChips = {
  LegMode.flight: [
    Duration(hours: 1),
    Duration(hours: 1, minutes: 30),
    Duration(hours: 2),
    Duration(hours: 2, minutes: 30),
    Duration(hours: 3),
    Duration(hours: 4),
  ],
  LegMode.drive: [
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 3),
    Duration(hours: 4),
    Duration(hours: 6),
    Duration(hours: 8),
  ],
  LegMode.sea: [
    Duration(hours: 6),
    Duration(hours: 8),
    Duration(hours: 10),
    Duration(hours: 12),
    Duration(hours: 15),
    Duration(hours: 20),
  ],
};

/// The offered gaps between one leg landing and the next leaving, starting
/// with "On arrival".
const List<Duration> journeyTransferChips = [
  Duration.zero,
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 1, minutes: 30),
  Duration(hours: 2),
  Duration(hours: 3),
];

/// How a draft mode reads as the parsed [TransportMode] the design system
/// knows how to draw.
extension LegModeTransport on LegMode {
  TransportMode get transport => switch (this) {
    LegMode.flight => TransportMode.flight,
    LegMode.drive => TransportMode.drive,
    LegMode.sea => TransportMode.sea,
  };
}

/// One stop on the route.
class RouteStopDraft {
  RouteStopDraft({
    required this.place,
    this.airport,
    this.windowStart,
    this.windowEnd,
    String note = '',
  }) {
    this.note.text = note;
  }

  /// Handover options for this stop. The defaults — no window, no note — are
  /// what a stop that was never configured means, and are not sent.
  DateTime? windowStart;
  DateTime? windowEnd;

  /// A handover window stated as a quick choice, in hours relative to this
  /// stop's own times: before leaving from it, or after arriving at the last
  /// stop (see [JourneyRouteDraft.quickHoursFor]). When set, it is the window — [windowStart] and [windowEnd] are
  /// ignored until the traveller picks other times.
  int? windowHours;

  final note = TextEditingController();

  void dispose() => note.dispose();

  /// What the traveller chose: usually a city, sometimes an airport directly.
  CanonicalPlace place;

  /// The airport this stop is reached by, when a touching segment flies and
  /// [place] is not itself an airport. Never inferred — always chosen.
  CanonicalPlace? airport;

  /// The place actually sent to the server for this stop's legs.
  CanonicalPlace get endpoint => airport ?? place;

  /// The zone a clock at this stop follows. An airport and the city it serves
  /// share one, so either endpoint answers for the stop.
  String? get timeZone => endpoint.timeZone ?? place.timeZone;

  bool get resolvesToAirport => endpoint.isAirport;

  /// The canonical locality the server will match on. Backend-owned: a
  /// catalogue row that resolves to nothing is not quietly treated as
  /// matching itself.
  int? get matchingLocalityId => endpoint.matchingLocalityId;

  /// True once [airport] no longer belongs to [place] — after the stop's city
  /// was changed, for instance.
  bool get airportIsStale {
    final chosen = airport;
    if (chosen == null) return false;
    if (place.isAirport) return true;
    return !chosen.isSuggestedFor(place);
  }
}

/// One leg between two stops, while it is being filled in.
class RouteSegmentDraft {
  RouteSegmentDraft({
    required this.mode,
    this.id,
    this.departAt,
    this.arriveAt,
    String capacityKg = '',
    String flightNumber = '',
    String parcels = '',
  }) {
    capacity.text = capacityKg;
    this.flightNumber.text = flightNumber;
    this.parcels.text = parcels;
  }

  /// The server's leg id when this segment came from a saved journey. Kept
  /// through edits so an unchanged flight leg keeps its reviewed proof.
  int? id;

  LegMode mode;
  DateTime? departAt;
  DateTime? arriveAt;

  /// Non-null in duration mode: the arrival is `departAt + duration`. Null
  /// means the traveller enters the arrival themselves.
  Duration? duration;

  /// The gap between the previous leg's arrival and this departure, as last
  /// set by a transfer chip or the picker. Leg 0 never has one.
  Duration? transfer;

  final capacity = TextEditingController();
  final flightNumber = TextEditingController();

  /// Optional parcel-count limit. Empty means "not limited".
  final parcels = TextEditingController();

  TransportMode get displayMode => mode.transport;

  TransportModeDraft get wireMode => switch (mode) {
    LegMode.flight => TransportModeDraft.flight,
    LegMode.drive => TransportModeDraft.drive,
    LegMode.sea => TransportModeDraft.sea,
  };

  void dispose() {
    capacity.dispose();
    flightNumber.dispose();
    parcels.dispose();
  }
}

/// Everything wrong with one segment, per field, so each message lands on the
/// input that caused it.
typedef SegmentIssues = ({
  String? depart,
  String? arrive,
  String? capacity,
  String? flightNumber,

  /// The optional per-leg parcel limit, when what was typed is not allowed.
  String? parcels,

  /// The segment is a sea leg the server would refuse right now, and why.
  SeaRefusal? sea,

  /// The segment must fly but one or both of its stops is not an airport.
  bool needsAirports,

  /// The two stops resolve to the same city, so there is no leg between them.
  bool stopsAreTheSamePlace,
});

/// What is wrong with one stop's handover options.
typedef StopIssues = ({String? window});

/// One pickup → drop-off pair, kept by stop identity rather than position so
/// inserting, removing or moving a stop never shifts a traveller's choice onto
/// a different pair.
typedef RoutePair = ({RouteStopDraft pickup, RouteStopDraft dropoff});

/// The quick answers offered above the per-pair switches. [custom] is what is
/// selected when the current set of pairs matches none of the others, and
/// choosing it changes nothing.
enum RoutePreset { all, international, finalDestination, custom }

/// The steps the journey form is split into. Validation is asked per step so
/// a screen can tell which one still has an answer missing.
///
/// The first four are counted in the step bar. The last two are pages opened
/// from one of them for a detail most trips leave alone: the kinds of parcel
/// (from the space step) and the meeting times (from the review).
enum JourneyFormStep {
  route,
  legs,
  space,
  review,
  kinds,
  pickup;

  static const counted = [route, legs, space, review];

  /// The step a detail page goes back to; null for a counted step.
  JourneyFormStep? get parent => switch (this) {
    kinds => space,
    pickup => review,
    _ => null,
  };
}

/// The stops, the segments derived from them, and the edits people make.
///
/// A [ChangeNotifier] rather than immutable state: the segments own text
/// controllers whose lifetime has to follow the segment, and rebuilding the
/// whole route on every keystroke would drop the cursor.
class JourneyRouteDraft extends ChangeNotifier {
  JourneyRouteDraft();

  /// Rebuilds the editable route from a saved journey.
  ///
  /// The journey's own endpoints are what the traveller chose; a leg endpoint
  /// that is an airport becomes that stop's airport rather than replacing the
  /// city, so re-opening the editor shows "Paris (CDG)" and not "CDG".
  factory JourneyRouteDraft.fromJourney(Journey journey) {
    final draft = JourneyRouteDraft();
    final legs = journey.legs;
    if (legs.isEmpty) {
      final start = journey.startPlace;
      final end = journey.destinationPlace;
      if (start != null) draft._stops.add(RouteStopDraft(place: start));
      if (start != null && end != null) {
        draft._stops.add(RouteStopDraft(place: end));
        draft._segments.add(
          RouteSegmentDraft(mode: defaultModeFor(start, end)),
        );
      }
      return draft;
    }

    RouteStopDraft stopFor(
      CanonicalPlace? legEndpoint,
      CanonicalPlace? chosen,
    ) {
      final endpoint = legEndpoint ?? chosen;
      if (endpoint == null) {
        return RouteStopDraft(place: chosen ?? legEndpoint!);
      }
      if (!endpoint.isAirport) return RouteStopDraft(place: endpoint);
      // The city the traveller named, when the journey recorded one that this
      // airport serves; otherwise the airport stands for itself.
      final city =
          chosen != null &&
              !chosen.isAirport &&
              chosen.matchingLocalityId == endpoint.matchingLocalityId
          ? chosen
          : null;
      return city == null
          ? RouteStopDraft(place: endpoint)
          : RouteStopDraft(place: city, airport: endpoint);
    }

    draft._stops.add(stopFor(legs.first.originPlace, journey.startPlace));
    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      final isLast = i == legs.length - 1;
      draft._stops.add(
        stopFor(
          leg.destinationPlace,
          isLast ? journey.destinationPlace : leg.destinationPlace,
        ),
      );
      draft._segments.add(
        RouteSegmentDraft(
          id: leg.id,
          mode: switch (leg.mode) {
            TransportMode.flight => LegMode.flight,
            TransportMode.sea => LegMode.sea,
            _ => LegMode.drive,
          },
          departAt: leg.departAt,
          arriveAt: leg.arriveAt,
          capacityKg: leg.capacityKg == null
              ? ''
              : leg.capacityKg!.toStringAsFixed(2),
          flightNumber: leg.flightNumber,
          parcels: leg.capacityParcels?.toString() ?? '',
        ),
      );
    }

    // One capacity for the whole trip unless the legs really differ. An
    // untouched edit of equal legs sends the same number back; unequal legs
    // keep their own values behind the per-leg switch.
    final firstLeg = legs.first;
    final legsShareCapacity = legs.every(
      (leg) =>
          leg.capacityKg == firstLeg.capacityKg &&
          leg.capacityParcels == firstLeg.capacityParcels,
    );
    draft.perLegCapacity = !legsShareCapacity;
    if (legsShareCapacity) {
      draft.sharedCapacity.text = firstLeg.capacityKg?.toStringAsFixed(2) ?? '';
      draft.sharedParcels.text = firstLeg.capacityParcels?.toString() ?? '';
    }

    // The gaps the saved times already describe, so a transfer chip opens on
    // the one that is really there. Legs come back in manual mode.
    for (var i = 1; i < draft._segments.length; i++) {
      final previousArrive = draft._segments[i - 1].arriveAt;
      final departAt = draft._segments[i].departAt;
      if (previousArrive == null || departAt == null) continue;
      final gap = departAt.difference(previousArrive);
      if (!gap.isNegative) draft._segments[i].transfer = gap;
    }

    // The handover detail the owner set. A stop the payload does not list was
    // never configured and keeps the defaults. A stored window that is one of
    // the quick choices comes back as that choice, so a departure moved later
    // moves the window with it; anything else comes back as absolute times.
    for (final detail in journey.stops) {
      if (detail.position < 0 || detail.position >= draft._stops.length) {
        continue;
      }
      final stop = draft._stops[detail.position];
      final start = detail.windowStart;
      final end = detail.windowEnd;
      final quick = start != null && end != null
          ? draft._matchingQuickWindow(detail.position, start, end)
          : null;
      stop.windowHours = quick;
      stop.windowStart = quick == null ? start : null;
      stop.windowEnd = quick == null ? end : null;
      stop.note.text = detail.handoverNote;
    }

    // The routes the journey does not offer become exclusions, by stop
    // identity, so moving a stop around keeps the choice on the right pair.
    for (final route in journey.routes) {
      if (route.enabled) continue;
      if (route.pickup < 0 ||
          route.dropoff >= draft._stops.length ||
          route.pickup >= route.dropoff) {
        continue;
      }
      draft._excludedRoutes.add((
        pickup: draft._stops[route.pickup],
        dropoff: draft._stops[route.dropoff],
      ));
    }

    // The saved keys, exactly as stored: staff-added categories survive, and
    // nothing is pruned until the active catalogue actually loads.
    draft.refusedCategories.addAll(journey.refusedCategories);
    draft.categoryExceptions.addAll(journey.categoryExceptions);
    draft.acceptsFragile = journey.acceptsFragile;
    draft.maxParcelSize = journey.maxParcelSize;
    return draft;
  }

  final List<RouteStopDraft> _stops = [];
  final List<RouteSegmentDraft> _segments = [];

  /// The capacity entered once for the whole trip, in kilograms. Every leg is
  /// sent with this number unless the traveller says the legs differ — people
  /// who carry from the first leg to the last should type it once.
  final sharedCapacity = TextEditingController();

  /// The optional whole-number parcel limit for the whole trip.
  final sharedParcels = TextEditingController();

  /// When on, each leg carries its own capacity and parcel limit, starting
  /// from the shared values; when off — the default — every leg is sent with
  /// the shared ones.
  bool perLegCapacity = false;

  bool _disposed = false;

  /// True once the screen owning this draft has thrown it away, so work that
  /// lands late (an airport lookup) can drop the answer instead of writing to
  /// a disposed model.
  bool get isDisposed => _disposed;

  /// What this traveller will not take, as server root category keys. Empty —
  /// the default — takes everything. Declining every active category is not a
  /// journey, so the editor never lets the last one be switched off.
  final Set<String> refusedCategories = {};

  /// Child-key overrides of the root default: true accepts a child the root
  /// refuses, false declines one it accepts. Keyed by the globally unique
  /// active child key; empty — the default — follows each root.
  final Map<String, bool> categoryExceptions = {};
  bool acceptsFragile = true;

  /// The biggest parcel this traveller accepts. [ParcelSizeLimit.any] is the
  /// default and is sent as nothing.
  ParcelSizeLimit maxParcelSize = ParcelSizeLimit.any;

  /// The pickup → drop-off pairs this traveller does NOT carry. Everything is
  /// on until a pair is switched off; the last one on cannot be switched off.
  final Set<RoutePair> _excludedRoutes = {};
  RoutePreset? _lastRoutePreset;

  /// The ferry lines, or null while they are loading or could not be loaded.
  /// Null never blocks flight and road editing and never demotes a sea leg the
  /// traveller already has; it only means Sea is not offered for a new one.
  SeaCrossings? _crossings;
  SeaCrossings? get seaCrossings => _crossings;

  /// The server's own refusal of a sea leg, by segment, until the traveller
  /// changes something. Shown on the leg it belongs to.
  final Map<int, SeaRefusal> _serverRefusals = {};

  List<RouteStopDraft> get stops => List.unmodifiable(_stops);
  List<RouteSegmentDraft> get segments => List.unmodifiable(_segments);

  bool get hasBothEnds => _stops.length >= 2;
  bool get canAddStop => _segments.length < maxJourneyLegs;

  RouteStopDraft? get origin => _stops.isEmpty ? null : _stops.first;
  RouteStopDraft? get destination => _stops.length < 2 ? null : _stops.last;

  bool isIntermediate(int index) => index > 0 && index < _stops.length - 1;

  @override
  void dispose() {
    _disposed = true;
    sharedCapacity.dispose();
    sharedParcels.dispose();
    for (final segment in _segments) {
      segment.dispose();
    }
    for (final stop in _stops) {
      stop.dispose();
    }
    super.dispose();
  }

  /// Switches between one capacity for the whole trip and one per leg.
  ///
  /// Turning it on pre-fills every leg's empty capacity and parcel field from
  /// the shared values, so the traveller only edits the legs that differ.
  /// Turning it off keeps what was typed on each leg in memory; those values
  /// stop being used, and the shared ones are sent again.
  void setPerLegCapacity(bool value) {
    if (value == perLegCapacity) return;
    perLegCapacity = value;
    if (value) {
      for (final segment in _segments) {
        if (segment.capacity.text.trim().isEmpty) {
          segment.capacity.text = sharedCapacity.text;
        }
        if (segment.parcels.text.trim().isEmpty) {
          segment.parcels.text = sharedParcels.text;
        }
      }
    }
    notifyListeners();
  }

  /// A newly created leg, starting from the shared capacity while per-leg
  /// entry is on: inserting, appending or splitting a stop never leaves the
  /// traveller with an empty field the shared answer could have filled.
  RouteSegmentDraft _newSegment({
    required LegMode mode,
    int? id,
    DateTime? departAt,
    DateTime? arriveAt,
    String flightNumber = '',
    String capacityKg = '',
    String parcels = '',
  }) => RouteSegmentDraft(
    mode: mode,
    id: id,
    departAt: departAt,
    arriveAt: arriveAt,
    flightNumber: flightNumber,
    capacityKg: perLegCapacity && capacityKg.trim().isEmpty
        ? sharedCapacity.text
        : capacityKg,
    parcels: perLegCapacity && parcels.trim().isEmpty
        ? sharedParcels.text
        : parcels,
  );

  // -------------------------------------------------------------------------
  // Sea
  // -------------------------------------------------------------------------

  /// Gives the draft the server's ferry lines (or null when they cannot be
  /// had). Notifies without reconciling: a list that arrives late or changes
  /// must not silently rewrite a leg the traveller has already chosen.
  void setSeaCrossings(SeaCrossings? crossings) {
    if (identical(crossings, _crossings)) return;
    _crossings = crossings;
    notifyListeners();
  }

  /// Records the server's refusal of the sea leg at [position], so it shows on
  /// that leg. A reason this build does not know is ignored: the generic
  /// message already covers it.
  void markSeaRefused(int position, String? reason) {
    final refusal = SeaRefusal.fromServer(reason);
    if (refusal == null || position < 0 || position >= _segments.length) {
      return;
    }
    _serverRefusals[position] = refusal;
    notifyListeners();
  }

  /// Why a sea leg on segment [index] is a problem now: what the server told
  /// us on the last attempt, else what the ferry lines say.
  SeaRefusal? seaProblemFor(int index) {
    if (index < 0 ||
        index >= _segments.length ||
        !_segments[index].mode.isSea) {
      return null;
    }
    return _serverRefusals[index] ??
        seaRefusal(_stops[index].place, _stops[index + 1].place, _crossings);
  }

  /// True when Sea is missing from segment [index] only because the owner's
  /// switch is off, which is the one absence worth a line of explanation.
  bool seaSwitchedOffFor(int index) {
    if (index < 0 || index >= _segments.length) return false;
    return seaIsSwitchedOff(
      _stops[index].place,
      _stops[index + 1].place,
      _crossings,
    );
  }

  // -------------------------------------------------------------------------
  // Stops
  // -------------------------------------------------------------------------

  /// Sets the first stop, creating it when the route is empty.
  void setOrigin(CanonicalPlace place) {
    if (_stops.isEmpty) {
      _stops.add(RouteStopDraft(place: place));
    } else {
      _replacePlace(0, place);
    }
    _reconcile();
  }

  /// Sets the last stop, creating the first segment when it is the second
  /// place chosen.
  void setDestination(CanonicalPlace place) {
    if (_stops.isEmpty) return;
    if (_stops.length == 1) {
      _stops.add(RouteStopDraft(place: place));
      _segments.add(
        _newSegment(
          mode: defaultModeFor(_stops[0].endpoint, _stops[1].endpoint),
        ),
      );
    } else {
      _replacePlace(_stops.length - 1, place);
    }
    _reconcile();
  }

  /// The same trip the other way round, while it has only its two ends.
  void swapEnds() {
    if (_stops.length != 2) return;
    final from = _stops.first.place;
    _replacePlace(0, _stops.last.place);
    _replacePlace(1, from);
    _reconcile();
  }

  /// Changes any stop, including one in the middle.
  void setStop(int index, CanonicalPlace place) {
    if (index < 0 || index >= _stops.length) return;
    _replacePlace(index, place);
    _reconcile();
  }

  /// Chooses the airport a stop is reached by, for a segment that must fly.
  ///
  /// The city is left alone: a stop stays "Algiers", now reached via ALG.
  void setStopAirport(int index, CanonicalPlace airport) {
    if (index < 0 || index >= _stops.length) return;
    if (!airport.isAirport) return;
    final stop = _stops[index];
    if (stop.place.isAirport) {
      stop.place = airport;
      stop.airport = null;
    } else {
      stop.airport = airport;
    }
    _reconcile();
  }

  /// Inserts a stop **after** [afterIndex], splitting the segment that used to
  /// run past it.
  ///
  /// This is the operation the old screen had no way to express. The
  /// destination is untouched; the segment that spanned the gap becomes two,
  /// and the half that is still a flight keeps the flight number rather than
  /// making the traveller retype it.
  void insertStopAfter(int afterIndex, CanonicalPlace place) {
    if (!canAddStop) return;
    if (afterIndex < 0 || afterIndex >= _stops.length - 1) return;

    final original = _segments[afterIndex];
    final inserted = RouteStopDraft(place: place);
    _stops.insert(afterIndex + 1, inserted);

    final firstMode = defaultModeFor(
      _stops[afterIndex].endpoint,
      inserted.endpoint,
    );
    final secondMode = defaultModeFor(
      inserted.endpoint,
      _stops[afterIndex + 2].endpoint,
    );
    // Whatever the old span was, each half starts from a derived mode; a sea
    // leg is never carried onto a half it may not fit.

    // The original segment becomes the first half: it keeps the departure the
    // traveller already entered, because that is still when they set off. The
    // arrival belonged to the whole span, so it moves to the second half —
    // it is still when the traveller reaches the final stop of that span.
    final wasFlight = original.mode.isFlight;
    final carriedFlightNumber = original.flightNumber.text;
    final originalArrive = original.arriveAt;
    original.mode = firstMode;
    original.arriveAt = null;
    original.duration = null;
    // A leg's identity belongs to the pair of places it joins, so splitting
    // the span means *neither* half is the leg the server stored. Both are new
    // rows, and any proof on the old leg goes with it — a boarding pass for
    // Jijel → Paris does not evidence Jijel → Algiers.
    original.id = null;
    if (!firstMode.isFlight) original.flightNumber.clear();

    final second = _newSegment(
      mode: secondMode,
      arriveAt: originalArrive,
      capacityKg: original.capacity.text,
      parcels: original.parcels.text,
      flightNumber: wasFlight && secondMode.isFlight && !firstMode.isFlight
          ? carriedFlightNumber
          : '',
    );
    _segments.insert(afterIndex + 1, second);
    _reconcile();
  }

  /// Adds a stop past the destination, with a leg from the old destination to
  /// it. Nothing is timed yet: the traveller fills the new leg in. This is
  /// "Continue the trip".
  void appendStop(CanonicalPlace place) {
    if (_stops.length < 2 || !canAddStop) return;
    final from = _stops.last.endpoint;
    _stops.add(RouteStopDraft(place: place));
    _segments.add(_newSegment(mode: defaultModeFor(from, place)));
    _reconcile();
  }

  /// Removes an intermediate stop and rejoins the two segments it separated.
  void removeStop(int index) {
    if (!isIntermediate(index)) return;
    _stops.removeAt(index).dispose();
    // Keep the segment that arrives at this stop and let it run on to the
    // next one; the traveller's departure time for it is still correct.
    final surviving = _segments[index - 1];
    final removed = _segments.removeAt(index);
    surviving.arriveAt = removed.arriveAt;
    // The arrival was the removed leg's, so the merged leg is timed by hand.
    surviving.duration = null;
    // The endpoints changed, so the id no longer identifies this leg to the
    // server; and a merged segment is not the flight the number described.
    surviving.id = null;
    surviving.mode = defaultModeFor(
      _stops[index - 1].endpoint,
      _stops[index].endpoint,
    );
    if (!surviving.mode.isFlight) surviving.flightNumber.clear();
    removed.dispose();
    _reconcile();
  }

  /// Moves an intermediate stop one position earlier or later.
  ///
  /// Only intermediate stops move: reordering an endpoint is a different
  /// journey, not a reorder.
  void moveStop(int index, {required bool earlier}) {
    if (!isIntermediate(index)) return;
    final target = earlier ? index - 1 : index + 1;
    if (!isIntermediate(target)) return;
    final stop = _stops.removeAt(index);
    _stops.insert(target, stop);
    // Every segment that touched either position now joins different places.
    final touched = {index - 1, index, target - 1, target};
    for (final position in touched) {
      if (position < 0 || position >= _segments.length) continue;
      final segment = _segments[position];
      segment.id = null;
      segment.mode = defaultModeFor(
        _stops[position].endpoint,
        _stops[position + 1].endpoint,
      );
      if (!segment.mode.isFlight) segment.flightNumber.clear();
    }
    _reconcile();
  }

  void _replacePlace(int index, CanonicalPlace place) {
    final stop = _stops[index];
    stop.place = place;
    // An airport chosen for the old city does not serve the new one.
    if (stop.airportIsStale) stop.airport = null;
    if (place.isAirport) stop.airport = null;
    for (final position in [index - 1, index]) {
      if (position < 0 || position >= _segments.length) continue;
      // The leg is no longer between the places the server stored.
      _segments[position].id = null;
    }
  }

  // -------------------------------------------------------------------------
  // Routes
  // -------------------------------------------------------------------------

  int get routePairCount {
    final stops = _stops.length;
    return stops < 2 ? 0 : stops * (stops - 1) ~/ 2;
  }

  bool get hasInternationalPair {
    for (var i = 0; i < _stops.length; i++) {
      for (var j = i + 1; j < _stops.length; j++) {
        if (_pairIsInternational(i, j)) return true;
      }
    }
    return false;
  }

  int get internationalPairCount => _pairCount(_pairIsInternational);

  /// Pairs that end at the last stop, the ones "To my final destination"
  /// leaves on.
  int get finalDestinationPairCount {
    final last = _stops.length - 1;
    return _pairCount((i, j) => j == last);
  }

  int _pairCount(bool Function(int pickup, int dropoff) test) {
    var count = 0;
    for (var i = 0; i < _stops.length; i++) {
      for (var j = i + 1; j < _stops.length; j++) {
        if (test(i, j)) count++;
      }
    }
    return count;
  }

  bool _pairIsInternational(int pickup, int dropoff) =>
      _stops[pickup].place.countryCode.toUpperCase() !=
      _stops[dropoff].place.countryCode.toUpperCase();

  /// Whether the pair between stops [pickup] and [dropoff] is carried. Pairs
  /// are indexed by position; the choice itself is held by stop identity.
  bool routeEnabled(int pickup, int dropoff) {
    if (pickup < 0 || dropoff >= _stops.length || pickup >= dropoff) {
      return false;
    }
    return !_excludedRoutes.contains((
      pickup: _stops[pickup],
      dropoff: _stops[dropoff],
    ));
  }

  int get enabledRouteCount => _pairCount(routeEnabled);

  /// Which quick answer the current set of pairs matches, if any.
  RoutePreset get routePreset {
    if (routePairCount == 0 || enabledRouteCount == routePairCount) {
      return RoutePreset.all;
    }
    final last = _stops.length - 1;
    var international = true;
    var finalDestination = true;
    for (var i = 0; i < _stops.length; i++) {
      for (var j = i + 1; j < _stops.length; j++) {
        final enabled = routeEnabled(i, j);
        if (enabled != _pairIsInternational(i, j)) international = false;
        if (enabled != (j == last)) finalDestination = false;
      }
    }
    // Two presets can select identical pairs. Keep the label the traveler chose.
    if (international &&
        finalDestination &&
        _lastRoutePreset == RoutePreset.finalDestination) {
      return RoutePreset.finalDestination;
    }
    if (international) return RoutePreset.international;
    if (finalDestination) return RoutePreset.finalDestination;
    return RoutePreset.custom;
  }

  /// Applies a preset to the pairs. Custom changes nothing: it is where the
  /// form lands when the traveller has already answered pair by pair.
  void applyRoutePreset(RoutePreset preset) {
    final last = _stops.length - 1;
    switch (preset) {
      case RoutePreset.all:
        _excludedRoutes.clear();
      case RoutePreset.international:
        if (!hasInternationalPair) return;
        _excludeWhere(
          (pickup, dropoff) => !_pairIsInternational(pickup, dropoff),
        );
      case RoutePreset.finalDestination:
        _excludeWhere((pickup, dropoff) => dropoff != last);
      case RoutePreset.custom:
        return;
    }
    _lastRoutePreset = preset;
    notifyListeners();
  }

  void _excludeWhere(bool Function(int pickup, int dropoff) excluded) {
    _excludedRoutes.clear();
    for (var i = 0; i < _stops.length; i++) {
      for (var j = i + 1; j < _stops.length; j++) {
        if (excluded(i, j)) {
          _excludedRoutes.add((pickup: _stops[i], dropoff: _stops[j]));
        }
      }
    }
  }

  /// Switches one pair on or off. The last pair on cannot be switched off:
  /// a trip that carries nothing is not a trip.
  void setRouteEnabled(int pickup, int dropoff, {required bool enabled}) {
    if (pickup < 0 || dropoff >= _stops.length || pickup >= dropoff) return;
    final pair = (pickup: _stops[pickup], dropoff: _stops[dropoff]);
    if (enabled) {
      _excludedRoutes.remove(pair);
    } else {
      if (enabledRouteCount <= 1) return;
      _excludedRoutes.add(pair);
    }
    notifyListeners();
  }

  /// Nothing is refused and any size fits.
  bool get carriesEverything =>
      refusedCategories.isEmpty &&
      !categoryExceptions.containsValue(false) &&
      maxParcelSize == ParcelSizeLimit.any;

  void setMaxParcelSize(ParcelSizeLimit size) {
    maxParcelSize = size;
    notifyListeners();
  }

  /// What the server stores: positions on the current route, sorted.
  List<Map<String, int>> get excludedRoutesWire => [
    for (var i = 0; i < _stops.length; i++)
      for (var j = i + 1; j < _stops.length; j++)
        if (!routeEnabled(i, j)) {'pickup': i, 'dropoff': j},
  ];

  /// Keeps the route choices consistent after the stops changed: pairs that
  /// named a removed stop disappear, a two-stop trip has nothing to exclude,
  /// and at least one pair is always left on.
  void _pruneRouteChoices() {
    _excludedRoutes.removeWhere(
      (pair) =>
          !_stops.contains(pair.pickup) ||
          !_stops.contains(pair.dropoff) ||
          _stops.indexOf(pair.pickup) >= _stops.indexOf(pair.dropoff),
    );
    if (_stops.length <= 2) {
      _excludedRoutes.clear();
    } else if (enabledRouteCount == 0) {
      _excludedRoutes.remove((pickup: _stops[0], dropoff: _stops[1]));
    }
  }

  // -------------------------------------------------------------------------
  // Segments
  // -------------------------------------------------------------------------

  void setSegmentMode(int index, LegMode mode) {
    if (index < 0 || index >= _segments.length) return;
    if (!modesFor(index).contains(mode)) return;
    _segments[index].mode = mode;
    // A road or sea leg must arrive with an empty flight number, so the field
    // is cleared rather than merely hidden.
    if (!mode.isFlight) _segments[index].flightNumber.clear();
    _reconcile();
  }

  void setSegmentDeparture(int index, DateTime value) {
    if (index < 0 || index >= _segments.length) return;
    final segment = _segments[index];
    segment.departAt = value;
    _recordTransfer(index);
    final duration = segment.duration;
    if (duration != null) segment.arriveAt = value.add(duration);
    notifyListeners();
  }

  /// Sets the arrival by hand, so the leg leaves duration mode.
  void setSegmentArrival(int index, DateTime? value) {
    if (index < 0 || index >= _segments.length) return;
    _segments[index]
      ..arriveAt = value
      ..duration = null;
    notifyListeners();
  }

  /// Makes leg [index] last [value], the arrival following the departure.
  void setSegmentDuration(int index, Duration value) {
    if (index < 0 || index >= _segments.length) return;
    final segment = _segments[index];
    segment.duration = value;
    final departAt = segment.departAt;
    if (departAt != null) segment.arriveAt = departAt.add(value);
    notifyListeners();
  }

  /// Sets leg [index] to leave [value] after the previous leg arrives. This is
  /// the transfer chip.
  void setSegmentTransfer(int index, Duration value) {
    if (index <= 0 || index >= _segments.length) return;
    final previousArrive = _segments[index - 1].arriveAt;
    if (previousArrive == null) return;
    final segment = _segments[index];
    final departAt = previousArrive.add(value);
    segment
      ..departAt = departAt
      ..transfer = value;
    final duration = segment.duration;
    if (duration != null) segment.arriveAt = departAt.add(duration);
    notifyListeners();
  }

  /// Whether leg [index] is timed to leave before the leg before it lands.
  bool departsBeforePreviousArrival(int index) {
    if (index <= 0 || index >= _segments.length) return false;
    final previousArrive = _segments[index - 1].arriveAt;
    final departAt = _segments[index].departAt;
    return previousArrive != null &&
        departAt != null &&
        departAt.isBefore(previousArrive);
  }

  /// Moves the legs that now overlap, from [index] on, and returns how many
  /// moved. Each keeps its length and its transfer; the walk stops at the
  /// first later leg that no longer overlaps, because none after it can.
  int rescheduleFrom(int index) {
    if (index <= 0 || index >= _segments.length) return 0;
    var moved = 0;
    for (var j = index; j < _segments.length; j++) {
      final previousArrive = _segments[j - 1].arriveAt;
      if (previousArrive == null) break;
      if (j != index && !departsBeforePreviousArrival(j)) break;
      final segment = _segments[j];
      final length = _segmentLength(j);
      final departAt = previousArrive.add(segment.transfer ?? Duration.zero);
      segment.departAt = departAt;
      if (length != null) segment.arriveAt = departAt.add(length);
      moved++;
    }
    if (moved > 0) notifyListeners();
    return moved;
  }

  /// How long leg [index] lasts: the chosen duration in duration mode, else a
  /// positive manual arrival minus departure.
  Duration? _segmentLength(int index) {
    final segment = _segments[index];
    final duration = segment.duration;
    if (duration != null) return duration;
    final departAt = segment.departAt;
    final arriveAt = segment.arriveAt;
    if (departAt == null || arriveAt == null) return null;
    final length = arriveAt.difference(departAt);
    return length > Duration.zero ? length : null;
  }

  /// Records the gap to the previous leg whenever this departure is set, but
  /// never overwrites it with a negative one: that gap is a conflict, not a
  /// transfer the traveller chose.
  void _recordTransfer(int index) {
    if (index <= 0) return;
    final previousArrive = _segments[index - 1].arriveAt;
    final departAt = _segments[index].departAt;
    if (previousArrive == null || departAt == null) return;
    final gap = departAt.difference(previousArrive);
    if (!gap.isNegative) _segments[index].transfer = gap;
  }

  /// The modes segment [index] may legally declare.
  ///
  /// A sea leg the traveller already has stays in the set even if the ferry
  /// lines no longer offer it, so the chooser keeps showing what is selected
  /// and the reason is shown on the leg ([seaProblemFor]) rather than the leg
  /// quietly turning into something else.
  Set<LegMode> modesFor(int index) {
    if (index < 0 || index >= _segments.length) return {LegMode.drive};
    final modes = availableModes(
      _stops[index].place,
      _stops[index + 1].place,
      crossings: _crossings,
    );
    if (_segments[index].mode.isSea) modes.add(LegMode.sea);
    return modes;
  }

  /// True when this segment can only be a flight — two countries with no
  /// shared road network, and no ferry line on offer.
  bool segmentMustFly(int index) => modesFor(index).length == 1;

  /// Re-derives everything that follows from the stops, and tells listeners.
  ///
  /// Called after every structural change so a mode can never survive a stop
  /// edit that made it impossible.
  void _reconcile() {
    _serverRefusals.clear();
    _pruneRouteChoices();
    for (var i = 0; i < _segments.length; i++) {
      final segment = _segments[i];
      final allowed = segment.mode.isSea ? _modesWithoutSwitch(i) : modesFor(i);
      if (!allowed.contains(segment.mode)) {
        segment.mode = allowed.first;
        if (!segment.mode.isFlight) segment.flightNumber.clear();
        segment.id = null;
      }
    }
    // A choice made for a flight means nothing before a drive.
    for (var i = 0; i < _stops.length; i++) {
      if (!quickHoursFor(i).contains(_stops[i].windowHours)) {
        _stops[i].windowHours = null;
      }
    }
    notifyListeners();
  }

  /// For a segment that is already a sea leg: the modes it may keep after a
  /// structural edit. Sea survives unless the edit made it structurally
  /// impossible (an airport stop, or a pair no line has ever joined). A switch
  /// that is merely off does not demote it; that is shown on the leg instead.
  Set<LegMode> _modesWithoutSwitch(int index) {
    final modes = availableModes(
      _stops[index].place,
      _stops[index + 1].place,
      crossings: _crossings,
    );
    final from = _stops[index].place;
    final to = _stops[index + 1].place;
    final possible =
        !from.isAirport &&
        !to.isAirport &&
        (_crossings == null ||
            _crossings!.hasLine(
              from.matchingLocalityId,
              to.matchingLocalityId,
            ));
    if (possible) modes.add(LegMode.sea);
    return modes;
  }

  /// Fired by the editor when a text field changes, so previews and the
  /// submit button track what has been typed.
  void touch() => notifyListeners();

  // -------------------------------------------------------------------------
  // Validation
  // -------------------------------------------------------------------------

  SegmentIssues issuesFor(
    int index,
    RouteCopy copy, {
    DateTime? now,
    String? pastDepartureError,
  }) {
    final segment = _segments[index];
    final previous = index == 0 ? null : _segments[index - 1];

    String? depart;
    final departAt = segment.departAt;
    if (departAt == null) {
      depart = copy.departRequired;
    } else if (now != null && !departAt.isAfter(now)) {
      depart = pastDepartureError ?? copy.departRequired;
    } else if (previous != null) {
      final previousDepart = previous.departAt;
      final previousArrive = previous.arriveAt;
      if (previousDepart != null && !departAt.isAfter(previousDepart)) {
        depart = copy.departNotAfterPrevious;
      } else if (previousArrive != null && departAt.isBefore(previousArrive)) {
        depart = copy.departBeforePreviousArrival;
      }
    }

    // Required since J7B. Matching delivers a parcel at the end of a leg only
    // if it knows when that leg arrives — the arrival is what the sender's
    // deadline is checked against — so a leg without one published a trip no
    // request could ever match. The server refuses it too.
    final arriveAt = segment.arriveAt;
    final String? arrive;
    if (arriveAt == null) {
      arrive = copy.arriveRequired;
    } else if (departAt != null && !arriveAt.isAfter(departAt)) {
      arrive = copy.arriveBeforeDepart;
    } else {
      arrive = null;
    }

    // A leg's own capacity is only what is sent in per-leg mode; otherwise
    // the shared field answers for every leg and this one reports nothing.
    final capacity = perLegCapacity
        ? _capacityIssue(segment.capacity.text, copy)
        : null;

    final flightNumber =
        segment.mode.isFlight && segment.flightNumber.text.trim().isEmpty
        ? copy.required
        : null;

    final parcels = perLegCapacity
        ? _optionalWholeNumber(
            segment.parcels.text,
            max: maxJourneyLegParcels,
            message: copy.parcelsInvalid,
          )
        : null;

    final needsAirports =
        segment.mode.isFlight &&
        (!_stops[index].resolvesToAirport ||
            !_stops[index + 1].resolvesToAirport);

    final from = _stops[index].matchingLocalityId;
    final to = _stops[index + 1].matchingLocalityId;
    // A stop the catalogue cannot resolve is not silently treated as its own
    // match, so an unresolvable pair reads as "not a leg" rather than as one.
    final sameStop = from == null || to == null || from == to;

    return (
      depart: depart,
      arrive: arrive,
      capacity: capacity,
      flightNumber: flightNumber,
      parcels: parcels,
      sea: seaProblemFor(index),
      needsAirports: needsAirports,
      stopsAreTheSamePlace: sameStop,
    );
  }

  /// Whether one step of the form is complete.
  ///
  /// The form is answered step by step, so a screen asks about the step it is
  /// showing rather than about everything at once. [now] is the clock the
  /// "departure is still in the future" rule reads; [validateFutureDepartures]
  /// asks for that rule even without a fixed clock, which is what creating a
  /// journey wants and editing an old one must not.
  bool stepIsValid(
    JourneyFormStep step,
    RouteCopy copy, {
    DateTime? now,
    bool validateFutureDepartures = false,
  }) {
    final clock = validateFutureDepartures || now != null
        ? (now ?? DateTime.now())
        : null;
    switch (step) {
      case JourneyFormStep.route:
        if (!hasBothEnds) return false;
        if (_segments.isEmpty || _segments.length > maxJourneyLegs) {
          return false;
        }
        for (var i = 0; i < _segments.length; i++) {
          if (issuesFor(i, copy).stopsAreTheSamePlace) return false;
        }
        return true;
      case JourneyFormStep.legs:
        for (var i = 0; i < _segments.length; i++) {
          final issues = issuesFor(i, copy, now: clock);
          if (issues.depart != null ||
              issues.arrive != null ||
              issues.flightNumber != null ||
              issues.sea != null ||
              issues.needsAirports) {
            return false;
          }
        }
        return true;
      case JourneyFormStep.kinds:
        // Nothing on this page can be wrong: it answers what the traveller
        // will take, and carrying everything is a valid answer.
        return true;
      case JourneyFormStep.space:
        if (!perLegCapacity) {
          final shared = sharedCapacityIssues(copy);
          return shared.capacity == null && shared.parcels == null;
        }
        for (var i = 0; i < _segments.length; i++) {
          final issues = issuesFor(i, copy);
          if (issues.capacity != null || issues.parcels != null) return false;
        }
        return true;
      case JourneyFormStep.pickup:
        for (var i = 0; i < _stops.length; i++) {
          if (stopIssuesFor(i, copy).window != null) return false;
        }
        return true;
      case JourneyFormStep.review:
        // What the review shows has already been asked on its own step.
        return true;
    }
  }

  bool isValid(RouteCopy copy, {DateTime? now}) {
    for (final step in JourneyFormStep.values) {
      if (!stepIsValid(step, copy, now: now)) return false;
    }
    return true;
  }

  /// The shared capacity and parcel limit, checked by the same rules as a
  /// leg's own: the server accepts 0.01–20,000.00 kg with at most two decimal
  /// places, and an optional whole-number parcel count in `1..10000`.
  ({String? capacity, String? parcels}) sharedCapacityIssues(RouteCopy copy) =>
      (
        capacity: _capacityIssue(sharedCapacity.text, copy),
        parcels: _optionalWholeNumber(
          sharedParcels.text,
          max: maxJourneyLegParcels,
          message: copy.parcelsInvalid,
        ),
      );

  /// Null for a weight the server will take, else [RouteCopy.capacityInvalid].
  ///
  /// Check the typed precision too: rounding 0.005 on-device would make a
  /// value appear valid that the authoritative DecimalField rejects.
  static String? _capacityIssue(String raw, RouteCopy copy) {
    final text = raw.trim();
    final value = parseDecimalInput(text);
    return (value == null ||
            !RegExp(r'^\d+(?:[.,]\d{1,2})?$').hasMatch(text) ||
            !value.isFinite ||
            value < 0.01 ||
            value > maxJourneyLegCapacityKg)
        ? copy.capacityInvalid
        : null;
  }

  /// Null for empty (not limited) or a whole number in `1..max`.
  static String? _optionalWholeNumber(
    String raw, {
    required int max,
    required String message,
  }) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final value = RegExp(r'^\d{1,9}$').hasMatch(text) ? int.parse(text) : null;
    return value == null || value < 1 || value > max ? message : null;
  }

  /// The window a handover at stop [stopIndex] really means, or null when it
  /// has none yet: the quick choice computed from this stop's own leg times,
  /// or the absolute start and end the traveller picked.
  ///
  /// Quick choices are relative on purpose: a departure moved later moves its
  /// window with it. A choice whose times are not known yet simply has no
  /// window; it is not an error by itself.
  ({DateTime start, DateTime end})? effectiveWindow(int stopIndex) {
    if (stopIndex < 0 || stopIndex >= _stops.length) return null;
    final stop = _stops[stopIndex];
    final hours = stop.windowHours;
    if (hours != null) return _quickWindow(stopIndex, hours);
    final start = stop.windowStart;
    final end = stop.windowEnd;
    return start == null || end == null ? null : (start: start, end: end);
  }

  /// The hour before a flight that no window reaches into: the traveller is
  /// at the gate by then.
  static const flightGate = Duration(hours: 1);

  bool _fliesFrom(int stopIndex) =>
      stopIndex < _segments.length && _segments[stopIndex].mode.isFlight;

  /// The quick choices of stop [stopIndex], in hours.
  List<int> quickHoursFor(int stopIndex) =>
      _fliesFrom(stopIndex) ? const [2, 3] : const [1, 2];

  /// The window [hours] means at stop [stopIndex]: from that long before
  /// leaving it (clamped to the arrival at an intermediate stop) until it
  /// leaves, or until [flightGate] before a flight; or after arriving at the
  /// last one. Null while the times it reads are not known.
  ({DateTime start, DateTime end})? _quickWindow(int stopIndex, int hours) {
    final arrives = stopIndex > 0 ? _segments[stopIndex - 1].arriveAt : null;
    if (stopIndex < _segments.length) {
      final leaves = _segments[stopIndex].departAt;
      if (leaves == null) return null;
      var start = leaves.subtract(Duration(hours: hours));
      if (arrives != null && start.isBefore(arrives)) start = arrives;
      final end = _fliesFrom(stopIndex) ? leaves.subtract(flightGate) : leaves;
      // A connection too short for the gate hour keeps the whole stop.
      return (start: start, end: end.isAfter(start) ? end : leaves);
    }
    if (arrives == null) return null;
    return (start: arrives, end: arrives.add(Duration(hours: hours)));
  }

  /// The quick choice a stored window at [stopIndex] is, when it is exactly
  /// one: what reopening a journey needs to keep a relative choice relative.
  int? _matchingQuickWindow(int stopIndex, DateTime start, DateTime end) {
    for (final hours in quickHoursFor(stopIndex)) {
      final quick = _quickWindow(stopIndex, hours);
      if (quick != null &&
          quick.start.isAtSameMomentAs(start) &&
          quick.end.isAtSameMomentAs(end)) {
        return hours;
      }
    }
    return null;
  }

  /// The handover options of stop [index], checked the way the server does: a
  /// window needs both ends, ends after it starts, and sits between arriving
  /// at this stop and leaving it. A quick choice is only checked against the
  /// times it sits between — where it lands is what was chosen.
  StopIssues stopIssuesFor(int index, RouteCopy copy) {
    final stop = _stops[index];
    if (stop.windowHours != null) {
      final window = effectiveWindow(index);
      if (window == null) return (window: null);
      return (window: _windowInside(index, window.start, window.end, copy));
    }
    final start = stop.windowStart;
    final end = stop.windowEnd;
    if (start == null && end == null) return (window: null);
    if (start == null || end == null) return (window: copy.windowIncomplete);
    if (!end.isAfter(start)) return (window: copy.windowOrder);
    return (window: _windowInside(index, start, end, copy));
  }

  String? _windowInside(
    int index,
    DateTime start,
    DateTime end,
    RouteCopy copy,
  ) {
    final arrives = index > 0 ? _segments[index - 1].arriveAt : null;
    final leaves = index < _segments.length ? _segments[index].departAt : null;
    if ((arrives != null && start.isBefore(arrives)) ||
        (leaves != null && end.isAfter(leaves))) {
      return copy.windowOutside;
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Stop options
  // -------------------------------------------------------------------------

  /// A quick handover window at stop [index], one of its [quickHoursFor].
  void setStopWindowHours(int index, int hours) {
    if (index < 0 || index >= _stops.length) return;
    if (!quickHoursFor(index).contains(hours)) return;
    final stop = _stops[index];
    stop.windowHours = hours;
    // The two kinds are alternatives, never both.
    stop.windowStart = null;
    stop.windowEnd = null;
    notifyListeners();
  }

  /// Picks the window's own start and/or end. Either end may be given alone
  /// while the traveller fills the other; the form asks for both before it
  /// lets the step go.
  void setStopWindowCustom(int index, {DateTime? start, DateTime? end}) {
    if (index < 0 || index >= _stops.length) return;
    final stop = _stops[index];
    stop.windowHours = null;
    if (start != null) stop.windowStart = start;
    if (end != null) stop.windowEnd = end;
    notifyListeners();
  }

  /// No stop has a handover window, not even a half-typed one.
  bool get hasNoWindow => _stops.every(
    (stop) =>
        stop.windowHours == null &&
        stop.windowStart == null &&
        stop.windowEnd == null,
  );

  /// Removes the handover window entirely, quick or absolute. This is the
  /// clear the traveller had no way to reach.
  void clearStopWindow(int index) {
    if (index < 0 || index >= _stops.length) return;
    final stop = _stops[index];
    stop.windowHours = null;
    stop.windowStart = null;
    stop.windowEnd = null;
    notifyListeners();
  }

  /// Switches one server root category on or off. [available] holds the
  /// active root keys the server offered: the last one still on stays on, and
  /// a saved key outside that list neither locks it nor is counted.
  void setCarries(
    String category, {
    required bool carries,
    required Iterable<String> available,
  }) {
    if (carries) {
      refusedCategories.remove(category);
    } else {
      final active = available.toList(growable: false);
      // Declining everything is not a journey: the last one stays on.
      if (active.isNotEmpty &&
          active.contains(category) &&
          active.every(
            (key) => key == category || refusedCategories.contains(key),
          )) {
        return;
      }
      refusedCategories.add(category);
    }
    notifyListeners();
  }

  /// Whether [node] — [root] itself or one of its children — is carried. A
  /// child's exception overrides the root default.
  bool carriesNode(ParcelCategory root, ParcelCategory node) {
    if (node.key == root.key) return !refusedCategories.contains(root.key);
    return categoryExceptions[node.key] ??
        !refusedCategories.contains(root.key);
  }

  /// How many selectable nodes are carried across [roots]: the root itself
  /// when it is selectable, plus its selectable children.
  int acceptedCount(Iterable<ParcelCategory> roots) {
    var count = 0;
    for (final root in roots) {
      if (root.selectable && carriesNode(root, root)) count++;
      for (final child in root.children) {
        if (child.selectable && carriesNode(root, child)) count++;
      }
    }
    return count;
  }

  /// Carries or declines the whole group and clears its child exceptions.
  /// Declining the last accepted selectable is refused.
  void setCarryGroup(
    ParcelCategory root,
    bool carries,
    List<ParcelCategory> roots,
  ) {
    if (!carries &&
        acceptedCount(roots.where((other) => other.key != root.key)) == 0) {
      return;
    }
    if (carries) {
      refusedCategories.remove(root.key);
    } else {
      refusedCategories.add(root.key);
    }
    for (final child in root.children) {
      categoryExceptions.remove(child.key);
    }
    notifyListeners();
  }

  /// Switches one node on or off. Toggling [root] itself preserves every
  /// child's current choice through child exceptions; any other node is one
  /// child, recorded as an exception while it differs from the root default.
  /// Declining the last accepted selectable is refused.
  void setCarryNode(
    ParcelCategory root,
    ParcelCategory node,
    bool carries,
    List<ParcelCategory> roots,
  ) {
    if (node.key == root.key) {
      final rootCarried = !refusedCategories.contains(root.key);
      if (rootCarried == carries) return;
      if (!carries && root.selectable && acceptedCount(roots) <= 1) return;
      final childrenKept = {
        for (final child in root.children) child.key: carriesNode(root, child),
      };
      if (carries) {
        refusedCategories.remove(root.key);
      } else {
        refusedCategories.add(root.key);
      }
      for (final entry in childrenKept.entries) {
        if (entry.value == carries) {
          categoryExceptions.remove(entry.key);
        } else {
          categoryExceptions[entry.key] = entry.value;
        }
      }
      notifyListeners();
      return;
    }
    final current = carriesNode(root, node);
    if (current == carries) return;
    if (!carries && node.selectable && acceptedCount(roots) <= 1) return;
    if (carries == !refusedCategories.contains(root.key)) {
      categoryExceptions.remove(node.key);
    } else {
      categoryExceptions[node.key] = carries;
    }
    notifyListeners();
  }

  /// Drops refused keys the active catalogue no longer offers, so a retired
  /// category cannot trip the server's root check on save. Only a successful,
  /// non-empty catalogue is passed here: a failed read never clears a saved
  /// refusal. When the listener also passes the active child keys, retired
  /// child exceptions are dropped too.
  void syncActiveCategories(
    Iterable<String> activeRootKeys, {
    Iterable<String>? activeChildKeys,
  }) {
    final active = activeRootKeys.toSet();
    if (active.isEmpty) return;
    final children = activeChildKeys?.toSet();
    final before = refusedCategories.length;
    final beforeExceptions = categoryExceptions.length;
    refusedCategories.removeWhere((key) => !active.contains(key));
    if (children != null) {
      categoryExceptions.removeWhere((key, _) => !children.contains(key));
    }
    if (refusedCategories.length != before ||
        categoryExceptions.length != beforeExceptions) {
      notifyListeners();
    }
  }

  void setAcceptsFragile(bool value) {
    acceptsFragile = value;
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // The wire
  // -------------------------------------------------------------------------

  List<JourneyLegDraft> toLegDrafts() => [
    for (var i = 0; i < _segments.length; i++)
      JourneyLegDraft(
        id: _segments[i].id,
        position: i,
        mode: _segments[i].wireMode,
        originPlaceId: _legEndpoint(i, i).id,
        destinationPlaceId: _legEndpoint(i + 1, i).id,
        departAt: _segments[i].departAt!,
        arriveAt: _segments[i].arriveAt,
        // The server stores a capacity on every leg. One entry answers for
        // all of them unless the traveller said the legs differ.
        capacityKg: perLegCapacity
            ? parseDecimalInput(_segments[i].capacity.text)!
            : parseDecimalInput(sharedCapacity.text)!,
        capacityParcels: perLegCapacity
            ? int.tryParse(_segments[i].parcels.text.trim())
            : int.tryParse(sharedParcels.text.trim()),
        flightNumber: _segments[i].mode.isFlight
            ? _segments[i].flightNumber.text.trim()
            : '',
      ),
  ];

  /// The stops that carry a window or a note. A stop with neither is the
  /// default and is not sent, and a quick choice whose times are not known
  /// yet has no window to send.
  List<JourneyStopDraft> toStopDrafts() {
    final drafts = <JourneyStopDraft>[];
    for (var i = 0; i < _stops.length; i++) {
      final window = effectiveWindow(i);
      final note = _stops[i].note.text.trim();
      if (window == null && note.isEmpty) continue;
      drafts.add(
        JourneyStopDraft(
          position: i,
          handoverNote: note,
          windowStart: window?.start,
          windowEnd: window?.end,
        ),
      );
    }
    return drafts;
  }

  /// Wire values of the categories this traveller will not take, sorted so the
  /// payload does not depend on the order the switches were tapped.
  List<String> get refusedCategoryWire => [...refusedCategories]..sort();

  /// The place stop [stopIndex] sends for segment [segmentIndex]. A ferry
  /// joins cities, so it never takes the airport a stop was reached by on its
  /// other side.
  CanonicalPlace _legEndpoint(int stopIndex, int segmentIndex) =>
      _segments[segmentIndex].mode.isSea
      ? _stops[stopIndex].place
      : _stops[stopIndex].endpoint;

  /// A journey endpoint: what the traveller named, not the airport they fly
  /// from, unless that airport serves another city. The server requires the
  /// journey's endpoints to match its first and last legs, so the airport then
  /// stands for itself, as it does when a saved journey is reopened.
  int _journeyEndpointId(int stopIndex, int segmentIndex) {
    final named = _stops[stopIndex].place;
    final sent = _legEndpoint(stopIndex, segmentIndex);
    final locality = named.matchingLocalityId;
    return locality != null && locality == sent.matchingLocalityId
        ? named.id
        : sent.id;
  }

  int get startPlaceId => _journeyEndpointId(0, 0);
  int get destinationPlaceId =>
      _journeyEndpointId(_stops.length - 1, _segments.length - 1);
}

/// The localised strings validation needs, passed in so the model stays
/// widget-free and directly testable.
typedef RouteCopy = ({
  String departRequired,
  String departNotAfterPrevious,
  String departBeforePreviousArrival,
  String arriveRequired,
  String arriveBeforeDepart,
  String capacityInvalid,
  String parcelsInvalid,
  String windowIncomplete,
  String windowOrder,
  String windowOutside,
  String required,
});

/// Formats a segment's supporting detail for the route preview.
String? segmentDetailLabel(
  Locale locale,
  RouteSegmentDraft segment, {
  required String departsLabel,
}) {
  final parts = <String>[
    if (segment.mode.isFlight && segment.flightNumber.text.trim().isNotEmpty)
      segment.flightNumber.text.trim(),
    if (segment.departAt != null)
      '$departsLabel ${LocaleFormats.dateTime(locale, segment.departAt!)}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
