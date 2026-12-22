/// The route motif.
///
/// A journey is an ordered line with nodes on it: Paris → Algiers by air,
/// Algiers → Jijel by road. That line is this product, so it is the one
/// graphic device the design commits to, and it appears wherever a route does
/// — the journey builder, a leg list, a match card, a delivery's progress.
///
/// It is laid out **vertically** on purpose. A vertical run of nodes reads at
/// a glance on a phone, survives long Arabic and French place names without
/// truncating, and needs no horizontal scrolling. It also mirrors correctly
/// for free: only the leading edge moves in RTL, and the sequence still reads
/// top to bottom in every language.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import 'status.dart';
import 'trip.dart';

/// What the traveler reported about a step at this stop: a confirmation, an
/// estimate, a step that is due, or one that was never reported.
@immutable
class RouteStopNote {
  const RouteStopNote({
    required this.text,
    required this.icon,
    this.secondary,
    this.tone = StatusTone.neutral,
  });

  final String text;
  final String? secondary;
  final StatusTone tone;
  final IconData icon;
}

/// One stop on the line.
@immutable
class RouteStop {
  const RouteStop({
    required this.label,
    this.detail,
    this.timeLabel,
    this.notes = const [],
    this.isReached = false,
    this.isCurrent = false,
  });

  /// The place. Coarse or exact depending on what the API released — this
  /// widget renders what it is handed and makes no privacy decision of its
  /// own.
  final String label;

  /// A secondary line: an airport name, a meeting point, a note.
  final String? detail;

  /// Formatted departure or arrival.
  final String? timeLabel;

  /// What happened at this stop, one line per step. Read as one sentence each.
  final List<RouteStopNote> notes;

  final bool isReached;
  final bool isCurrent;
}

/// The connector between two stops: how you get from one to the next.
@immutable
class RouteSegment {
  const RouteSegment({
    required this.mode,
    required this.modeLabel,
    this.detail,
    this.capacityLabel,
    this.tone,
    this.isTraversed = false,
  });

  final TransportMode mode;
  final String modeLabel;

  /// Flight number, distance, duration — whatever the API gave for this leg.
  final String? detail;

  /// Remaining capacity on this leg, when the viewer is entitled to see it.
  final String? capacityLabel;

  /// Colours the connector when the leg carries a state of its own, such as a
  /// flight whose proof was rejected.
  final StatusTone? tone;

  final bool isTraversed;
}

/// The full vertical route.
///
/// [stops] must be exactly one longer than [segments]: N stops are joined by
/// N-1 connectors. An inconsistent pair renders what it can rather than
/// throwing, because a malformed journey should cost the user that card, not
/// the screen.
class RouteLine extends StatelessWidget {
  const RouteLine({
    required this.stops,
    required this.segments,
    this.compactSegments = false,
    this.trailing,
    super.key,
  });

  final List<RouteStop> stops;
  final List<RouteSegment> segments;

  /// Shrinks the connectors for a dense list card.
  final bool compactSegments;

  /// Rendered against each stop — a menu, an edit affordance.
  final Widget? Function(int stopIndex)? trailing;

