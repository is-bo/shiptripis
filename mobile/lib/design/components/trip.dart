/// A trip or a parcel's way, in one glance: from, to, the hours, how far.
library;

import 'dart:math' as math;

import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

import '../../domain/transport_mode.dart';
import '../tokens.dart';
import '../typography.dart';

/// A country's flag, small and squared off, always paired with the place name.
/// Draws nothing for a place whose country the server did not name.
class CountryMark extends StatelessWidget {
  const CountryMark(this.code, {this.width = 20, super.key});

  final String? code;
  final double width;

  static bool has(String? code) => (code ?? '').trim().length == 2;

  @override
  Widget build(BuildContext context) {
    if (!has(code)) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: width * 2 / 3,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.15),
          border: Border.all(color: context.colors.hairlineStrong, width: 0.8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(width * 0.15),
          child: CountryFlag.fromCountryCode(code!.trim().toUpperCase()),
        ),
      ),
    );
  }
}

/// A flag and a place name on one line.
class PlaceName extends StatelessWidget {
  const PlaceName({
    required this.label,
    this.countryCode,
    this.style,
    super.key,
  });

  final String label;
  final String? countryCode;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (CountryMark.has(countryCode)) ...[
        CountryMark(countryCode),
        const SizedBox(width: AppSpace.sm - 1),
      ],
      Flexible(
        child: Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style ?? Theme.of(context).textTheme.titleSmall,
        ),
      ),
    ],
  );
}

/// One end of a [TripTimes].
@immutable
class TripEnd {
  const TripEnd({
    required this.place,
    this.countryCode,
    this.time,
    this.previousTime,
    this.note,
    this.late = false,
  });

  final String place;
  final String? countryCode;

  /// The hour in the place's own clock, already formatted.
  final String? time;

  /// The hour it replaces, struck through beside it.
  final String? previousTime;

  /// A quiet line instead of an hour: "From Dec 21", "By Dec 24".
  final String? note;

  /// The hour moved later than planned.
  final bool late;
}

/// From here to there with the hours, and a line between them.
///
/// [progress] fills the line: null draws the plain dashed route with its
/// vehicle in the middle.
class TripTimes extends StatelessWidget {
  const TripTimes({
    required this.from,
    required this.to,
    this.mode = TransportMode.flight,
    this.progress,
    this.showLine = true,
    this.onDark = false,
    super.key,
  });

  final TripEnd from;
  final TripEnd to;
  final TransportMode mode;
  final double? progress;
  final bool showLine;

  /// White words, for the navy card.
  final bool onDark;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final roomy =
          constraints.maxWidth >= 250 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.3;
      Widget side(Widget end) => ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: constraints.maxWidth * (roomy ? 0.4 : 0.47),
        ),
        child: end,
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          side(_EndView(end: from, last: false, onDark: onDark)),
          Expanded(
            child: showLine && roomy
                ? ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                      ),
                      child: SizedBox(
                        height: from.time == null && from.note == null
                            ? 20
                            : 48,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: JourneyLine(mode: mode, progress: progress),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          side(_EndView(end: to, last: true, onDark: onDark)),
        ],
      );
    },
  );
}

class _EndView extends StatelessWidget {
  const _EndView({required this.end, required this.last, required this.onDark});

  final TripEnd end;
  final bool last;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final time = end.time;
    final note = end.note;
    final ink = onDark ? c.onBrand : c.textPrimary;
    final quiet = onDark ? c.onBrand.withValues(alpha: 0.86) : c.textSecondary;
    return Column(
      crossAxisAlignment: last
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        PlaceName(
          label: end.place,
          countryCode: end.countryCode,
          style: text.titleSmall?.copyWith(color: ink),
        ),
        if (time != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: last
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (end.previousTime case final previous?) ...[
                  Text(
                    previous,
                    style: text.bodySmall?.copyWith(
                      color: quiet,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                ],
                Text(
                  time,
                  style: AppTypography.figure(
                    context,
                    color: end.late && !onDark ? c.attention : ink,
                  ),
                ),
              ],
            ),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(
              note,
              textAlign: last ? TextAlign.end : null,
              style: text.bodySmall?.copyWith(color: quiet),
            ),
          ),
      ],
    );
  }
}

