/// Wassla's own line icons, for the things the app is about.
///
/// One weight, one yellow corner. Everything else in the app uses the
/// Material rounded set, and documents keep its plain page icon.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tokens.dart';

enum WasslaGlyph {
  /// A parcel on the move.
  send,
  travel,
  parcel,
  clothes,
  electronics,
  medicine,
  beauty,
  other,

  /// One person handing something to another.
  handover,
  code,
  delivered,
  card,
  shield,
}

class WasslaIcon extends StatelessWidget {
  const WasslaIcon(
    this.glyph, {
    this.size = AppIconSize.large,
    this.color,
    this.corner,
    super.key,
  });

  final WasslaGlyph glyph;
  final double size;

  /// The line. Page ink when not given.
  final Color? color;

  /// The small accent. Yellow when not given; white on a yellow tile.
  final Color? corner;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Two icons have a direction, so they turn with the reading order.
    final turns = glyph == WasslaGlyph.send || glyph == WasslaGlyph.handover;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _GlyphPainter(
          glyph: glyph,
          line: color ?? c.textPrimary,
          corner: corner ?? c.accent,
          mirrored: turns && context.isRtl,
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({
    required this.glyph,
    required this.line,
    required this.corner,
    required this.mirrored,
  });

  final WasslaGlyph glyph;
  final Color line;
  final Color corner;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    if (mirrored) {
      canvas
        ..translate(24, 0)
        ..scale(-1, 1);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = line;

    void lines(List<double> points, {bool close = false}) {
      final path = Path()..moveTo(points[0], points[1]);
      for (var i = 2; i < points.length; i += 2) {
        path.lineTo(points[i], points[i + 1]);
      }
      if (close) path.close();
      canvas.drawPath(path, pen);
    }

    void box(double x, double y, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          pen,
        );

    void accent(double x, double y, [double k = 1]) {
      // Too small to read as a shape under 23 px.
      if (size.width < 23) return;
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(x + .4 * k, y + 4.6 * k, x + 6 * k, y + 5.2 * k)
          ..quadraticBezierTo(x + 3 * k, y + 2.8 * k, x, y),
        Paint()..color = corner,
      );
    }

    switch (glyph) {
      case WasslaGlyph.send:
        lines([
          14.6, 3.6, 21.6, 7.2, 21.6, 16, 14.6, 19.8, 7.6, 16, 7.6, 7.2, //
        ], close: true);
        lines([7.8, 7.4, 14.6, 10.9, 21.4, 7.4]);
        lines([14.6, 11.1, 14.6, 19.6]);
        lines([1.6, 8.6, 4.4, 8.6]);
        lines([.9, 12.4, 4.4, 12.4]);
        lines([1.6, 16.2, 4.4, 16.2]);
        accent(15.9, 12.6, .82);
      case WasslaGlyph.travel:
        box(4, 7.5, 16, 13, 2.8);
        lines([9, 7.2, 9, 5, 10, 3.8, 14, 3.8, 15, 5, 15, 7.2]);
        lines([8.4, 11, 8.4, 17]);
        accent(13.6, 12, 1.1);
      case WasslaGlyph.parcel:
        lines([
          12, 3, 20, 7, 20, 16.8, 12, 21, 4, 16.8, 4, 7, //
        ], close: true);
        lines([4.2, 7.2, 12, 11.2, 19.8, 7.2]);
        lines([12, 11.4, 12, 20.8]);
        accent(13.4, 13, .95);
      case WasslaGlyph.clothes:
        lines([
          8.6, 4, 4, 6.2, 2.8, 11, 6.4, 11.6, 6.4, 20.4, 17.6, 20.4, //
          17.6, 11.6, 21.2, 11, 20, 6.2, 15.4, 4,
        ]);
        canvas.drawPath(
          Path()
            ..moveTo(8.6, 4)
            ..quadraticBezierTo(12, 8.4, 15.4, 4),
          pen,
        );
        accent(11, 14.4, .95);
      case WasslaGlyph.electronics:
        canvas.drawArc(
          const Rect.fromLTWH(4, 4, 16, 17),
          math.pi,
          math.pi,
          false,
          pen,
        );
        box(3, 12.6, 4.4, 7.4, 1.8);
        box(16.6, 12.6, 4.4, 7.4, 1.8);
        accent(9.2, 14.6, .9);
      case WasslaGlyph.medicine:
        canvas
          ..save()
          ..translate(12, 12)
          ..rotate(-math.pi / 4);
        box(-9.4, -4.6, 18.8, 9.2, 4.6);
        canvas
          ..drawLine(const Offset(0, -4.6), const Offset(0, 4.6), pen)
          ..restore();
        accent(13, 7.4, .82);
      case WasslaGlyph.beauty:
        box(5.4, 10, 13.2, 11, 3);
        lines([9.4, 9.8, 9.4, 6.6, 14.6, 6.6, 14.6, 9.8]);
        lines([12, 6.4, 12, 3.4]);
        lines([9.8, 3.2, 14.2, 3.2]);
        accent(10.8, 13.4);
      case WasslaGlyph.other:
        box(3.6, 3.6, 16.8, 16.8, 4);
        for (final x in const [8.0, 12.0, 16.0]) {
          canvas.drawCircle(Offset(x, 10), 1.25, Paint()..color = line);
        }
        accent(11.4, 13);
      case WasslaGlyph.handover:
        for (final x in const [5.2, 18.8]) {
          canvas
            ..drawCircle(Offset(x, 6.4), 2.6, pen)
            ..drawPath(
              Path()
                ..moveTo(x - 3.4, 20.4)
                ..lineTo(x - 3.4, 16)
                ..arcToPoint(
                  Offset(x + 3.4, 16),
                  radius: const Radius.circular(3.4),
                )
                ..lineTo(x + 3.4, 20.4),
              pen,
            );
        }
        lines([9.4, 4.6, 14.6, 4.6]);
        lines([12.7, 2.8, 14.7, 4.6, 12.7, 6.4]);
        accent(9.6, 9.6, .82);
      case WasslaGlyph.code:
        box(3.2, 5, 5, 14, 1.6);
        box(10.2, 5, 5, 14, 1.6);
        box(17.2, 5, 4, 14, 1.6);
        accent(11, 8.4, .62);
      case WasslaGlyph.delivered:
        lines([20, 11, 20, 16.8, 12, 21, 4, 16.8, 4, 7, 12, 3, 15.4, 4.7]);
        lines([8, 11.6, 11.4, 15, 20.6, 5.4]);
        accent(13, 15, .85);
      case WasslaGlyph.card:
        box(2.8, 5.4, 18.4, 13.4, 2.6);
        lines([3, 9.8, 21, 9.8]);
        accent(13, 11.8, .95);
      case WasslaGlyph.shield:
        canvas.drawPath(
          Path()
            ..moveTo(12, 2.9)
            ..lineTo(19.6, 5.7)
            ..lineTo(19.6, 11.4)
            ..cubicTo(19.6, 16.2, 16.4, 19.6, 12, 21.2)
            ..cubicTo(7.6, 19.6, 4.4, 16.2, 4.4, 11.4)
            ..lineTo(4.4, 5.7)
            ..close(),
          pen,
        );
        lines([8.4, 11.6, 11, 14.2, 15.6, 9.2]);
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) =>
      old.glyph != glyph ||
      old.line != line ||
      old.corner != corner ||
      old.mirrored != mirrored;
}
