/// The parts of the app that carry its look rather than a product state: the
/// mark, the way a screen settles in, the trip ticket and the round buttons
/// that stand in for an app bar. The Earth lives in `earth.dart`, the drawn
/// icons in `icons.dart`.
///
/// Colours come from tokens, motion stops when the phone asks for less, and
/// nothing here is the only place a meaning is said.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'tokens.dart';

// ---------------------------------------------------------------------------
// Entrance choreography
// ---------------------------------------------------------------------------

/// The staggered fade-and-rise that a page that marks a moment opens with.
///
/// Wrapping it rather than calling `.animate()` inline is what makes "respect
/// reduce motion" true everywhere by construction: a screen cannot forget,
/// because there is no un-guarded spelling of the effect available to it.
class Entrance extends StatelessWidget {
  const Entrance({
    required this.child,
    this.delay = Duration.zero,
    this.rise = 10,
    this.slide = 0,
    super.key,
  });

  final Widget child;

  /// Position in the stagger. Roughly 80–120ms apart reads as one movement;
  /// much more and the screen assembles itself in front of the user.
  final Duration delay;

  /// Vertical travel, in logical pixels. Small on purpose — this is a settle,
  /// not an entrance from off-screen.
  final double rise;

  /// Horizontal travel as a fraction of the child's width. Sign is in
  /// *reading* order, so a positive value comes from the trailing edge in
  /// both English and Arabic.
  final double slide;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final directedSlide = Directionality.of(context) == TextDirection.rtl
        ? -slide
        : slide;

    var animation = child.animate().fadeIn(
      delay: delay,
      duration: AppMotion.slow,
      curve: Curves.easeOut,
    );
    if (rise != 0) {
      animation = animation.moveY(
        begin: rise,
        end: 0,
        delay: delay,
        duration: AppMotion.expressive,
        curve: AppMotion.enter,
      );
    }
    if (directedSlide != 0) {
      animation = animation.slideX(
        begin: directedSlide,
        end: 0,
        delay: delay,
        duration: AppMotion.expressive,
        curve: AppMotion.enter,
      );
    }
    return animation;
  }
}

/// Convenience for a run of children that should enter one after another.
///
/// `step` is the gap between neighbours; `from` shifts the whole run later so
/// a section can follow the headline above it.
List<Widget> staggered(
  List<Widget> children, {
  Duration step = const Duration(milliseconds: 70),
  Duration from = Duration.zero,
  double rise = 10,
}) => [
  for (var i = 0; i < children.length; i++)
    Entrance(delay: from + step * i, rise: rise, child: children[i]),
];

// ---------------------------------------------------------------------------
// The ticket
// ---------------------------------------------------------------------------

/// A card in two parts with a tear line between them: what it is above, where
/// it stands and what to do below. The notches always sit on the line, however
/// tall the text makes either part.
class TicketCard extends StatelessWidget {
  const TicketCard({
    required this.top,
    required this.bottom,
    this.onTap,
    this.topColor,
    this.padding = AppSpace.cardPadding,
    this.semanticLabel,
    super.key,
  });

  final Widget top;
  final Widget bottom;
  final VoidCallback? onTap;

  /// Fills the upper part, for the navy ticket of a finished delivery.
  final Color? topColor;

  final EdgeInsetsGeometry padding;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget part(Widget child, {Color? color}) {
      final padded = Padding(padding: padding, child: child);
      return color == null ? padded : ColoredBox(color: color, child: padded);
    }

    final card = _TicketFlex(
      fill: c.surface,
      edge: c.hairline,
      seam: c.hairlineStrong,
      shadows: context.elevation.card,
      children: [
        part(top, color: topColor),
        part(bottom),
      ],
    );
    if (onTap == null && semanticLabel == null) return card;
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, borderRadius: AppRadius.card, child: card),
      ),
    );
  }
}

class _TicketFlex extends Flex {
  const _TicketFlex({
    required this.fill,
    required this.edge,
    required this.seam,
    required this.shadows,
    required super.children,
  }) : super(
         direction: Axis.vertical,
         mainAxisSize: MainAxisSize.min,
         crossAxisAlignment: CrossAxisAlignment.stretch,
       );

