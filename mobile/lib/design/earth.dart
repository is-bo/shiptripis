/// The one Earth of the app.
///
/// A dotted globe that rises from the bottom of a page: the opening pages, the
/// flight of a parcel and "It arrived". Its edge also shows in the Home trip
/// card. Every place paints it here, so it can never drift: same blue, same
/// glow, same dots, same height and curve.
///
/// It is still. The land is projected once per size, drawn as one batch of
/// points and kept in its own layer, so a cheap phone pays for it once. Only
/// the plane on [FlightLine] moves, once, to where the trip stands, and it
/// does not move at all when the phone asks for less motion.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../domain/transport_mode.dart';
import 'earth_dots.dart';
import 'tokens.dart';

/// The Earth's colors, the same in both themes.
abstract final class EarthColors {
  static const day = Color(0xFF17507F);
  static const deep = Color(0xFF042D49);
  static const halo = Color(0x555B93CC);
  static const haloEnd = Color(0x005B93CC);
  static const dot = Color(0x8FA9CDEB);
  static const grid = Color(0x17FFFFFF);
}

/// What carries the parcel, as it is drawn on the way.
IconData travelIcon(TransportMode mode) => switch (mode) {
  TransportMode.drive => Icons.directions_car_filled_rounded,
  TransportMode.sea => Icons.directions_boat_filled_rounded,
  _ => Icons.flight_rounded,
};

/// The globe's radius, as a share of the page width.
const _radius = 1.02;

/// How much of the page's height the globe covers from the bottom.
const _cover = 0.34;

/// The page's own content, with the Earth rising under it.
///
/// On a normal phone the Earth sits at one fixed height. When the content
/// needs more room (a small phone, large text) the page scrolls and the Earth
/// waits under the last line, so words never land on it. [action] is the
/// page's button, drawn on the Earth.
class EarthPage extends StatelessWidget {
  const EarthPage({required this.child, this.action, this.line, super.key});

  final Widget child;
  final Widget? action;

  /// The flight drawn along the globe's edge.
  final FlightLine? line;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final glow = line == null ? _glow : _glow + _lift;
    final action = this.action;
    // A short screen or large text has no room for the button over the globe:
    // it is held under the page instead, on the globe's own navy, so it is
    // always in reach.
    final held =
        action != null &&
        (media.size.height < 640 || media.textScaler.scale(1) > 1.2);
    final onEarth = held ? null : action;
    final page = CustomScrollView(
      // No bounce: it would lift the Earth off the bottom of the screen.
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      slivers: [
        SliverToBoxAdapter(child: child),
        SliverFillRemaining(
          hasScrollBody: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: glow + 48),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Positioned.fill(
                  child: _Globe(page: media.size, minTop: glow, line: line),
                ),
                if (onEarth != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpace.gutter,
                      glow + AppSpace.x3l,
                      AppSpace.gutter,
                      AppSpace.xxl + media.padding.bottom,
                    ),
                    child: onEarth,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    if (!held) return page;
    return Column(
      children: [
        Expanded(child: page),
        ColoredBox(
          color: EarthColors.deep,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpace.gutter,
              AppSpace.sm,
              AppSpace.gutter,
              AppSpace.md + media.padding.bottom,
            ),
            child: action,
          ),
        ),
      ],
    );
  }
}

/// The globe's edge across the foot of a card, with the trip on it.
class EarthEdge extends StatelessWidget {
  const EarthEdge({
    required this.line,
    this.height = 118,
    this.animate = true,
    super.key,
  });

  final FlightLine line;
  final double height;

  /// Whether the plane flies in to where it is when the card first shows.
  final bool animate;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final radius = width * 0.8375;
        final centre = Offset(width / 2, 58 + radius);
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _EarthDisc(
                centre: centre,
                radius: radius,
                latitude: -14,
                glow: 16,
              ),
              _FlightPaint(
                line: line,
                centre: centre,
                radius: radius,
                half: width * 0.3875,
                lift: 22,
                plane: 21,
                animate: animate,
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// How far along a leg a parcel or a traveler is, and what carries them.
@immutable
class FlightLine {
  const FlightLine({
    required this.progress,
    this.mode = TransportMode.flight,
    this.boarded = false,
    this.arrived = false,
  });

  /// 0 before leaving, 1 on arrival.
  final double progress;
  final TransportMode mode;

  /// On board but not left yet: a ring around the start.
  final bool boarded;

  /// Confirmed at the end: a green tick there.
  final bool arrived;

  @override
  bool operator ==(Object other) =>
      other is FlightLine &&
      other.progress == progress &&
      other.mode == mode &&
      other.boarded == boarded &&
      other.arrived == arrived;

  @override
  int get hashCode => Object.hash(progress, mode, boarded, arrived);
}

const _glow = 20.0;
const _lift = 27.0;

class _Globe extends StatelessWidget {
  const _Globe({required this.page, required this.minTop, this.line});

  final Size page;
  final double minTop;
  final FlightLine? line;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final radius = page.width * _radius;
      final top = math.max(
        minTop,
        constraints.maxHeight - page.height * _cover,
      );
      final centre = Offset(constraints.maxWidth / 2, top + radius);
      final line = this.line;
      return Stack(
        fit: StackFit.expand,
        children: [
          _EarthDisc(centre: centre, radius: radius, latitude: 5, glow: _glow),
          if (line != null)
            _FlightPaint(
              line: line,
              centre: centre,
              radius: radius,
              half: page.width * 0.428,
              lift: _lift,
              plane: 30,
            ),
        ],
      );
    },
  );
}

