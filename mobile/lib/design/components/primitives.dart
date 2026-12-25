/// Buttons, cards, section headers and inline notices.
///
/// Everything here is sized to clear a 48 dp tap target and to survive a 200%
/// system font scale without clipping — the two failures that turn a polished
/// screenshot into an unusable screen.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/media/avatar_cache.dart';
import '../../domain/person_photo.dart';
import '../tokens.dart';
import '../typography.dart';
import 'images.dart';
import 'status.dart';

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

enum AppButtonVariant {
  /// One per screen. The thing the screen exists for.
  primary,

  /// The sun button. Louder than [primary] and rationed far harder — the
  /// front door of the app and the last step of a funnel, and nowhere else.
  /// If two of these are visible at once, one of them is wrong.
  hero,

  /// A real alternative to the primary action, and the action on every card
  /// but the most urgent one: a soft blue fill with an edge, so it reads as a
  /// button without competing with the one navy [primary].
  secondary,

  /// The other answer beside a [primary]: "No" next to "Yes, that's fine".
  outline,

  /// A link: low-emphasis, inline.
  tertiary,

  /// Irreversible and unpleasant: cancel a delivery, open a dispute.
  destructive,
}

class AppButton extends StatelessWidget {
  const AppButton({
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.isLoading = false,
    this.expand = true,
    this.semanticHint,
    super.key,
  });

  final String label;

  /// Null disables the button. A disabled primary action must always be
  /// accompanied by visible copy saying what would enable it — a dead button
  /// with no explanation is the single most common dead end in an app like
  /// this.
  final VoidCallback? onPressed;

  final AppButtonVariant variant;
  final IconData? icon;

  /// Shows a spinner *inside* the button and blocks re-entry, so a slow
  /// payment call cannot be submitted twice by an impatient double-tap.
  final bool isLoading;

  final bool expand;
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null && !isLoading;

    final child = _Content(label: label, icon: icon, isLoading: isLoading);

    final button = switch (variant) {
      AppButtonVariant.primary => FilledButton(
        onPressed: enabled ? onPressed : null,
        child: child,
      ),
      AppButtonVariant.hero => FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          // Ink on sun. White on this yellow fails contrast at every size.
          foregroundColor: c.onAccent,
        ),
        child: child,
      ),
      AppButtonVariant.secondary => FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: c.infoSoft,
          foregroundColor: c.info,
          side: BorderSide(color: c.info.withValues(alpha: 0.6)),
          minimumSize: const Size.square(AppSpace.minTapTarget),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
          textStyle: Theme.of(context).filledButtonTheme.style?.textStyle
              ?.resolve(const {})
              ?.copyWith(fontSize: AppTypography.body),
        ),
        child: child,
      ),
      AppButtonVariant.tertiary => TextButton(
        onPressed: enabled ? onPressed : null,
        style: TextButton.styleFrom(foregroundColor: c.info),
        child: child,
      ),
      AppButtonVariant.outline => OutlinedButton(
        onPressed: enabled ? onPressed : null,
        child: child,
      ),
      AppButtonVariant.destructive => OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          foregroundColor: c.danger,
          side: BorderSide(color: c.danger.withValues(alpha: 0.45)),
        ),
        child: child,
      ),
    };

    return Semantics(
      button: true,
      enabled: enabled,
      hint: semanticHint,
      // A spinner with no announcement is silence to a screen reader.
      liveRegion: isLoading,
      child: _PressScale(
        enabled: enabled,
        child: expand
            ? SizedBox(width: double.infinity, child: button)
            : button,
      ),
    );
  }
}

/// A pair of actions side by side, stacked full width when the space is tight
/// or the text is enlarged. Two icon-and-label buttons need about 420 dp to
/// stay on one line.
class AppActionPair extends StatelessWidget {
  const AppActionPair({required this.first, required this.second, super.key});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 420 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.25;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: AppSpace.sm),
              second,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: first),
            const SizedBox(width: AppSpace.sm),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// The original ShipTrip press feel: the button shrinks a shade under the
/// thumb and springs back.
///
/// Two percent is enough to feel and small enough that it never reads as a
/// layout shift. It listens rather than intercepts — [HitTestBehavior.deferToChild]
/// with no tap handler of its own — so the real button underneath still owns
/// the gesture, the ripple and the semantics.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.enabled});

  final Widget child;
  final bool enabled;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  void _set(bool value) {
    // A finger that went down on a button and then scrolled the list lifts
    // after the list has dropped the button.
    if (!mounted || !widget.enabled || _down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.98 : 1,
        duration: AppMotion.respecting(context, AppMotion.fast),
        curve: AppMotion.enter,
        child: widget.child,
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.label, this.icon, this.isLoading = false});

  final String label;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      // Same height as the label so the button does not resize mid-press,
      // which would move whatever is underneath it.
      return SizedBox(
        height: 20,
        width: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation(
            DefaultTextStyle.of(context).style.color ?? context.colors.onBrand,
          ),
        ),
      );
    }
    if (icon == null) {
      return Text(label, textAlign: TextAlign.center);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: AppIconSize.medium),
        const SizedBox(width: AppSpace.iconGap),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
  }
}