/// A short dashed line with the vehicle on it, for a card. Mirrors in Arabic.
class JourneyLine extends StatelessWidget {
  const JourneyLine({
    this.mode = TransportMode.flight,
    this.progress,
    super.key,
  });

  final TransportMode mode;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final share = progress?.clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: SizedBox(
        height: 20,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _JourneyLinePainter(
                progress: share,
                ahead: c.hairlineStrong,
                done: c.route,
                mirrored: context.isRtl,
              ),
            ),
            Align(
              alignment: AlignmentDirectional((share ?? 0.5) * 2 - 1, 0),
              child: mode == TransportMode.flight
                  ? Transform.rotate(
                      angle: context.isRtl ? -math.pi / 2 : math.pi / 2,
                      child: Icon(
                        Icons.flight_rounded,
                        size: AppIconSize.medium,
                        color: c.textPrimary,
                      ),
                    )
                  : Transform.flip(
                      flipX: context.isRtl,
                      child: Icon(
                        mode == TransportMode.sea
                            ? Icons.directions_boat_filled_outlined
                            : Icons.directions_car_filled_outlined,
                        size: AppIconSize.medium,
                        color: c.textPrimary,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JourneyLinePainter extends CustomPainter {
  const _JourneyLinePainter({
    required this.progress,
    required this.ahead,
    required this.done,
    required this.mirrored,
  });

  final double? progress;
  final Color ahead;
  final Color done;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height / 2;
    // The vehicle is 20 wide and stays inside the line.
    final at = 10 + (size.width - 20) * (progress ?? 0.5);
    final dash = Paint()
      ..color = ahead
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (var x = 2.0; x < size.width - 2; x += 7) {
      final behind = progress != null && x < at;
      if ((x - at).abs() < 14 || behind) continue;
      canvas.drawLine(Offset(x, y), Offset(x + 2.6, y), dash);
    }
    if (progress != null && at > 16) {
      canvas.drawLine(
        Offset(2, y),
        Offset(at - 13, y),
        Paint()
          ..color = done
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _JourneyLinePainter old) =>
      old.progress != progress ||
      old.ahead != ahead ||
      old.done != done ||
      old.mirrored != mirrored;
}

/// The way from here to there as one wide arc, with the plane where it is.
///
/// On the navy card it carries its two stops; on its own, under the mark, it
/// is only the line. Mirrors in Arabic.
class RouteArc extends StatelessWidget {
  const RouteArc({
    this.progress = 0.72,
    this.stops = false,
    this.arrived = false,
    this.height = 44,
    super.key,
  });

  final double progress;

  /// Draws the two ends, white on navy.
  final bool stops;

  /// A green tick at the end instead of the plane.
  final bool arrived;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _RouteArcPainter(
          progress: progress,
          stops: stops,
          arrived: arrived,
          line: stops ? c.accent : c.route,
          ink: stops ? c.onBrand : c.textPrimary,
          tick: c.successFill,
          ground: c.moneyCard,
          mirrored: context.isRtl,
        ),
      ),
    );
  }
}

class _RouteArcPainter extends CustomPainter {
  const _RouteArcPainter({
    required this.progress,
    required this.stops,
    required this.arrived,
    required this.line,
    required this.ink,
    required this.tick,
    required this.ground,
    required this.mirrored,
  });

  final double progress;
  final bool stops;
  final bool arrived;
  final Color line;
  final Color ink;
  final Color tick;
  final Color ground;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height - 12;
    final start = Offset(12, y);
    final end = Offset(size.width - 12, y);
    final metric =
        (Path()
              ..moveTo(start.dx, start.dy)
              ..quadraticBezierTo(size.width / 2, 26 - y, end.dx, end.dy))
            .computeMetrics()
            .first;
    final share = arrived ? 1.0 : progress;
    final at = metric.length * share;
    Paint pen(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (stops && !arrived) {
      for (var x = at + 14; x < metric.length - 8; x += 7.5) {
        canvas.drawPath(
          metric.extractPath(x, x + 2.6),
          pen(ink.withValues(alpha: 0.85), 1.7),
        );
      }
    }
    canvas.drawPath(
      metric.extractPath(0, stops ? at : metric.length),
      pen(line, stops ? 2.7 : 3.2),
    );
    if (stops) {
      canvas
        ..drawCircle(start, 5.8, Paint()..color = ink)
        ..drawCircle(start, 3.7, Paint()..color = line);
      if (arrived) {
        canvas
          ..drawCircle(end, 11.5, Paint()..color = ink)
          ..drawCircle(end, 9.8, Paint()..color = tick);
        _glyph(canvas, Icons.check_rounded, end, 14, ink, 0);
      } else {
        canvas
          ..drawCircle(end, 5.8, Paint()..color = ink)
          ..drawCircle(end, 3.7, Paint()..color = ground);
      }
    }
    if (!arrived) {
      final tangent = metric.getTangentForOffset(at)!;
      _glyph(
        canvas,
        Icons.flight_rounded,
        tangent.position,
        22,
        ink,
        math.pi / 2 - tangent.angle,
      );
    }
  }

  void _glyph(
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
    // A tick keeps its own direction in Arabic.
    if (mirrored && turn == 0) canvas.scale(-1, 1);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _RouteArcPainter old) =>
      old.progress != progress ||
      old.arrived != arrived ||
      old.line != line ||
      old.ink != ink ||
      old.mirrored != mirrored;
}

/// The navy trip: a line about it, the arc, the two ends with their hours.
/// It opens the story's second page and the ticket of a finished delivery.
class TripArc extends StatelessWidget {
  const TripArc({
    required this.head,
    required this.from,
    required this.to,
    this.progress = 0.56,
    this.arrived = false,
    super.key,
  });

  final Widget head;
  final TripEnd from;
  final TripEnd to;
  final double progress;
  final bool arrived;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      head,
      RouteArc(progress: progress, stops: true, arrived: arrived, height: 52),
      TripTimes(from: from, to: to, showLine: false, onDark: true),
    ],
  );
}

