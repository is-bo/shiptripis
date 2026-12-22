/// The app's dotted Earth, turned to a real route.
///
/// Same blue, same dots and same faint lines as [EarthPage]'s globe, seen from
/// above the route instead of from its foot. The land, the stops and the lines
/// between them are where they are on Earth; nothing is fetched.
///
/// It is still. The land is worked out once per size, drawn as one batch of
/// points and kept in its own layer; only the plane moves, once, to where the
/// trip stands.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../domain/transport_mode.dart';
import 'earth.dart';
import 'earth_land.dart';
import 'tokens.dart';

/// A city on the route.
@immutable
class RouteStop {
  const RouteStop({
    required this.latitude,
    required this.longitude,
    required this.name,
  });

  final double latitude;
  final double longitude;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is RouteStop &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.name == name;

  @override
  int get hashCode => Object.hash(latitude, longitude, name);
}

class RouteEarth extends StatelessWidget {
  const RouteEarth({
    required this.stops,
    required this.modes,
    required this.leg,
    required this.progress,
    this.arrived = false,
    this.top = 0,
    super.key,
  });

  /// Every city of the route, in order: one more than [modes].
  final List<RouteStop> stops;
  final List<TransportMode> modes;

  /// The leg under way, and how far along it the trip is.
  final int leg;
  final double progress;
  final bool arrived;

