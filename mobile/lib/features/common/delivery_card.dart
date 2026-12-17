/// The list cards: one parcel (My parcels) and one trip (My trips).
///
/// A card answers, in this order: what and where (the parcel or the route,
/// with the arrow that mirrors in Arabic), where it stands for this viewer
/// (a sentence, never a bare colour), and the one thing to do next, read from
/// the shared next step (`next_step.dart`) so every list says the same thing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../l10n/app_localizations.dart';
import 'formatters.dart';
import 'next_step.dart';
import 'status_copy.dart';

/// Where the notch bites into the card's sides.
///
/// Tuned to land on the dashed perforation for a card of typical height. It
/// is a fraction rather than a pixel offset so it tracks the card as the
/// system font scale grows the rows above and below it.
const _notchAt = 0.58;

/// One parcel in My parcels, before or after a traveler is booked.
///
/// Compact boarding pass: identity and route above the tear line, the human
/// situation sentence and at most one primary action below it. The card opens
/// what it describes; the button performs the next action without the detour.
class ParcelCard extends ConsumerWidget {
  const ParcelCard({
    required this.title,
    required this.category,
    required this.onTap,
    required this.situation,
    this.requestId,
    this.photoMediaId,
    this.fromLabel,
    this.toLabel,
    this.weightKg,
    this.travelerName,
    this.counterpartyLabel,
    this.actionLabel,
    this.onAction,
    this.onMessage,
    super.key,
  });

  final String title;
  final ItemCategory category;
  final VoidCallback onTap;

  /// Where this parcel stands, as a badge: from `dealSituationCopy` after a
  /// deal or from the request itself before one.
  final StatusCopy situation;

  /// The parcel photo already loaded this session, when there is one.
  final int? requestId;
  final int? photoMediaId;

  final String? fromLabel;
  final String? toLabel;
  final double? weightKg;
  final String? travelerName;

  /// A pre-labelled line naming the other party, used instead of [travelerName].
  final String? counterpartyLabel;

  final String? actionLabel;
  final VoidCallback? onAction;

  /// Opens the conversation with the other party; null hides the icon.
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final hasRoute =
        fromLabel != null &&
        fromLabel!.isNotEmpty &&
        toLabel != null &&
        toLabel!.isNotEmpty;
    final weight = formatWeight(context, weightKg);
    final person =
        counterpartyLabel ??
        (travelerName != null && travelerName!.isNotEmpty
            ? l.parcelCardTraveler(travelerName!)
            : null);
    final hasFacts = weight.isNotEmpty || (person != null && person.isNotEmpty);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: BoardingCard(
        notchAt: _notchAt,
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ParcelThumb(
                  requestId: requestId,
                  mediaId: photoMediaId,
                  category: category,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpace.xs),
                      if (hasRoute)
                        RouteSummary(
                          from: fromLabel!,
                          to: toLabel!,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        )
                      else
                        Text(
                          l.requestRouteNotRecorded,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (hasFacts) ...[
                        const SizedBox(height: AppSpace.xs),
                        Wrap(
                          spacing: AppSpace.sm,
                          runSpacing: AppSpace.xs,
                          children: [
                            if (weight.isNotEmpty)
                              Text(
                                weight,
                                style: text.bodySmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            if (person != null && person.isNotEmpty)
                              Text(
                                person,
                                style: text.bodySmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            const DashedDivider(),
            const SizedBox(height: AppSpace.md),
            StatusPill(
              label: situation.label,
              tone: situation.tone,
              icon: situation.icon,
              compact: true,
            ),
            if ((actionLabel != null && onAction != null) ||
                onMessage != null) ...[
              const SizedBox(height: AppSpace.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (actionLabel != null && onAction != null)
                      AppButton(
                        label: actionLabel!,
                        variant: AppButtonVariant.secondary,
                        expand: false,
                        onPressed: onAction,
                      ),
                    if (onMessage != null)
                      AppIconButton(
                        icon: Icons.forum_outlined,
                        label: l.dealOpenChat,
                        onPressed: onMessage,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ParcelThumb extends ConsumerWidget {
  const _ParcelThumb({required this.category, this.requestId, this.mediaId});

  final ItemCategory category;
  final int? requestId;
  final int? mediaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final url = requestId == null || mediaId == null
        ? null
        : ref.watch(parcelPhotoCacheProvider)[(
            requestId: requestId!,
            mediaId: mediaId!,
          )];
    final fallback = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
      ),
      child: Icon(
        itemCategoryIcon(category),
        size: AppIconSize.medium,
        color: c.textSecondary,
      ),
    );
    if (url == null) return fallback;
    return ClipRRect(
      borderRadius: AppRadius.rMd,
      child: Image.network(
        url,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        cacheWidth: decodeWidthFor(context, 44),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// One trip in My trips: route, date, mode, publication status, delivery
/// counts and the way to manage it.
class TripCard extends StatelessWidget {
  const TripCard({
    required this.stops,
    required this.departureLabel,
    required this.modes,
    required this.status,
    required this.missing,
    required this.bookedCount,
    required this.toCollectCount,
    required this.inCareCount,
    required this.asksCount,
    required this.onTap,
    required this.actionLabel,
    required this.onAction,
    super.key,
  });

  final List<InlineRouteStop> stops;
  final String? departureLabel;
  final List<TransportMode> modes;
  final StatusCopy status;

  /// What stands between a draft and being published, as icon and label.
  final List<({IconData icon, String label})> missing;

  final int bookedCount;
  final int toCollectCount;
  final int inCareCount;
  final int asksCount;

  final VoidCallback onTap;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: BoardingCard(
        notchAt: _notchAt,
        padding: const EdgeInsets.all(AppSpace.md),
        accent: missing.isNotEmpty ? c.attention : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                Wrap(
                  spacing: AppSpace.md,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final mode in modes)
                      ModeChip(
                        mode: mode,
                        label: transportModeLabel(context, mode),
                      ),
                  ],
                ),
                StatusPill(
                  label: status.label,
                  tone: status.tone,
                  icon: status.icon,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            InlineRoute(stops: stops),
            if (departureLabel != null && departureLabel!.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              Row(
                children: [
                  Icon(
                    Icons.event_outlined,
                    size: AppIconSize.small,
                    color: c.textTertiary,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      departureLabel!,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ],
            for (final item in missing) ...[
              const SizedBox(height: AppSpace.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(item.icon, size: AppIconSize.small, color: c.attention),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      item.label,
                      style: text.labelMedium?.copyWith(color: c.attention),
                    ),
                  ),
                ],
              ),
            ],
            if (bookedCount > 0 || toCollectCount > 0 || inCareCount > 0) ...[
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.xs,
                children: [
                  if (bookedCount > 0)
                    Text(
                      l.tripCardBooked(bookedCount),
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (toCollectCount > 0)
                    Text(
                      l.tripCardToCollect(toCollectCount),
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  if (inCareCount > 0)
                    Text(
                      l.tripCardInCare(inCareCount),
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                ],
              ),
            ],
            if (asksCount > 0) ...[
              const SizedBox(height: AppSpace.sm),
              Row(
                children: [
                  Icon(
                    Icons.reply_rounded,
                    size: AppIconSize.small,
                    color: c.attention,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      l.tripCardAsksWaiting(asksCount),
                      style: text.labelMedium?.copyWith(color: c.attention),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpace.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: actionLabel,
                variant: AppButtonVariant.secondary,
                expand: false,
                onPressed: onAction,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