  final Color fill;
  final Color edge;
  final Color seam;
  final List<BoxShadow> shadows;

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderTicket(
    fill: fill,
    edge: edge,
    seam: seam,
    shadows: shadows,
    textDirection: getEffectiveTextDirection(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTicket renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject
      ..fill = fill
      ..edge = edge
      ..seam = seam
      ..shadows = shadows
      ..markNeedsPaint();
  }
}

class _RenderTicket extends RenderFlex {
  _RenderTicket({
    required this.fill,
    required this.edge,
    required this.seam,
    required this.shadows,
    super.textDirection,
  }) : super(
         direction: Axis.vertical,
         mainAxisSize: MainAxisSize.min,
         crossAxisAlignment: CrossAxisAlignment.stretch,
       );

  static const _notch = 8.0;

  Color fill;
  Color edge;
  Color seam;
  List<BoxShadow> shadows;

  Path _outline(Rect rect, double seamAt) => Path.combine(
    PathOperation.difference,
    Path()..addRRect(AppRadius.card.toRRect(rect)),
    Path()
      ..addOval(
        Rect.fromCircle(
          center: rect.topLeft + Offset(0, seamAt),
          radius: _notch,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: rect.topRight + Offset(0, seamAt),
          radius: _notch,
        ),
      ),
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    final seamAt = firstChild!.size.height;
    final rect = offset & size;
    final outline = _outline(rect, seamAt);
    for (final shadow in shadows) {
      context.canvas.drawPath(outline.shift(shadow.offset), shadow.toPaint());
    }
    context.canvas.drawPath(outline, Paint()..color = fill);
    context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      _outline(Offset.zero & size, seamAt),
      super.paint,
    );
    final canvas = context.canvas
      ..drawPath(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge,
      );
    final tear = Paint()
      ..color = seam
      ..strokeWidth = 1.3;
    final y = rect.top + seamAt;
    for (var x = rect.left + 14; x < rect.right - 14; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(x + 4, y), tear);
    }
  }
}

/// A round green tick for something finished: paid, delivered, saved.
class DoneMark extends StatelessWidget {
  const DoneMark({this.size = 76, this.onDark = false, super.key});

  final double size;

  /// It sits on the navy page.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: onDark ? c.successFill : c.success,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.check_rounded,
          size: size * 0.58,
          color: onDark ? c.onBrand : c.surface,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The mark and the page buttons
// ---------------------------------------------------------------------------

/// The supplied Wassla mark. Keep the class name for existing call sites.
/// Raster exports come directly from the supplied SVG paths at 4x density.
class ShipTripMark extends StatelessWidget {
  const ShipTripMark({this.size = 30, this.showWordmark = true, super.key});

  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final variant = context.colors.brightness == Brightness.dark
        ? 'ivory'
        : 'navy';
    final kind = showWordmark ? 'primary' : 'symbol';
    return Semantics(
      label: 'Wassla',
      excludeSemantics: true,
      child: Image.asset(
        'assets/branding/wassla-$kind-$variant.png',
        width: showWordmark ? size * 4 : size,
        height: showWordmark ? size * 4 * 346 / 1360 : size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

/// The back arrow of a page without an app bar (auth, the story). Uses
/// `maybePop`, the same resolution the top bar and the platform gestures use.
class PageBackButton extends StatelessWidget {
  const PageBackButton({this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _PageButton(
    icon: Icons.arrow_back_rounded,
    label: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed,
  );
}

/// The same button with a cross, for a full-screen step that closes rather
/// than goes back.
class PageCloseButton extends StatelessWidget {
  const PageCloseButton({this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _PageButton(
    icon: Icons.close_rounded,
    label: MaterialLocalizations.of(context).closeButtonTooltip,
    onPressed: onPressed,
  );
}

class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onPressed ?? () => Navigator.of(context).maybePop(),
    child: IconButton(
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      icon: Icon(icon, color: context.colors.textPrimary),
    ),
  );
}