  /// Height at the top that the route stays clear of.
  final double top;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium!.copyWith(
      color: const Color(0xFFFFFFFF),
      height: 1.15,
    );
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final view = _RouteView.of(
          size: constraints.biggest,
          stops: stops,
          modes: modes,
          top: top,
          style: style,
          scaler: scaler,
          direction: Directionality.of(context),
          arrived: arrived,
        );
        return ExcludeSemantics(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  isComplex: true,
                  painter: _RouteLandPainter(view),
                ),
              ),
              RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress.clamp(0, 1)),
                  duration: AppMotion.respecting(context, AppMotion.journey),
                  curve: AppMotion.standard,
                  builder: (context, at, _) => CustomPaint(
                    painter: _RoutePainter(
                      view: view,
                      mode: modes[leg],
                      leg: leg,
                      progress: at,
                      arrived: arrived,
                      tick: c.success,
                      onTick: c.surface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

const _degree = math.pi / 180;

/// The closest the page ever gets: nearer than this the land is a few dots
/// with no shape to know it by.
const _nearest = 64.0;

/// Where everything on the route page is, worked out once per size.
class _RouteView {
  _RouteView._({
    required this.size,
    required this.centre,
    required this.radius,
    required this.lat,
    required this.lon,
    required this.points,
    required this.paths,
    required this.labels,
    required this.stops,
  });

  factory _RouteView.of({
    required Size size,
    required List<RouteStop> stops,
    required List<TransportMode> modes,
    required double top,
    required TextStyle style,
    required TextScaler scaler,
    required TextDirection direction,
    required bool arrived,
  }) {
    // The middle of the cities, on the sphere.
    var x = 0.0, y = 0.0, z = 0.0;
    for (final stop in stops) {
      final a = stop.latitude * _degree, b = stop.longitude * _degree;
      x += math.cos(a) * math.cos(b);
      y += math.cos(a) * math.sin(b);
      z += math.sin(a);
    }
    final lat = math.atan2(z, math.sqrt(x * x + y * y));
    final lon = math.atan2(y, x);

    // The route on a globe of radius 1, then as large as the room allows.
    Offset flat(double a, double b) => Offset(
      math.cos(a) * math.sin(b - lon),
      -(math.cos(lat) * math.sin(a) -
          math.sin(lat) * math.cos(a) * math.cos(b - lon)),
    );
    final legs = [
      for (var i = 0; i + 1 < stops.length; i++)
        _arc(stops[i], stops[i + 1], modes[i], flat, (p) => _land(p, lat, lon)),
    ];
    var bounds = Rect.fromPoints(legs.first.first, legs.first.first);
    for (final point in legs.expand((leg) => leg)) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final names = [
      for (final stop in stops)
        TextPainter(
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
          ellipsis: '…',
          text: TextSpan(text: stop.name, style: style),
        )..layout(maxWidth: size.width * 0.5),
    ];
    final line = names.fold(0.0, (most, n) => math.max(most, n.height));
    final room = Rect.fromLTRB(
      44,
      top + line + 20,
      size.width - 44,
      math.max(top + line + 60, size.height - line - 32),
    );
    final radius = [
      _nearest / _degree,
      if (bounds.width > 1e-6) room.width / bounds.width,
      if (bounds.height > 1e-6) room.height / bounds.height,
    ].reduce(math.min);
    final centre = room.center - bounds.center * radius;
    Offset place(Offset p) => centre + p * radius;

    final points = [
      for (final stop in stops)
        place(flat(stop.latitude * _degree, stop.longitude * _degree)),
    ];
    final paths = [
      for (final leg in legs)
        Path()..addPolygon([for (final p in leg) place(p)], false),
    ];
    return _RouteView._(
      size: size,
      centre: centre,
      radius: radius,
      lat: lat,
      lon: lon,
      points: points,
      paths: paths,
      stops: stops,
      labels: _placeNames(size, top, names, points, arrived, [
        for (final leg in legs) [for (final p in leg) place(p)],
      ]),
    );
  }

  final Size size;
  final Offset centre;
  final double radius;
  final double lat;
  final double lon;
  final List<Offset> points;
  final List<Path> paths;
  final List<RouteStop> stops;
  final List<(TextPainter, Rect)> labels;

  /// Whether a point of the flat globe of radius 1 is on land.
  static bool _land(Offset p, double lat, double lon) {
    final x = p.dx, y = -p.dy;
    final z = math.sqrt(math.max(0, 1 - x * x - y * y));
    final a = math.asin(
      (z * math.sin(lat) + y * math.cos(lat)).clamp(-1.0, 1.0),
    );
    final b = lon + math.atan2(x, z * math.cos(lat) - y * math.sin(lat));
    return isLand(a / _degree, b / _degree);
  }

  /// The way between two cities: the shortest one over the Earth. A flight
  /// has the app's wide, flat lift on its upper side, a boat bends to the side
  /// with less land, and a road stays low.
  static List<Offset> _arc(
    RouteStop from,
    RouteStop to,
    TransportMode mode,
    Offset Function(double, double) flat,
    bool Function(Offset) land,
  ) {
    List<double> unit(RouteStop s) {
      final a = s.latitude * _degree, b = s.longitude * _degree;
      return [
        math.cos(a) * math.cos(b),
        math.cos(a) * math.sin(b),
        math.sin(a),
      ];
    }

    final a = unit(from), b = unit(to);
    final dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0);
    final angle = math.max(math.acos(dot), 1e-9);
    final start = flat(from.latitude * _degree, from.longitude * _degree);
    final end = flat(to.latitude * _degree, to.longitude * _degree);
    final chord = end - start;
    var normal = Offset(chord.dy, -chord.dx);
    if (normal.dy > 0) normal = -normal;
    List<Offset> bent(double lift) => [
      for (var i = 0; i <= 64; i++)
        () {
          final t = i / 64;
          final p = math.sin((1 - t) * angle) / math.sin(angle);
          final q = math.sin(t * angle) / math.sin(angle);
          final x = p * a[0] + q * b[0];
          final y = p * a[1] + q * b[1];
          final z = p * a[2] + q * b[2];
          return flat(math.asin(z.clamp(-1.0, 1.0)), math.atan2(y, x)) +
              normal * (lift * math.sin(math.pi * t));
        }(),
    ];
    switch (mode) {
      case TransportMode.sea:
        final one = bent(0.14), other = bent(-0.14);
        return one.where(land).length <= other.where(land).length ? one : other;
      case TransportMode.drive:
        return bent(0.04);
      case TransportMode.flight || TransportMode.unknown:
        return bent(0.14);
    }
  }

  /// Each name beside its city, where it covers neither the line, another
  /// name nor the edge of the page.
  static List<(TextPainter, Rect)> _placeNames(
    Size size,
    double top,
    List<TextPainter> names,
    List<Offset> points,
    bool arrived,
    List<List<Offset>> lines,
  ) {
    final page = Rect.fromLTRB(12, top, size.width - 12, size.height - 10);
    final placed = <(TextPainter, Rect)>[];
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      final at = points[i];
      final w = name.width, h = name.height;
      // The green tick is larger than a stop.
      final gap = arrived && i == names.length - 1 ? 24.0 : 17.0;
      // Above or below its city, a name near the side slides onto the page.
      final across = ui.clampDouble(
        at.dx - w / 2,
        page.left,
        math.max(page.left, page.right - w),
      );
      final spots = [
        Rect.fromLTWH(at.dx + gap, at.dy - h / 2, w, h),
        Rect.fromLTWH(at.dx - gap - w, at.dy - h / 2, w, h),
        Rect.fromLTWH(across, at.dy + gap - 2, w, h),
        Rect.fromLTWH(across, at.dy - gap - h + 2, w, h),
      ];
      double cost(Rect spot) {
        final near = spot.inflate(6);
        var cost = 0.0;
        if (!(page.contains(spot.topLeft) && page.contains(spot.bottomRight))) {
          cost += 1000;
        }
        for (final (_, other) in placed) {
          if (near.overlaps(other)) cost += 500;
        }
        for (var j = 0; j < points.length; j++) {
          if (j != i && near.inflate(6).contains(points[j])) cost += 200;
        }
        for (final p in lines.expand((line) => line)) {
          if (near.contains(p)) cost += 60;
        }
        return cost;
      }

      var best = spots.first;
      for (final spot in spots) {
        if (cost(spot) < cost(best)) best = spot;
      }
      placed.add((name, best));
    }
    return placed;
  }

  /// A point of the globe on the page, or null when it is on the far side.
  Offset? project(double a, double b) {
    final front =
        math.sin(lat) * math.sin(a) +
        math.cos(lat) * math.cos(a) * math.cos(b - lon);
    if (front < 0) return null;
    return centre +
        Offset(
          radius * math.cos(a) * math.sin(b - lon),
          -radius *
              (math.cos(lat) * math.sin(a) -
                  math.sin(lat) * math.cos(a) * math.cos(b - lon)),
        );
  }

  @override
  bool operator ==(Object other) =>
      other is _RouteView &&
      other.size == size &&
      other.centre == centre &&
      other.radius == radius &&
      _same(other.stops, stops) &&
      _sameLabels(other.labels, labels);

  static bool _same(List<RouteStop> a, List<RouteStop> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameLabels(
    List<(TextPainter, Rect)> a,
    List<(TextPainter, Rect)> b,
  ) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].$2 != b[i].$2) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(size, centre, radius);
}