/// An icon-only control. Requires a label — an icon button with no semantic
/// label is invisible to a screen reader.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.badgeCount,
    this.tone,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Renders a count badge. Zero and null both render nothing.
  final int? badgeCount;

  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final count = badgeCount ?? 0;

    return Semantics(
      button: true,
      label: label,
      enabled: onPressed != null,
      // The action has to be re-declared here. `ExcludeSemantics` is what stops
      // the tooltip repeating the label, and it also drops the button's own tap
      // action on the way up — leaving a node a screen reader announces
      // perfectly and cannot activate.
      onTap: onPressed,
      child: ExcludeSemantics(
        child: IconButton(
          onPressed: onPressed,
          tooltip: label,
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon, color: tone ?? c.textPrimary),
              if (count > 0)
                PositionedDirectional(
                  top: -3,
                  end: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.xs,
                    ),
                    constraints: const BoxConstraints(minWidth: 17),
                    decoration: BoxDecoration(
                      color: c.attention,
                      borderRadius: AppRadius.rPill,
                      border: Border.all(color: c.canvas, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      count > 9 ? '9+' : '$count',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSecondary,
                        height: 1.1,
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

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// The standard content surface.
///
/// Cards do not nest. If a card seems to need a card inside it, the inner
/// thing wants [AppInsetGroup] — a sunken region — or the outer thing wants to
/// stop being a card.
class AppCard extends StatelessWidget {
  const AppCard({
    required this.child,
    this.onTap,
    this.padding = AppSpace.cardPadding,
    this.accent,
    this.rail,
    this.color,
    this.semanticLabel,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// A 3 dp leading edge in a status tone, for a card that needs to declare
  /// urgency in a list. Used sparingly — if every card has one, none of them
  /// reads as urgent.
  final StatusTone? accent;

  /// The leading edge in a colour that is not a status, such as the sending
  /// or carrying side. Wins over [accent].
  final Color? rail;

  /// The fill, for the few cards that carry a colour of their own.
  final Color? color;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accentColor =
        rail ??
        (accent == null ? null : StatusStyle.of(context, accent!).accent);

    Widget body = Padding(padding: padding, child: child);

    if (accentColor != null) {
      // Cards commonly live in a ListView, whose children have an
      // unbounded vertical constraint. IntrinsicHeight gives the accent rail
      // the card's natural height without asking a stretching Row to lay out
      // at infinity (which otherwise surfaces as soon as a selectable card is
      // tapped).
      body = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: accentColor),
            Expanded(child: body),
          ],
        ),
      );
    }

    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? c.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: color == null ? c.hairline : color!),
        boxShadow: context.elevation.card,
      ),
      child: ClipRRect(borderRadius: AppRadius.card, child: body),
    );

    if (onTap == null) {
      return semanticLabel == null
          ? surface
          : Semantics(label: semanticLabel, child: surface);
    }

    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.card,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.card,
          child: surface,
        ),
      ),
    );
  }
}

/// A recessed region inside a card — a money breakdown, a code well, a
/// grouped set of read-only facts.
class AppInsetGroup extends StatelessWidget {
  const AppInsetGroup({
    required this.child,
    this.padding = AppSpace.cardPadding,
    this.background,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background ?? context.colors.surfaceSunken,
      borderRadius: AppRadius.rMd,
    ),
    child: Padding(padding: padding, child: child),
  );
}

// ---------------------------------------------------------------------------
// Structure
// ---------------------------------------------------------------------------

/// A section heading, optionally with a trailing action.
///
/// There is no eyebrow, kicker or overline above it. The heading carries its
/// own weight.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: text.titleLarge)),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            subtitle!,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ],
    );
    final hasAction = actionLabel != null && onAction != null;

    return Padding(
      // More space above a heading than below it: the heading belongs to what
      // follows, not to what precedes it.
      padding: const EdgeInsets.only(top: AppSpace.xxl, bottom: AppSpace.md),
      child: hasAction
          ? LayoutBuilder(
              builder: (context, constraints) {
                final maxAction = constraints.hasBoundedWidth
                    ? constraints.maxWidth * 0.55
                    : double.infinity;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: heading),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxAction),
                      child: AppButton(
                        label: actionLabel!,
                        onPressed: onAction,
                        variant: AppButtonVariant.tertiary,
                        expand: false,
                      ),
                    ),
                  ],
                );
              },
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: heading)],
            ),
    );
  }
}