class _EarthDisc extends StatelessWidget {
  const _EarthDisc({
    required this.centre,
    required this.radius,
    required this.latitude,
    required this.glow,
  });

  final Offset centre;
  final double radius;
  final double latitude;
  final double glow;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        painter: _EarthPainter(
          centre: centre,
          radius: radius,
          latitude: latitude,
          glow: glow,
        ),
      ),
    ),
  );
}

/// The land as latitude/longitude pairs in radians, decoded once.
final Float32List _land = () {
  final bytes = ByteData.sublistView(base64Decode(earthLandDots));
  return Float32List.fromList([
    for (var i = 0; i < bytes.lengthInBytes; i += 2)
      bytes.getInt16(i, Endian.little) / 100 * math.pi / 180,
  ]);
}();

const _longitude = 4 * math.pi / 180;

typedef _DiscKey = (int, int, int, int, int, int, int);

/// Shared LRU cache of painted Earth discs so cards of the same size project
/// the land dots once and reuse the recorded picture.
final _discCache = <_DiscKey, ui.Picture>{};
const _maxDiscCache = 6;
int _discPaintCount = 0;

@visibleForTesting
int get earthDiscPaintCount => _discPaintCount;

@visibleForTesting
void resetEarthDiscCache() {
  for (final picture in _discCache.values) {
    picture.dispose();
  }
  _discCache.clear();
  _discPaintCount = 0;
}

class _EarthPainter extends CustomPainter {
  const _EarthPainter({
    required this.centre,
    required this.radius,
    required this.latitude,
    required this.glow,
  });

  final Offset centre;
  final double radius;
  final double latitude;
  final double glow;

  /// A point of the globe on the page, or null when it is on the far side.
  Offset? _project(double lat, double lon, double tiltSin, double tiltCos) {
    final sinLat = math.sin(lat);
    final cosLat = math.cos(lat);
    final cosLon = math.cos(lon - _longitude);
    if (tiltSin * sinLat + tiltCos * cosLat * cosLon < 0) return null;
    return centre +
        Offset(
          radius * cosLat * math.sin(lon - _longitude),
          -radius * (tiltCos * sinLat - tiltSin * cosLat * cosLon),
        );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    int q(double v) => (v * 10).round();
    final key = (
      q(size.width),
      q(size.height),
      q(centre.dx),
      q(centre.dy),
      q(radius),
      q(latitude),
      q(glow),
    );
    var picture = _discCache.remove(key);
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      _paintDisc(Canvas(recorder), size);
      picture = recorder.endRecording();
      _discPaintCount++;
    }
    _discCache[key] = picture;
    if (_discCache.length > _maxDiscCache) {
      _discCache.remove(_discCache.keys.first)?.dispose();
    }
    canvas.drawPicture(picture);
  }

  void _paintDisc(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final tilt = latitude * math.pi / 180;
    final tiltSin = math.sin(tilt);
    final tiltCos = math.cos(tilt);
    final outer = radius + glow;

    canvas
      ..save()
      ..clipRect(page)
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
      ..drawCircle(
        centre,
        radius,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, centre.dy - radius),
            Offset(0, size.height),
            const [EarthColors.day, EarthColors.deep],
          ),
      )
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
      );

    const degree = math.pi / 180;
    final grid = Path();
    void line(Iterable<Offset?> points) {
      var drawing = false;
      for (final point in points) {
        if (point == null) {
          drawing = false;
        } else if (drawing) {
          grid.lineTo(point.dx, point.dy);
        } else {
          grid.moveTo(point.dx, point.dy);
          drawing = true;
        }
      }
    }

    for (var lon = -180; lon < 180; lon += 18) {
      line([
        for (var lat = -90; lat <= 90; lat += 6)
          _project(lat * degree, lon * degree, tiltSin, tiltCos),
      ]);
    }
    for (var lat = -72; lat <= 72; lat += 18) {
      line([
        for (var lon = -180; lon <= 180; lon += 6)
          _project(lat * degree, lon * degree, tiltSin, tiltCos),
      ]);
    }
    canvas.drawPath(
      grid,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = EarthColors.grid,
    );

    final points = <double>[];
    final visible = page.inflate(2);
    for (var i = 0; i < _land.length; i += 2) {
      final point = _project(_land[i], _land[i + 1], tiltSin, tiltCos);
      if (point == null || !visible.contains(point)) continue;
      points
        ..add(point.dx)
        ..add(point.dy);
    }
    canvas
      ..drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(points),
        Paint()
          ..color = EarthColors.dot
          ..strokeWidth = 2.3
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _EarthPainter old) =>
      old.centre != centre ||
      old.radius != radius ||
      old.latitude != latitude ||
      old.glow != glow;
}