const _cells = 4;
const _south = -56;
const _north = 84;
const _rows = (_north - _south) * _cells;

/// The shore crossings of every row of [earthLand], from its south up.
final List<Uint16List> _shores = () {
  final bytes = base64Decode(earthLand);
  var at = 0;
  int next() {
    var value = 0, shift = 0;
    while (true) {
      final byte = bytes[at++];
      value |= (byte & 127) << shift;
      if (byte < 128) return value;
      shift += 7;
    }
  }

  return [
    for (var row = 0; row < _rows; row++)
      () {
        final shores = Uint16List(next());
        var cell = 0;
        for (var i = 0; i < shores.length; i++) {
          shores[i] = cell += next();
        }
        return shores;
      }(),
  ];
}();

/// Whether a place, in degrees, is on land.
@visibleForTesting
bool isLand(double lat, double lon) {
  final row = ((lat - _south) * _cells).floor();
  if (row < 0 || row >= _rows) return false;
  final cell = ((lon + 180) % 360 * _cells).floor();
  final shores = _shores[row];
  var low = 0, high = shores.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (shores[middle] <= cell) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low.isOdd;
}

class _RouteLandPainter extends CustomPainter {
  const _RouteLandPainter(this.view);

  static const _sky = Color(0xFF021E33);

  /// The space between two dots, the same as on the app's other globe.
  static const _pitch = 7.4;