/// A labelled fact — the workhorse of every detail screen.
class DetailRow extends StatelessWidget {
  const DetailRow({
    required this.label,
    required this.value,
    this.icon,
    this.valueStyle,
    this.emphasise = false,
    super.key,
  });

  final String label;
  final Widget value;
  final IconData? icon;
  final TextStyle? valueStyle;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Icon(icon, size: AppIconSize.small, color: c.textTertiary),
            ),
            const SizedBox(width: AppSpace.md),
          ],
          Expanded(
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(width: AppSpace.lg),
          Flexible(
            child: DefaultTextStyle.merge(
              style:
                  valueStyle ??
                  (emphasise ? text.titleSmall : text.bodyMedium)?.copyWith(
                    color: c.textPrimary,
                  ),
              textAlign: TextAlign.end,
              child: value,
            ),
          ),
        ],
      ),
    );
  }
}

/// A card whose rows are separated by hairlines: settings, details, people.
class AppRowCard extends StatelessWidget {
  const AppRowCard({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.lg,
      vertical: AppSpace.xs,
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in children.indexed) ...[
            if (index > 0) const Divider(),
            row,
          ],
        ],
      ),
    ),
  );
}

/// A card of short numbered steps (1, 2, 3), each with a bold title and an
/// optional quiet second line.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps({required this.steps, super.key});

  final List<({String title, String? body})> steps;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, step) in steps.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpace.md),
            Row(
              crossAxisAlignment: step.body == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                  padding: const EdgeInsets.all(AppSpace.xs),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: text.labelLarge?.copyWith(
                      color: c.onAccent,
                      height: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(step.title, style: text.titleSmall),
                      if (step.body case final body?)
                        Text(
                          body,
                          style: text.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Whether an amount, a state or a date still fits beside the words it belongs
/// to. On a narrow page or with large text it goes under them instead.
bool hasRoomBeside(BuildContext context) =>
    MediaQuery.sizeOf(context).width >=
    MediaQuery.textScalerOf(context).scale(320);

/// One row: what it is, one quiet line about it, and where it leads.
///
/// The whole row is the target. The chevron shows only when [onTap] is set
/// and nothing else sits at the end.
class AppRow extends StatelessWidget {
  const AppRow({
    required this.title,
    this.subtitle,
    this.detail,
    this.icon,
    this.leading,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.subtitleColor,
    this.semanticLabel,
    super.key,
  }) : assert(icon == null || leading == null);

  final String title;
  final String? subtitle;

  /// A second quiet line that is not plain words, such as a route.
  final Widget? detail;

  /// A Material icon in the leading column, or any [leading] widget.
  final IconData? icon;
  final Widget? leading;

  /// Replaces the chevron.
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Colours the [icon] and the title, for a row that ends something.
  final Color? titleColor;

  /// For a line that says something is owed or done.
  final Color? subtitleColor;

  /// Replaces what a screen reader hears for the words of the row.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final lead =
        leading ??
        (icon == null
            ? null
            : Icon(
                icon,
                size: AppIconSize.large,
                color: titleColor ?? c.textPrimary,
              ));
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleSmall?.copyWith(color: titleColor)),
        if (subtitle != null)
          Text(
            subtitle!,
            style: text.bodyMedium?.copyWith(
              color: subtitleColor ?? c.textSecondary,
            ),
          ),
        ?detail,
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppSpace.minTapTarget + AppSpace.sm,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Row(
          children: [
            if (lead != null) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: Center(widthFactor: 1, child: lead),
              ),
              const SizedBox(width: AppSpace.md),
            ],
            Expanded(
              child: semanticLabel == null
                  ? words
                  : Semantics(
                      label: semanticLabel,
                      excludeSemantics: true,
                      child: words,
                    ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpace.sm),
              trailing!,
            ] else if (onTap != null) ...[
              const SizedBox(width: AppSpace.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.large,
                color: c.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, borderRadius: AppRadius.rSm, child: row),
      ),
    );
  }
}

/// A quiet line under a card: what happens next, or why something is so.
class HintLine extends StatelessWidget {
  const HintLine({
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color,
    super.key,
  });

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.colors.textSecondary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: AppIconSize.medium, color: ink),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Inline notices
// ---------------------------------------------------------------------------