  @override
  Widget build(BuildContext context) {
    if (stops.isEmpty) return const SizedBox.shrink();

    final children = <Widget>[];
    for (var i = 0; i < stops.length; i++) {
      children.add(
        _StopRow(
          stop: stops[i],
          isFirst: i == 0,
          isLast: i == stops.length - 1,
          trailing: trailing?.call(i),
        ),
      );
      if (i < segments.length && i < stops.length - 1) {
        children.add(
          _SegmentRow(segment: segments[i], compact: compactSegments),
        );
      }
    }

    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

const double _railWidth = 26;
const double _nodeSize = 12;

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.isFirst,
    required this.isLast,
    this.trailing,
  });

  final RouteStop stop;
  final bool isFirst;
  final bool isLast;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final nodeColour = stop.isCurrent
        ? c.attention
        : (stop.isReached ? c.success : c.textTertiary);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _railWidth,
            child: Column(
              children: [
                // Half-height rail above, so the node sits on a continuous
                // line rather than floating between two stubs.
                SizedBox(
                  height: 7,
                  child: isFirst
                      ? null
                      : Center(child: _Rail(colour: c.hairlineStrong)),
                ),
                _Node(colour: nodeColour, isCurrent: stop.isCurrent),
                Expanded(
                  child: isLast
                      ? const SizedBox.shrink()
                      : Center(child: _Rail(colour: c.hairlineStrong)),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stop.label,
                    style: text.titleSmall?.copyWith(
                      color: stop.isCurrent ? c.textPrimary : null,
                    ),
                  ),
                  if (stop.detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Text(
                        stop.detail!,
                        style: text.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ),
                  if (stop.timeLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Text(stop.timeLabel!, style: text.titleMedium),
                    ),
                  for (final note in stop.notes)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: RouteNoteLine(note: note),
                    ),
                ],
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// One note line, with its icon and tone. Shared with the lifecycle timeline
/// so a reported step reads the same wherever it appears.
class RouteNoteLine extends StatelessWidget {
  const RouteNoteLine({required this.note, super.key});

  final RouteStopNote note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final style = StatusStyle.of(context, note.tone);
    final spoken = note.secondary == null
        ? note.text
        : '${note.text}. ${note.secondary}';

    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Icon(
              note.icon,
              size: AppIconSize.small,
              color: style.accent,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note.text,
                  style: text.bodySmall?.copyWith(
                    color: style.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (note.secondary != null)
                  Text(
                    note.secondary!,
                    style: text.labelSmall?.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentRow extends StatelessWidget {
  const _SegmentRow({required this.segment, required this.compact});

  final RouteSegment segment;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final accent = segment.tone != null
        ? StatusStyle.of(context, segment.tone!).accent
        : switch (segment.mode) {
            TransportMode.flight => c.modeFlight,
            TransportMode.drive => c.modeDrive,
            TransportMode.sea => c.modeSea,
            TransportMode.unknown => c.textTertiary,
          };

    final details = <String>[
      segment.modeLabel,
      if (segment.detail != null) segment.detail!,
      if (segment.capacityLabel != null) segment.capacityLabel!,
    ];

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _railWidth,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: Center(child: _Rail(colour: c.hairlineStrong)),
                ),
                // The mode badge breaks the rail rather than sitting beside
                // it, so the eye reads "this is how you cross this gap".
                Container(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                  color: c.surface,
                  child: Icon(
                    segment.mode.icon,
                    size: AppIconSize.small,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: compact ? AppSpace.sm : AppSpace.md,
              ),
              child: Text(
                details.join(' · '),
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.colour});

  final Color colour;

  @override
  Widget build(BuildContext context) =>
      Container(width: 1.5, color: colour, height: double.infinity);
}

class _Node extends StatelessWidget {
  const _Node({required this.colour, required this.isCurrent});

  final Color colour;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: _nodeSize,
      height: _nodeSize,
      decoration: BoxDecoration(
        color: isCurrent ? colour : c.surface,
        shape: BoxShape.circle,
        border: Border.all(color: colour, width: 2),
      ),
    );
  }
}

/// The one-line form, for list cards where the full line would be too much.
///
/// The arrow is a directional glyph, so it points the way the text runs —
/// mirroring in Arabic instead of pointing back at the origin.
class RouteSummary extends StatelessWidget {
  const RouteSummary({
    required this.from,
    required this.to,
    this.fromCountry,
    this.toCountry,
    this.mode,
    this.style,
    super.key,
  });

  final String from;
  final String to;
  final String? fromCountry;
  final String? toCountry;
  final TransportMode? mode;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final effective = style ?? Theme.of(context).textTheme.titleSmall;

    final locale = Localizations.localeOf(context);
    final semanticLabel = routeSemanticLabel(
      stops: [
        InlineRouteStop(label: from),
        InlineRouteStop(label: to),
      ],
      locale: locale,
    );

    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      // Two long names, or large text, take a line each instead of being cut
      // in half beside each other.
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mode != null) ...[
                Icon(
                  mode!.icon,
                  size: AppIconSize.small,
                  color: c.textTertiary,
                ),
                const SizedBox(width: AppSpace.sm),
              ],
              Flexible(
                child: PlaceName(
                  label: from,
                  countryCode: fromCountry,
                  style: effective,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: AppIconSize.small,
                  color: c.textTertiary,
                ),
              ),
            ],
          ),
          PlaceName(label: to, countryCode: toCountry, style: effective),
        ],
      ),
    );
  }
}