  final _RouteView view;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final centre = view.centre;
    final radius = view.radius;
    final outer = radius + 20;
    canvas
      ..save()
      ..clipRect(page)
      ..drawRect(page, Paint()..color = _sky)
      ..drawCircle(
        centre,
        outer,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            outer,
            const [EarthColors.haloEnd, EarthColors.halo, EarthColors.haloEnd],
            [(radius - 2) / outer, radius / outer, 1],
          ),
      )
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
      )
      ..drawRect(
        page,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, math.max(0, centre.dy - radius)),
            Offset(0, size.height),
            const [EarthColors.day, EarthColors.deep],
          ),
      );

    // The part of the globe on this page, in degrees.
    final perDegree = radius * _degree;
    final lat = view.lat / _degree;
    final lon = view.lon / _degree;
    final reach = math.min(
      90.0,
      math.asin(
            math.min(
              1,
              [
                    page.topLeft,
                    page.topRight,
                    page.bottomLeft,
                    page.bottomRight,
                  ].map((c) => (c - centre).distance).reduce(math.max) /
                  radius,
            ),
          ) /
          _degree,
    );

    final step = perDegree > 20 ? 5 : (perDegree > 9 ? 10 : 18);
    final grid = Path();
    void line(Iterable<Offset?> points) {
      Offset? last;
      for (final point in points) {
        if (point != null) {
          last == null
              ? grid.moveTo(point.dx, point.dy)
              : grid.lineTo(point.dx, point.dy);
        }
        last = point;
      }
    }

    int first(double from) => (from / step).ceil() * step;
    final south = math.max(-85.0, lat - reach);
    final north = math.min(85.0, lat + reach);
    final wide =
        north >= 85 || math.sin(reach * _degree) >= math.cos(lat * _degree)
        ? 180.0
        : math.asin(math.sin(reach * _degree) / math.cos(lat * _degree)) /
              _degree;
    for (var b = first(lon - wide); b <= lon + wide; b += step) {
      line([
        for (var a = south; a <= math.min(north, 72); a += 2)
          view.project(a * _degree, b * _degree),
      ]);
    }
    for (var a = first(south); a <= north; a += step) {
      line([
        for (var b = lon - wide; b <= lon + wide; b += 2)
          view.project(a * _degree, b * _degree),
      ]);
    }
    canvas.drawPath(
      grid,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = EarthColors.grid,
    );

    final points = <double>[], faint = <double>[];
    final visible = page.inflate(2);
    final names = [for (final (_, spot) in view.labels) spot.inflate(4)];
    final rowStep = _pitch / perDegree;
    for (
      var a = (math.max(_south, south) / rowStep).ceil() * rowStep;
      a < math.min(_north, north);
      a += rowStep
    ) {
      final across = rowStep / math.cos(a * _degree);
      final odd = (a / rowStep).round().isOdd ? across / 2 : 0;
      for (
        var b = ((lon - wide) / across).ceil() * across + odd;
        b <= lon + wide;
        b += across
      ) {
        if (!isLand(a, b)) continue;
        final point = view.project(a * _degree, b * _degree);
        if (point == null || !visible.contains(point)) continue;
        // Under a name the land fades, so the name reads and the shore stays.
        (names.any((name) => name.contains(point)) ? faint : points)
          ..add(point.dx)
          ..add(point.dy);
      }
    }
    final dot = Paint()
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(points),
        dot..color = EarthColors.dot,
      )
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(faint),
        dot..color = EarthColors.dot.withValues(alpha: 0.26),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _RouteLandPainter old) => old.view != view;
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter({
    required this.view,
    required this.mode,
    required this.leg,
    required this.progress,
    required this.arrived,
    required this.tick,
    required this.onTick,
  });

  static const _navy = EarthColors.deep;
  static const _white = Color(0xFFFFFFFF);

  /// The route's yellow as it is on navy, in both themes.
  static const _done = Color(0xFFFFCD28);

  final _RouteView view;
  final TransportMode mode;
  final int leg;
  final double progress;
  final bool arrived;
  final Color tick;
  final Color onTick;

  @override
  void paint(Canvas canvas, Size size) {
    final ahead = Paint()
      ..color = _white.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final behind = Paint()
      ..color = _done
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // What carries the parcel keeps clear of the cities, so just after leaving
    // and just before arriving it still reads as on its way.
    const clear = 32.0;
    ui.Tangent? here;
    for (var i = 0; i < view.paths.length; i++) {
      final metric = view.paths[i].computeMetrics().first;
      final length = metric.length;
      final share = i < leg ? 1.0 : (i > leg ? 0.0 : progress);
      final carried = i == leg && !(arrived && progress > 0.98);
      final at = carried
          ? ui.clampDouble(
              length * share,
              math.min(clear, length / 2),
              math.max(length - clear, length / 2),
            )
          : length * share;
      if (share < 0.999) {
        for (
          var from = at + (carried ? 19 : 14);
          from < length - 11;
          from += 8
        ) {
          canvas.drawPath(metric.extractPath(from, from + 2.8), ahead);
        }
      }
      final until = carried && mode != TransportMode.flight ? at - 17 : at - 4;
      if (share > 0.002 && until > 12) {
        canvas.drawPath(metric.extractPath(0, carried ? until : at), behind);
      }
      if (carried) here = metric.getTangentForOffset(at);
    }

    for (var i = 0; i < view.points.length; i++) {
      final at = view.points[i];
      final last = i == view.points.length - 1;
      if (last && arrived && progress > 0.98) {
        canvas
          ..drawCircle(at, 14, Paint()..color = onTick)
          ..drawCircle(at, 12, Paint()..color = tick);
        paintIcon(canvas, Icons.check_rounded, at, 17, onTick, 0);
        continue;
      }
      canvas
        ..drawCircle(at, 8.2, Paint()..color = _navy)
        ..drawCircle(at, 6.6, Paint()..color = _white)
        ..drawCircle(at, 3.9, Paint()..color = i <= leg ? _done : _navy);
    }
    for (final (name, spot) in view.labels) {
      name.paint(canvas, spot.topLeft);
    }
    if (here != null) {
      final flying = mode == TransportMode.flight;
      paintIcon(
        canvas,
        travelIcon(mode),
        here.position,
        flying ? 30 : 24,
        _white,
        flying ? math.pi / 2 - here.angle : 0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePainter old) =>
      old.view != view ||
      old.progress != progress ||
      old.leg != leg ||
      old.mode != mode ||
      old.arrived != arrived;
}
