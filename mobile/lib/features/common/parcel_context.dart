/// Shared parcel identity and section folding.
///
/// `ParcelContextHeader` keeps a parcel recognisable across the delivery
/// screen, the parcel workspace and, from phase 3, every handover and payment
/// screen: who is looking and as what, what the parcel is, where it travels,
/// the other person and its tracking number. It renders only what the server
/// sent and decides nothing about permissions.
///
/// `ParcelCollapsibleSection` is the one collapsible header used by the
/// delivery screen and the parcel workspace, with the expanded state spoken
/// to assistive technology.
library;

import 'package:flutter/material.dart';

import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/tracking.dart';
import '../../design/icons.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../l10n/app_localizations.dart';
import 'formatters.dart';
import 'next_step.dart';

class ParcelContextHeader extends StatelessWidget {
  const ParcelContextHeader({
    required this.perspective,
    required this.title,
    required this.category,
    this.fromLabel,
    this.toLabel,
    this.routeMissingLabel,
    this.weightKg,
    this.counterpartyName,
    this.trackingNumber,
    this.compact = false,
    super.key,
  });

  final Perspective perspective;
  final String title;
  final ItemCategory category;

  final String? fromLabel;
  final String? toLabel;
  final String? routeMissingLabel;
  final double? weightKg;

  /// The other person's name as the server published it (first name only).
  final String? counterpartyName;
  final String? trackingNumber;

  /// For screens with little room: pickup, delivery, payment and offer.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final sending = perspective == Perspective.sending;

    final hasRoute =
        (fromLabel?.trim().isNotEmpty ?? false) &&
        (toLabel?.trim().isNotEmpty ?? false);
    final weight = category == ItemCategory.documents
        ? ''
        : formatWeight(context, weightKg);
    final other = _firstName(counterpartyName);
    final counterparty = other.isEmpty
        ? null
        : sending
        ? l.parcelCardTraveler(other)
        : l.parcelContextSender(other);

    final tileSize = compact ? 34.0 : 44.0;
    return AppCard(
      padding: compact
          ? const EdgeInsets.all(AppSpace.md)
          : AppSpace.cardPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: tileSize,
            height: tileSize,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rMd,
            ),
            alignment: Alignment.center,
            child: Icon(
              itemCategoryIcon(category),
              size: compact ? AppIconSize.medium : AppIconSize.large,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PerspectiveTag(sending: sending),
                const SizedBox(height: AppSpace.xs),
                Text(
                  title,
                  style: (compact ? text.titleSmall : text.titleMedium)
                      ?.copyWith(fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (hasRoute) ...[
                  const SizedBox(height: AppSpace.xs),
                  RouteSummary(
                    from: fromLabel!.trim(),
                    to: toLabel!.trim(),
                    style: (compact ? text.bodySmall : text.bodyMedium)
                        ?.copyWith(color: c.textSecondary),
                  ),
                ] else if (routeMissingLabel != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    routeMissingLabel!,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ],
                if (weight.isNotEmpty || counterparty != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Wrap(
                    spacing: AppSpace.md,
                    runSpacing: AppSpace.xs,
                    children: [
                      if (weight.isNotEmpty)
                        Text(
                          weight,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      if (counterparty != null)
                        Text(
                          counterparty,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
                if ((trackingNumber ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  TrackingNumberView(number: trackingNumber, dense: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _firstName(String? name) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).first;
  }
}

/// "You're sending" or "You're carrying", as a pill in that side's colour.
class PerspectiveTag extends StatelessWidget {
  const PerspectiveTag({required this.sending, super.key});

  final bool sending;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final ink = sending ? c.onSending : c.onCarrying;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpace.sm,
          AppSpace.xs,
          AppSpace.md,
          AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: sending ? c.sending : c.carrying,
          borderRadius: AppRadius.rPill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sending)
              WasslaIcon(
                WasslaGlyph.send,
                size: AppIconSize.small,
                color: ink,
                corner: ink,
              )
            else
              Icon(Icons.luggage_rounded, size: AppIconSize.small, color: ink),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                sending ? l.perspectiveSending : l.perspectiveCarrying,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A titled section that shows its content only when opened.
///
/// The header is a button with its expanded state spoken, and the content is
/// not built while collapsed so a long screen stays cheap.
class ParcelCollapsibleSection extends StatefulWidget {
  const ParcelCollapsibleSection({
    required this.title,
    required this.child,
    this.subtitle,
    this.initiallyExpanded = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final bool initiallyExpanded;

  @override
  State<ParcelCollapsibleSection> createState() =>
      _ParcelCollapsibleSectionState();
}

class _ParcelCollapsibleSectionState extends State<ParcelCollapsibleSection> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          hint: _open ? l.a11yCollapseSection : l.a11yExpandSection,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: AppRadius.rMd,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            widget.subtitle!,
                            style: text.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: AppIconSize.medium,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: AppMotion.respecting(context, AppMotion.fast),
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: widget.child,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