/// One stage of a [StepRail].
@immutable
class RailStep {
  const RailStep({required this.label, this.activeIcon});

  final String label;

  /// Drawn in the dot while this stage is going on.
  final IconData? activeIcon;
}

/// A parcel's few stages, left to right: ticked when it happened, blue while
/// it is going on, empty when it is still to come.
class StepRail extends StatelessWidget {
  const StepRail({
    required this.steps,
    required this.done,
    this.moving = false,
    super.key,
  });

  final List<RailStep> steps;

  /// How many stages are behind the parcel.
  final int done;

  /// The next stage is under way rather than waiting.
  final bool moving;

  static const _dot = 24.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final current = moving ? done : done - 1;

    Widget dot(int i) {
      final past = i < done;
      final now = moving && i == done;
      return Container(
        width: _dot,
        height: _dot,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: past
              ? c.success
              : now
              ? c.info
              : c.surface,
          border: past || now
              ? null
              : Border.all(color: c.hairlineStrong, width: 1.6),
        ),
        child: past || now
            ? Icon(
                past
                    ? Icons.check_rounded
                    : steps[i].activeIcon ?? Icons.more_horiz_rounded,
                size: AppIconSize.small,
                color: c.surface,
              )
            : null,
      );
    }

    return Semantics(
      container: true,
      label: steps[current.clamp(0, steps.length - 1)].label,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, step) in steps.indexed)
            Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _track(c, i, before: true)),
                      dot(i),
                      Expanded(child: _track(c, i, before: false)),
                    ],
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    step.label,
                    textAlign: TextAlign.center,
                    style: text.labelSmall?.copyWith(
                      color: i < done
                          ? c.success
                          : moving && i == done
                          ? c.info
                          : c.textSecondary,
                      fontWeight: i == current ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _track(AppColorScheme c, int i, {required bool before}) {
    final outside = before ? i == 0 : i == steps.length - 1;
    // The half-line joining stage i-1 to i, or i to i+1.
    final reached = before ? i : i + 1;
    return Container(
      height: 2,
      color: outside
          ? Colors.transparent
          : reached < done || (reached == done && moving)
          ? c.success
          : c.hairline,
    );
  }
}
