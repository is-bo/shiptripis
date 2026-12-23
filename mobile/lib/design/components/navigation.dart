/// Navigation chrome: the bottom bar and the screen header.
///
/// The bottom bar is a **docked** `bottomNavigationBar`, not a floating pill
/// over `extendBody`. That is the whole fix for the overlap bug: the framework
/// subtracts a docked bar's height from the branch viewport and strips the
/// system inset from it, so content cannot be laid out underneath it. See
/// `design/layout/app_scaffold.dart` for the full contract.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../identity.dart';
import '../tokens.dart';
import '../typography.dart';
import 'primitives.dart';

/// One destination.
@immutable
class NavDestination {
  const NavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;
}

/// Height of the bar's own content, before the system inset is added.
///
/// Generous enough that icon + label clears 48 dp of tappable height, which is
/// the Material minimum and covers iOS's 44 pt as well.
const double kNavBarContentHeight = 60;

class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
    super.key,
  });

  final List<NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  static double _height(BuildContext context) {
    final label = Theme.of(context).textTheme.labelMedium!;
    final line =
        MediaQuery.textScalerOf(context).scale(label.fontSize!) * label.height!;
    return (AppIconSize.large + AppSpace.md + line).ceilToDouble().clamp(
      kNavBarContentHeight,
      double.infinity,
    );
  }

  static double occupiedHeight(BuildContext context) =>
      _height(context) + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _height(context),
          child: Row(
            children: [
              for (var i = 0; i < destinations.length; i++)
                Expanded(
                  flex:
                      MediaQuery.textScalerOf(
                            context,
                          ).scale(AppTypography.caption) >
                          AppTypography.body
                      ? destinations[i].label.length.clamp(6, 10)
                      : 1,
                  child: _NavItem(
                    destination: destinations[i],
                    isSelected: i == currentIndex,
                    onTap: () => onSelect(i),
                    // Screen readers announce position, so "My parcels, tab 2
                    // of 4" rather than a bare word in a row of words.
                    position: i + 1,
                    total: destinations.length,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.isSelected,
    required this.onTap,
    required this.position,
    required this.total,
  });

  final NavDestination destination;
  final bool isSelected;
  final VoidCallback onTap;
  final int position;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    // Ink on yellow when selected, the one place the accent shows on every
    // tab.
    final tint = isSelected ? c.onAccent : c.textTertiary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: destination.badgeCount > 0
          ? '${destination.label}, ${destination.badgeCount}'
          : destination.label,
      value: '$position / $total',
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          // Fills the cell so the target is the whole quarter of the bar, not
          // just the glyph.
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: AppMotion.respecting(context, AppMotion.fast),
                    curve: AppMotion.standard,
                    padding: EdgeInsets.symmetric(
                      horizontal: isSelected ? AppSpace.lg : AppSpace.md,
                      vertical: AppSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? c.accent : Colors.transparent,
                      borderRadius: AppRadius.rPill,
                    ),
                    child: Icon(
                      isSelected ? destination.selectedIcon : destination.icon,
                      size: AppIconSize.large,
                      color: tint,
                    ),
                  ),
                  if (destination.badgeCount > 0)
                    PositionedDirectional(
                      top: -2,
                      end: 2,
                      child: _Badge(count: destination.badgeCount),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              // Labels always shown. Icon-only navigation is a guess in any
              // language and more so across three.
              // They shrink before they are cut: four tabs share a small phone.
              Flexible(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    // Large text fills the cell: the words must not touch.
                    horizontal: MediaQuery.textScalerOf(context).scale(1) > 1
                        ? AppSpace.xs
                        : 0,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      style: text.labelMedium?.copyWith(
                        // Not `tint`: the label is on the bar, not on the sun
                        // lozenge, so it takes ink rather than the on-accent
                        // colour.
                        color: isSelected ? c.textPrimary : c.textTertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      constraints: const BoxConstraints(minWidth: 16),

      decoration: BoxDecoration(
        color: c.attention,
        borderRadius: AppRadius.rPill,
        border: Border.all(color: c.surface, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 9 ? '9+' : '$count',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSecondary,
          height: 1.1,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

/// The standard screen header.
///
/// Deliberately not `AppBar` directly at call sites: this centralises the
/// back affordance, where the title sits and how it gives way, so a screen
/// cannot accidentally ship a header that behaves differently from every
/// other one.
///
/// A page that was opened from another shows its arrow and actions on one
/// line and its [title] large under them, with one line of [subtitle]. A tab
/// keeps its title on the line. When room is short (landscape, the keyboard)
/// the large title moves up onto the line. Enlarged words take the smaller
/// title size, and stay under the arrow while they leave most of the screen
/// to the page, or when they would share the line with [middle].
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.leading,
    this.titleLeading,
    this.titleBadge,
    this.onTitleTap,
    this.titleTapHint,
    this.showBack = false,
    this.onBack,
    this.backLabel,
    this.bottom,
    this.showMark = false,
    this.middle,
    this.showTitle = true,
    this.foreground,
    super.key,
  });

  final String title;

  /// Shows the Wassla mark in place of the title text, which stays the
  /// bar's accessible name. For the front page.
  final bool showMark;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;

  /// A small widget before the title, such as a person's avatar. Decoration
  /// only: the title stays the bar's accessible name, so give it no label of
  /// its own. Keeps the title on the line.
  final Widget? titleLeading;

  /// Optional badge shown immediately after the title text (e.g. verified).
  final Widget? titleBadge;

  /// Makes the avatar and title one tappable target, e.g. to open a person's
  /// profile from a conversation header.
  final VoidCallback? onTitleTap;

  /// The screen reader hint for [onTitleTap].
  final String? titleTapHint;

  /// Renders an explicit back affordance. On iOS the left-edge swipe still
  /// works regardless — this is in addition to it, never instead of it.
  final bool showBack;
  final VoidCallback? onBack;
  final String? backLabel;

  final PreferredSizeWidget? bottom;

  /// Sits on the line between the arrow and the actions: where a delivery
  /// stands, or the steps of a form.
  final Widget? middle;

  /// False for a page whose body opens with its own words (a sum, a photo, a
  /// moment). The title is still what a screen reader hears.
  final bool showTitle;

  /// The line's ink over a dark page.
  final Color? foreground;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  bool get _onLine =>
      showMark || titleLeading != null || onTitleTap != null || !showBack;

  /// Whether the title gets its own large lines under the arrow.
  bool _large(BuildContext context) =>
      !_onLine &&
      showTitle &&
      MediaQuery.orientationOf(context) == Orientation.portrait &&
      MediaQuery.viewInsetsOf(context).bottom == 0 &&
      (!_enlarged(context) ||
          (middle != null && !_middleFits(context)) ||
          _blockHeight(context) <= MediaQuery.sizeOf(context).height * 0.25);

  static bool _enlarged(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3;

  static TextStyle _blockStyle(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _enlarged(context) ? text.headlineSmall! : text.headlineLarge!;
  }

  static TextStyle _blockSubtitle(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _enlarged(context) ? text.bodyMedium! : text.bodyLarge!;
  }

  static const _blockLimit = 4;

  double _lines(
    BuildContext context,
    String words,
    TextStyle style,
    double width,
    int limit,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: limit,
    )..layout(maxWidth: width.clamp(0, double.infinity));
    final height = painter.height.ceilToDouble();
    painter.dispose();
    return height;
  }

  /// The height of the large title block, zero when the title is on the line.
  double _titleBlock(BuildContext context) =>
      _large(context) ? _blockHeight(context) : 0;

  double _blockHeight(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width - 2 * AppSpace.gutter;
    return _lines(context, title, _blockStyle(context), width, _blockLimit) +
        (subtitle == null
            ? 0
            : AppSpace.xs +
                  _lines(
                    context,
                    subtitle!,
                    _blockSubtitle(context),
                    width,
                    _blockLimit,
                  )) +
        AppSpace.md;
  }

  double _line(BuildContext context) {
    if (_large(context) || !showTitle) return kToolbarHeight;
    final text = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final width =
        media.size.width -
        (showBack || leading != null ? kToolbarHeight : AppSpace.gutter) -
        AppSpace.sm -
        actions.length * AppSpace.minTapTarget;
    var height = _lines(
      context,
      title,
      _lineStyle(context),
      width,
      _lineLimit(context),
    );
    if (subtitle != null) {
      height += _lines(
        context,
        subtitle!,
        text.bodySmall!,
        width,
        _subtitleLimit,
      );
    }
    return (height + AppSpace.sm).clamp(kToolbarHeight, double.infinity);
  }

  /// A conversation's second line stays one; an instruction may need two.
  int get _subtitleLimit => titleLeading == null ? 2 : 1;

  int _lineLimit(BuildContext context) =>
      showMark ||
          titleLeading != null ||
          MediaQuery.orientationOf(context) == Orientation.landscape ||
          MediaQuery.viewInsetsOf(context).bottom > 0
      ? 1
      : showBack
      ? (_enlarged(context) ? 3 : 2)
      : 4;

  /// Whether [middle] and the enlarged title may share the line.
  bool _middleFits(BuildContext context) {
    if (!_enlarged(context)) return true;
    final painter = TextPainter(
      text: TextSpan(text: title, style: _lineStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: MediaQuery.sizeOf(context).width * 0.4);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  TextStyle _lineStyle(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return titleLeading != null ? text.titleMedium! : text.headlineSmall!;
  }

  /// Everything this bar needs above the page, without [bottom].
  double toolbarHeight(BuildContext context) =>
      _line(context) + _titleBlock(context);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final large = _large(context);
    final ink = foreground ?? c.textPrimary;

    Widget named(Widget child) => Semantics(header: true, child: child);

    final Widget heading;
    if (showMark) {
      heading = Semantics(
        header: true,
        label: title,
        excludeSemantics: true,
        child: const ShipTripMark(size: 28),
      );
    } else {
      final textWidget = named(
        Text(
          title,
          style: _lineStyle(context).copyWith(color: ink),
          maxLines: _lineLimit(context),
          overflow: TextOverflow.ellipsis,
        ),
      );
      heading = titleBadge == null
          ? textWidget
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: textWidget),
                const SizedBox(width: AppSpace.xs),
                titleBadge!,
              ],
            );
    }

    Widget onLine = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        heading,
        if (subtitle != null && !showMark)
          Text(
            subtitle!,
            style: text.bodySmall?.copyWith(
              color: foreground ?? c.textSecondary,
            ),
            maxLines: _subtitleLimit,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
    if (titleLeading != null) {
      onLine = Row(
        children: [
          ExcludeSemantics(child: titleLeading!),
          const SizedBox(width: AppSpace.md),
          Expanded(child: onLine),
        ],
      );
    }
    if (onTitleTap != null) {
      onLine = Semantics(
        button: true,
        label: title,
        hint: titleTapHint,
        onTap: onTitleTap,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: onTitleTap,
            borderRadius: AppRadius.rSm,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpace.minTapTarget,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: onLine,
              ),
            ),
          ),
        ),
      );
    }

    final block = _titleBlock(context);
    final own = bottom;
    // The title is on the page when it is large, and said once when it is not
    // shown at all.
    final line = large
        ? middle
        : showTitle
        ? (middle == null
              ? onLine
              : Row(
                  children: [
                    Expanded(child: onLine),
                    Flexible(child: middle!),
                  ],
                ))
        : Semantics(
            header: true,
            label: title,
            child: middle ?? const SizedBox.shrink(),
          );

    return AppBar(
      toolbarHeight: _line(context),
      backgroundColor: foreground == null ? null : Colors.transparent,
      systemOverlayStyle: foreground == null
          ? null
          : SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
      automaticallyImplyLeading: false,
      leading:
          leading ??
          (showBack
              ? AppIconButton(
                  // Directional: mirrors in Arabic, where "back" is the other
                  // way round.
                  icon: Icons.arrow_back_rounded,
                  tone: ink,
                  label:
                      backLabel ??
                      MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                )
              : null),
      // A button on its own disc stands on the page's edge line.
      leadingWidth: leading == null
          ? null
          : AppSpace.gutter + AppSpace.minTapTarget,
      titleSpacing: leading == null && !showBack ? AppSpace.gutter : 0,
      centerTitle: (large || !showTitle) && middle != null,
      title: line,
      actions: [
        ...actions,
        SizedBox(width: leading == null ? AppSpace.sm : AppSpace.gutter),
      ],
      bottom: block == 0 && own == null
          ? null
          : PreferredSize(
              preferredSize: Size.fromHeight(
                block + (own?.preferredSize.height ?? 0),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (block > 0)
                    SizedBox(
                      height: block,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.gutter,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            named(
                              Text(
                                title,
                                style: _blockStyle(
                                  context,
                                ).copyWith(color: ink),
                                maxLines: _blockLimit,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: AppSpace.xs),
                              Text(
                                subtitle!,
                                style: _blockSubtitle(context).copyWith(
                                  color: foreground ?? c.textSecondary,
                                ),
                                maxLines: _blockLimit,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ?own,
                ],
              ),
            ),
    );
  }
}