/// An in-page notice. Used where a snackbar would be wrong because the message
/// must persist — a stale-state explanation, a KYC prompt, a safety warning.
class InfoNotice extends StatelessWidget {
  const InfoNotice({
    this.message = '',
    this.tone = StatusTone.neutral,
    this.icon = Icons.info_outline_rounded,
    this.title,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  /// Empty when the bold [title] says it all.
  final String message;
  final String? title;
  final StatusTone tone;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final style = StatusStyle.of(context, tone);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Semantics(
      // Announced when it appears — a warning nobody hears is not a warning.
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpace.md + 2),
        decoration: BoxDecoration(
          color: style.background,
          borderRadius: AppRadius.rMd,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: AppIconSize.medium, color: style.accent),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(
                      title!,
                      style: text.titleSmall?.copyWith(color: c.textPrimary),
                    ),
                  ],
                  if (message.isNotEmpty)
                    Text(
                      message,
                      style: text.bodyMedium?.copyWith(
                        color: title == null ? c.textPrimary : c.textSecondary,
                      ),
                    ),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: AppSpace.sm),
                    _NoticeAction(
                      label: actionLabel!,
                      onPressed: onAction!,
                      color: style.foreground,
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

class _NoticeAction extends StatelessWidget {
  const _NoticeAction({
    required this.label,
    required this.onPressed,
    required this.color,
  });

  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onPressed,
      borderRadius: AppRadius.rXs,
      child: Container(
        constraints: AppSpace.tapConstraints,
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(
          vertical: AppSpace.md,
          horizontal: AppSpace.xs,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: color,
            decoration: TextDecoration.underline,
            decorationColor: color.withValues(alpha: 0.5),
          ),
        ),
      ),
    ),
  );
}

/// A user's avatar. Initials rather than a generic silhouette — a silhouette
/// says "no person here", which is the opposite of what a marketplace built on
/// trusting a named individual should say.
///
/// With a [photo] the picture covers the initials, which stay underneath: they
/// are what shows while the image loads and if it cannot be loaded. The image
/// is cached by the photo's version, never by its address, because the signed
/// address changes on every payload and the picture does not.
int _seed(String name) => name.trim().runes.fold(0, (sum, rune) => sum + rune);

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    required this.initials,
    required this.name,
    this.photo,
    this.size = 40,
    this.isVerified = false,
    super.key,
  });

  final String initials;
  final String name;
  final PersonPhoto? photo;
  final double size;
  final bool isVerified;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                // The same person always gets the same tint.
                color: c.people[_seed(name) % c.people.length],
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              padding: EdgeInsets.all(size * 0.14),
              // Fills the circle at any size, and never spills out of it when
              // the phone's text is enlarged.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initials,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: size * 0.42,
                    height: 1.1,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
            if (photo case final photo?) _AvatarPhoto(photo: photo, size: size),
            if (isVerified)
              PositionedDirectional(
                bottom: -1,
                end: -1,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: c.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.verified_rounded,
                    size: size * 0.34,
                    color: c.success,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The picture over an avatar's initials.
///
/// Keyed by its address: an image that failed on an expired signed address is
/// loaded again as soon as a fresh address arrives for the same version. A load
/// is named by the version and the address ([avatarCacheKey]), so two avatars
/// that hold different addresses for one version never share a load and an
/// expired address cannot fail a fresh one. The bytes are stored by version
/// (`AvatarCacheManager`), so a working photo is not fetched twice.
///
/// A failed load is still tried once more, with the address the avatar holds
/// now, in case that address was replaced while the load was on its way. A
/// photo that cannot be loaded at all costs one extra request, then the
/// initials stay.
class _AvatarPhoto extends StatefulWidget {
  const _AvatarPhoto({required this.photo, required this.size});

  final PersonPhoto photo;
  final double size;

  @override
  State<_AvatarPhoto> createState() => _AvatarPhotoState();
}

class _AvatarPhotoState extends State<_AvatarPhoto> {
  int _attempt = 0;
  bool _retried = false;

  @override
  void didUpdateWidget(_AvatarPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new address is a new chance.
    if (oldWidget.photo.url != widget.photo.url) _retried = false;
  }

  void _retryOnce(int? memCacheWidth) {
    if (_retried) return;
    _retried = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The failed load may still be remembered under this image's key, and
      // would be joined again: forget it, so the retry starts a load of its
      // own with the address held now.
      PaintingBinding.instance.imageCache.evict(
        CachedNetworkImageProvider(
          widget.photo.url,
          cacheKey: avatarCacheKey(widget.photo),
          maxWidth: memCacheWidth,
        ),
      );
      setState(() => _attempt++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final memCacheWidth = decodeWidthFor(context, widget.size);
    return ClipOval(
      child: CachedNetworkImage(
        key: ValueKey('${photo.url}#$_attempt'),
        imageUrl: photo.url,
        cacheKey: avatarCacheKey(photo),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        memCacheWidth: memCacheWidth,
        fadeInDuration: const Duration(milliseconds: 120),
        // Nothing while loading and nothing on error: the initials
        // underneath are the fallback.
        placeholder: (_, _) => const SizedBox.shrink(),
        errorWidget: (_, _, _) {
          _retryOnce(memCacheWidth);
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