class _FlightPaint extends StatelessWidget {
  const _FlightPaint({
    required this.line,
    required this.centre,
    required this.radius,
    required this.half,
    required this.lift,
    required this.plane,
    this.animate = true,
  });

  final FlightLine line;
  final Offset centre;
  final double radius;
  final double half;
  final double lift;
  final double plane;

  /// Whether the plane flies in to where it is when the card first shows.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final target = line.progress.clamp(0.0, 1.0);
    Widget paint(double progress) => CustomPaint(
      painter: _FlightPainter(
        line: line,
        progress: progress,
        centre: centre,
        radius: radius,
        half: half,
        lift: lift,
        plane: plane,
        ink: c.textPrimary,
        ahead: c.textTertiary,
        done: c.route,
        tick: c.success,
        onTick: c.surface,
        mirrored: context.isRtl,
      ),
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: animate
            ? TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: target),
                duration: AppMotion.respecting(context, AppMotion.journey),
                curve: AppMotion.standard,
                builder: (_, progress, _) => paint(progress),
              )
            : paint(target),
      ),
    );
  }
}

class _FlightPainter extends CustomPainter {
  const _FlightPainter({
    required this.line,
    required this.progress,
    required this.centre,
    required this.radius,
    required this.half,
    required this.lift,
    required this.plane,
    required this.ink,
    required this.ahead,
    required this.done,
    required this.tick,
    required this.onTick,
    required this.mirrored,
  });

  final FlightLine line;
  final double progress;
  final Offset centre;
  final double radius;
  final double half;
  final double lift;
  final double plane;
  final Color ink;
  final Color ahead;
  final Color done;
  final Color tick;
  final Color onTick;
  final bool mirrored;

  Offset _at(double share) {
    final edge = math.asin(half / radius);
    final angle = -edge + 2 * edge * share;
    final distance = radius + lift * math.sin(math.pi * share);
    final side = mirrored ? -1 : 1;
    return centre +
        Offset(side * distance * math.sin(angle), -distance * math.cos(angle));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(_at(0).dx, _at(0).dy);
    for (var i = 1; i <= 80; i++) {
      final point = _at(i / 80);
      path.lineTo(point.dx, point.dy);
    }
    final metric = path.computeMetrics().first;
    final travelled = metric.length * progress;
    final moving = progress > 0.002 && progress < 0.999;

    if (progress < 0.999) {
      final dash = Paint()
        ..color = ahead
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (
        var from = travelled + (moving ? 18 : 14);
        from < metric.length - 9;
        from += 8
      ) {
        canvas.drawPath(metric.extractPath(from, from + 2.8), dash);
      }
    }
    if (progress > 0.002) {
      canvas.drawPath(
        metric.extractPath(0, travelled),
        Paint()
          ..color = done
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }

    const navy = EarthColors.deep;
    if (line.boarded) {
      canvas.drawCircle(
        _at(0),
        13,
        Paint()
          ..color = done
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
    _stop(canvas, _at(0), progress > 0.002 || line.boarded ? done : navy);
    if (line.arrived && progress > 0.98) {
      canvas
        ..drawCircle(_at(1), 14, Paint()..color = onTick)
        ..drawCircle(_at(1), 12, Paint()..color = tick);
      paintIcon(canvas, Icons.check_rounded, _at(1), 17, onTick, 0);
    } else {
      _stop(canvas, _at(1), navy);
    }

    if (moving) {
      final tangent = metric.getTangentForOffset(travelled)!;
      final flying = line.mode == TransportMode.flight;
      paintIcon(
        canvas,
        travelIcon(line.mode),
        tangent.position - Offset(0, flying ? 0 : plane * 0.55),
        flying ? plane : plane * 0.8,
        ink,
        flying ? math.pi / 2 - tangent.angle : 0,
      );
    }
  }

  void _stop(Canvas canvas, Offset at, Color fill) {
    canvas
      ..drawCircle(at, 7.7, Paint()..color = EarthColors.deep)
      ..drawCircle(at, 6.3, Paint()..color = const Color(0xFFFFFFFF))
      ..drawCircle(at, 3.7, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(covariant _FlightPainter old) =>
      old.progress != progress ||
      old.line != line ||
      old.centre != centre ||
      old.ink != ink ||
      old.mirrored != mirrored;
}

/// An icon drawn around [at], turned by [turn].
void paintIcon(
  Canvas canvas,
  IconData icon,
  Offset at,
  double size,
  Color color,
  double turn,
) {
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        height: 1,
        color: color,
      ),
    ),
  )..layout();
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn);
  painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
  canvas.restore();
  painter.dispose();
}
