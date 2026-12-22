/// The parcel's route on the app's own Earth, seen from above.
///
/// Opened from the flight page. Where the plane is comes from the times and
/// from what the traveler confirms, and the page says so.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../design/route_earth.dart';
import '../../domain/deal.dart';
import '../../domain/transport_mode.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import 'deal_parts.dart';

/// The cities of [legs] as points on the Earth, or null when the route can't
/// be drawn truly: a place with no position, legs that don't meet, or cities
/// so close that a map this size shows nothing.
List<RouteStop>? mapStops(List<DealRouteLeg> legs) {
  RouteStop? stop(DealRouteEndpoint? place) {
    final latitude = place?.latitude, longitude = place?.longitude;
    if (latitude == null || longitude == null) return null;
    return RouteStop(
      latitude: latitude,
      longitude: longitude,
      name: endpointCity(place),
    );
  }

  final stops = <RouteStop>[];
  for (final leg in legs) {
    final from = stop(leg.origin), to = stop(leg.destination);
    if (from == null || to == null || leg.mode == TransportMode.unknown) {
      return null;
    }
    if (stops.isEmpty) stops.add(from);
    // "Algiers" and its airport are one stop on a map of the way.
    if (_kilometres(stops.last, from) > 80) return null;
    stops.add(to);
  }
  if (stops.length < 2) return null;
  for (var i = 1; i < stops.length; i++) {
    if (_kilometres(stops[i - 1], stops[i]) < 100) return null;
  }
  return stops;
}

double _kilometres(RouteStop a, RouteStop b) {
  const degree = math.pi / 180;
  final x = math.sin((b.latitude - a.latitude) * degree / 2);
  final y = math.sin((b.longitude - a.longitude) * degree / 2);
  final h =
      x * x +
      math.cos(a.latitude * degree) * math.cos(b.latitude * degree) * y * y;
  return 12742 * math.asin(math.sqrt(h.clamp(0, 1)));
}

class RouteMapPage extends ConsumerStatefulWidget {
  const RouteMapPage({required this.dealId, required this.now, super.key});

  final int dealId;

  /// The flight page's clock, so both pages put the plane in one place.
  final DateTime Function(Deal deal) now;

  @override
  ConsumerState<RouteMapPage> createState() => _RouteMapPageState();
}

class _RouteMapPageState extends ConsumerState<RouteMapPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// The trip ended or its route changed: the page under this one tells it.
  void _close() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    Navigator.of(context).removeRoute(route);
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final deal = ref.watch(dealDetailProvider(widget.dealId)).value;
    final legs = deal?.route?.legs ?? const <DealRouteLeg>[];
    final stops = mapStops(legs);
    final now = deal == null ? null : widget.now(deal);
    final position =
        stops == null ||
            !DealGate.canOpen(ref, deal) ||
            dealNextStep(deal!, accountId!).stage != DeliveryStage.inPossession
        ? null
        : tripPosition(deal.route, deal.tracking, now!);
    if (position == null) {
      _close();
      return ColoredBox(color: c.canvas);
    }

    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final isSender = deal!.isSender(accountId!);
    final head = wayHead(context, deal, position, now!, isSender: isSender);
    final leg = legs[position.legIndex];
    final zone = leg.destination?.timeZone;
    final time = LocaleFormats.time(locale, position.arriveAt, zone: zone);
    final subtitle = position.moment != TripMoment.moving
        ? head.subtitle
        : isSameDay(position.arriveAt, now, zone)
        ? l.homeYouArrive(leg.mode.name, time)
        : l.homeYouArriveOn(
            leg.mode.name,
            LocaleFormats.dayMonth(locale, position.arriveAt, zone: zone),
            time,
          );
    final how = isSender
        ? l.wayMapHow(otherPerson(l, deal, isSender: true))
        : l.wayMapHowYou;

    final text = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    // The larger of the two, so either way up the notch covers nothing.
    final sides = math.max(media.padding.left, media.padding.right);
    final wide = media.orientation == Orientation.landscape;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: c.canvas,
        body: Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Semantics(
                    image: true,
                    label: routeWords(
                      locale,
                      stops!.first.name,
                      stops.last.name,
                    ),
                    child: RouteEarth(
                      stops: stops,
                      modes: [for (final leg in legs) leg.mode],
                      leg: position.legIndex,
                      progress: position.progress,
                      arrived: position.moment == TripMoment.arrived,
                      top:
                          media.padding.top +
                          AppSpace.minTapTarget +
                          AppSpace.lg,
                    ),
                  ),
                  PositionedDirectional(
                    top: media.padding.top + AppSpace.sm,
                    start: AppSpace.sm + sides,
                    end: AppSpace.sm,
                    child: Row(
                      children: [
                        AppIconButton(
                          icon: Icons.arrow_back_rounded,
                          label: l.actionBack,
                          tone: c.onBrand,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        Expanded(child: Center(child: head.pill)),
                        const SizedBox(width: AppSpace.minTapTarget),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // The map takes what the words leave, and never less than half.
            ConstrainedBox(
              constraints: wide
                  ? BoxConstraints(maxWidth: media.size.width / 2)
                  : BoxConstraints(maxHeight: media.size.height / 2),
              child: ListView(
                shrinkWrap: !wide,
                padding: EdgeInsetsDirectional.fromSTEB(
                  AppSpace.gutter,
                  AppSpace.xxl + (wide ? media.padding.top : 0),
                  AppSpace.gutter + (wide ? sides : 0),
                  AppSpace.lg + media.padding.bottom,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(head.title, style: text.headlineMedium),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      subtitle,
                      style: text.bodyLarge?.copyWith(color: c.textSecondary),
                    ),
                  ],
                  const SizedBox(height: AppSpace.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 20,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          how,
                          style: text.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (PersonRow.shows(deal)) ...[
                    const SizedBox(height: AppSpace.xxl),
                    AppRowCard(
                      children: [PersonRow(deal: deal, isSender: isSender)],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