/// A single stop for an [InlineRoute].
@immutable
class InlineRouteStop {
  const InlineRouteStop({
    required this.label,
    this.airportIata,
    this.countryCode,
  });

  final String label;
  final String? airportIata;

  /// Draws the flag before the name. A stop without one shows its name alone.
  final String? countryCode;

  String get displayText => airportIata != null && airportIata!.isNotEmpty
      ? '$label · $airportIata'
      : label;
}

/// Localized screen-reader route summary connecting ordered stops.
///
/// EN: "Paris to Algiers"
/// FR: "Paris vers Alger"
/// AR: "الجزائر إلى باريس"
String routeSemanticLabel({
  required List<InlineRouteStop> stops,
  required Locale locale,
  bool continuesBefore = false,
  bool continuesAfter = false,
}) {
  if (stops.isEmpty) return '';
  final connector = switch (locale.languageCode) {
    'fr' => ' vers ',
    'ar' => ' إلى ',
    _ => ' to ',
  };
  final buffer = StringBuffer();
  if (continuesBefore) {
    buffer.write('…$connector');
  }
  buffer.write(stops.map((s) => s.displayText).join(connector));
  if (continuesAfter) {
    buffer.write('$connector…');
  }
  return buffer.toString();
}

/// A compact, horizontal route representation for list cards and summaries.
///
/// Visualizes ordered stops: `Jijel → Algiers → Paris` or with airport IATA
/// `Paris · CDG → Algiers · ALG → Jijel`.
///
/// Respects strict semantic travel order in both LTR and RTL:
/// In LTR: Stop 0 is left, arrow points right (→), next stop to the right.
/// In RTL: Stop 0 is right, arrow points left (←), next stop to the left.
/// Reading in the native direction (LTR: left-to-right; RTL: right-to-left),
/// the traveller starts at Stop 0, passes intermediate stops, and reaches
/// destination Stop N.
///
/// [continuesBefore] indicates the journey starts before Stop 0 (`… →`).
/// [continuesAfter] indicates the journey continues beyond Stop N (`→ …`).
class InlineRoute extends StatelessWidget {
  const InlineRoute({
    required this.stops,
    this.continuesBefore = false,
    this.continuesAfter = false,
    this.style,
    this.arrowColor,
    this.wrap = true,
    super.key,
  });

  final List<InlineRouteStop> stops;
  final bool continuesBefore;
  final bool continuesAfter;
  final TextStyle? style;
  final Color? arrowColor;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    if (stops.isEmpty) return const SizedBox.shrink();

    final c = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final effectiveStyle =
        style ??
        textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        );
    final effectiveArrowColor = arrowColor ?? c.textTertiary;
    // `matchTextDirection` is true on this glyph, so Flutter mirrors it under
    // an RTL Directionality and it already points the way the text runs.
    // Choosing `arrow_back` here would mirror a second time and send the eye
    // back to the origin — which is exactly what Arabic shipped with.
    const arrowIcon = Icons.arrow_forward_rounded;

    final locale = Localizations.localeOf(context);
    final semanticText = routeSemanticLabel(
      stops: stops,
      locale: locale,
      continuesBefore: continuesBefore,
      continuesAfter: continuesAfter,
    );

    Widget buildArrow() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      child: Icon(
        arrowIcon,
        size: AppIconSize.small,
        color: effectiveArrowColor,
      ),
    );

    Widget buildEllipsis() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      child: Text(
        '…',
        style: effectiveStyle?.copyWith(color: effectiveArrowColor),
      ),
    );

    final children = <Widget>[];

    if (continuesBefore) {
      children.add(buildEllipsis());
      children.add(buildArrow());
    }

    for (var i = 0; i < stops.length; i++) {
      if (i > 0) {
        children.add(buildArrow());
      }
      children.add(
        PlaceName(
          label: stops[i].displayText,
          countryCode: stops[i].countryCode,
          style: effectiveStyle,
        ),
      );
    }

    if (continuesAfter) {
      children.add(buildArrow());
      children.add(buildEllipsis());
    }

    final content = wrap
        ? Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: AppSpace.xs,
            children: children,
          )
        : Row(mainAxisSize: MainAxisSize.min, children: children);

    return Semantics(
      label: semanticText,
      excludeSemantics: true,
      child: content,
    );
  }
}
